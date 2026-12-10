# IAP Deck para macOS — plan de implementación

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** App nativa de macOS que lista VMs de GCP y abre muchas sesiones SSH (terminal integrada) y RDP (Windows App) por IAP en paralelo, en pestañas.

**Architecture:** Núcleo puro en el paquete Swift `IAPDeckCore` (modelo, comandos `gcloud`, `.rdp`, config, túnel, entorno, Llavero) probado con `swift test`; app SwiftUI en `IAPDeck.xcodeproj` encima. `gcloud` hace auth, inventario, túneles y SSH; SwiftTerm pinta la terminal; Windows App abre el RDP.

**Tech Stack:** Swift 5.9+, SwiftUI + AppKit, macOS 14+, Xcode 15+, SwiftTerm (SPM), Security.framework, XCTest, Google Cloud CLI, Windows App (Microsoft).

**Spec:** `docs/superpowers/specs/2026-12-10-iap-deck-macos-design.md`

**Dónde se ejecuta:** en el Mac del usuario, rama `claude/macos-native-design`
(`git fetch origin claude/macos-native-design && git checkout claude/macos-native-design`).
Los pasos marcados **[Usuario]** necesitan a la persona (interfaz real, VMs reales).

## Global Constraints

- Todo lo nuevo vive en `macos/`. `iapdeck/`, `bin/`, `scripts/`, `tests/` no se tocan.
- macOS 14 Sonoma o posterior. Sin App Sandbox. Firma local de desarrollo.
- Nombre «IAP Deck», bundle id `io.github.bgzhangg.IapDeck`.
- `IAPDeckCore` solo importa Foundation y Security (nunca SwiftUI/AppKit).
- Contraseñas nunca en argv, `config.json` ni `.rdp`: solo en el Llavero (servicio `io.github.bgzhangg.IapDeck.rdp`).
- Config: `~/Library/Application Support/IAP Deck/config.json`, mismo formato que Linux, claves desconocidas conservadas.
- Los procesos se lanzan siempre con argv (nunca a través de un shell), salvo la captura del entorno de login.
- Textos de la UI en español. Atajos de Mac (tabla del spec).

## Review Focus

- Shell de login que imprime texto al arrancar (motd, oh-my-zsh) o tarda → el entorno se captura bien o se cae al de respaldo en ≤5 s (Task 5: `testLoginEnvIgnoresNoiseBeforeMarker`, `testLoginEnvTimeoutReturnsNil`).
- Conectar dos veces a la misma VM Windows → se activa la pestaña existente en vez de abrir otro túnel al mismo puerto (Task 8: `testConnectTwiceToSameWindowsVMReusesSession`).
- Contraseña con espacios, `\` y no ASCII → se guarda y lee literal (Task 7: `testRoundTripUnusualPassword`).
- ID de proyecto con espacios o repetido → se recorta y no se duplica (Task 4: `testAddProjectTrimsAndDedups`).
- `config.json` corrupto o carpeta inexistente → config vacía, la app arranca y guardar crea la carpeta (Task 4: `testCorruptFileGivesEmpty`, `testSaveCreatesDirectory`).

---

### Task 1: [Usuario] Punto de control — Windows App

Antes de escribir código de RDP, comprobar a mano qué hace Windows App con un `.rdp` hacia un túnel local.

- [ ] **Step 1:** Instalar Windows App (App Store) y `gcloud` (`brew install --cask gcloud-cli`), y `gcloud auth login`.
- [ ] **Step 2:** En una Terminal: `gcloud compute start-iap-tunnel VM_WINDOWS 3389 --local-host-port=localhost:33890 --zone ZONA --project PROYECTO`.
- [ ] **Step 3:** Crear `~/prueba.rdp` con estas líneas y abrirlo con `open -a "Windows App" ~/prueba.rdp`:
  ```
  full address:s:localhost:33890
  username:s:USUARIO
  screen mode id:i:1
  dynamic resolution:i:1
  redirectclipboard:i:1
  audiomode:i:0
  ```
- [ ] **Step 4:** Anotar: ¿abre la sesión directamente?, ¿respeta el usuario?, ¿pide aceptar certificado?, ¿qué título tiene la ventana? Cerrar, reabrir el mismo `.rdp`: ¿recuerda contraseña y certificado?
- [ ] **Step 5:** El agente escribe los resultados en el spec, sección «Lo que queda al constructor» (sustituye la línea de «Claves exactas del `.rdp`»), y ajusta la lista de claves de Task 3 si hace falta. Commit `docs: resultados de la prueba con Windows App`.

### Task 2: Paquete `IAPDeckCore`, `Instance` y errores de gcloud

**Files:**
- Create: `macos/IAPDeckCore/Package.swift` (swift-tools 5.9, `platforms: [.macOS(.v14)]`, librería `IAPDeckCore`, test target `IAPDeckCoreTests`)
- Create: `macos/IAPDeckCore/Sources/IAPDeckCore/Instance.swift`, `GcloudErrors.swift`
- Test: `macos/IAPDeckCore/Tests/IAPDeckCoreTests/InstanceTests.swift`, `GcloudErrorsTests.swift`
- Modify: `.gitignore` (añadir `xcuserdata/`, `DerivedData/`, `.build/`, `.swiftpm/`)

**Interfaces:**
- Produces:
  - `enum GuestOS: String, Sendable { case windows, linux }`
  - `enum StateKind: Sendable { case running, transition, stopped }`
  - `struct Instance: Hashable, Identifiable, Sendable` con `project, zone, name, status: String`, `os: GuestOS`, `internalIP: String?`; `key: String` (`"project/zone/name"`), `id == key`, `isRunning`, `isWindows`, `stateKind` (transición = `PROVISIONING, STAGING, STOPPING, SUSPENDING, REPAIRING`).
  - `func parseInstances(project: String, json: Data) throws -> [Instance]`
  - `enum GcloudErrors { static func message(fromStderr: String) -> String; static func isAuthError(_: String) -> Bool }`

- [ ] **Step 1: Tests de `Instance`** — copia de `tests/test_model.py` de Linux con los mismos datos (`ZONE_URL = ".../zones/us-central1-a"`):
  `testWindowsByLicense` (licencia `.../windows-cloud/global/licenses/windows-server-2022-dc` → `.windows`), `testWindowsByGuestFeature` (`["WINDOWS","UEFI_COMPATIBLE"]`), `testLinuxDefault` (+ `internalIP == "10.0.0.2"`), `testZoneFromURLAndKey` (`key == "p1/us-central1-a/l"`), `testTerminatedNotRunning`, `testSortedByName` (`["a","b"]`), `testMissingFieldsTolerated` (`status == "UNKNOWN"`, `internalIP == nil`, `os == .linux`), `testStateKind` (RUNNING→running, STOPPING→transition, TERMINATED→stopped), `testItemWithoutNameIsSkipped`.
- [ ] **Step 2: Tests de `GcloudErrors`** — los mismos casos de `tests/test_errors.py`, con los mismos textos y resultados esperados.
- [ ] **Step 3:** `cd macos/IAPDeckCore && swift test` → FAIL (no compila).
- [ ] **Step 4:** Implementar `Instance.swift` y `GcloudErrors.swift` (mismas reglas que `iapdeck/model.py` y `iapdeck/errors.py`; JSON con `JSONSerialization`).
- [ ] **Step 5:** `swift test` → PASS.
- [ ] **Step 6:** Commit `macos: núcleo — modelo de instancias y errores de gcloud`.

### Task 3: Comandos `gcloud` y archivo `.rdp`

**Files:**
- Create: `Sources/IAPDeckCore/Commands.swift`, `RdpFile.swift`
- Test: `Tests/IAPDeckCoreTests/CommandsTests.swift`, `RdpFileTests.swift`

**Interfaces:**
- Consumes: `Instance` (Task 2).
- Produces:
  - `enum InstanceAction: String { case start, stop, reset }`
  - `enum Commands` con `listInstances(project:) -> [String]`, `ssh(_ inst: Instance) -> [String]`, `tunnel(_ inst: Instance, remotePort: Int, localPort: Int) -> [String]`, `instanceAction(_ inst: Instance, _ action: InstanceAction) -> [String]`, `describeStatus(_ inst: Instance) -> [String]`. Todos empiezan por `"gcloud"`; el ejecutable real lo pone `GcloudEnvironment.argv` (Task 5).
  - `enum RdpFile { static func contents(port: Int, username: String, domain: String) -> String; static func write(_ contents: String, vmName: String, in dir: URL) throws -> URL }`

- [ ] **Step 1: Tests de comandos** con valores exactos (iguales a `iapdeck/commands.py`):
  - `listInstances(project: "p")` == `["gcloud","compute","instances","list","--project","p","--format","json"]`
  - `ssh(inst)` == `["gcloud","compute","ssh","vm","--zone","z","--project","p","--tunnel-through-iap"]`
  - `tunnel(inst, remotePort: 3389, localPort: 33890)` == `["gcloud","compute","start-iap-tunnel","vm","3389","--local-host-port=localhost:33890","--zone","z","--project","p"]`
  - `instanceAction(inst, .stop)` == `["gcloud","compute","instances","stop","vm","--zone","z","--project","p","--async"]`
  - `describeStatus(inst)` == `["gcloud","compute","instances","describe","vm","--zone","z","--project","p","--format","value(status)"]`
- [ ] **Step 2: Tests de `RdpFile`:**
  - `testContentsWithDomain`: `contents(port: 33890, username: "admin", domain: "CORP")` contiene las líneas `full address:s:localhost:33890` y `username:s:CORP\admin`, más las demás claves de Task 1 (por defecto `screen mode id:i:1`, `dynamic resolution:i:1`, `redirectclipboard:i:1`, `audiomode:i:0`); líneas separadas por `\r\n`; no contiene `password`.
  - `testContentsWithoutUserOmitsUsernameLine`.
  - `testWriteUsesVMNameAndPrivatePermissions`: `write(..., vmName: "win-ad", in: tmp)` crea `tmp/win-ad.rdp` con permisos `0o600`.
- [ ] **Step 3:** `swift test` → FAIL.
- [ ] **Step 4:** Implementar. El nombre del archivo es lo que Windows App usa como título: `vmName` saneado (`/` y `:` → `-`).
- [ ] **Step 5:** `swift test` → PASS.
- [ ] **Step 6:** Commit `macos: núcleo — comandos gcloud y archivo .rdp`.

### Task 4: `Config`

**Files:**
- Create: `Sources/IAPDeckCore/Config.swift`
- Test: `Tests/IAPDeckCoreTests/ConfigTests.swift`

**Interfaces:**
- Produces: `final class Config` con
  - `static func defaultURL() -> URL` (`~/Library/Application Support/IAP Deck/config.json`)
  - `static func load(from url: URL) -> Config`, `func save() throws` (crea la carpeta, escritura atómica)
  - `var projects: [String] { get }`, `func addProject(_:)` (recorta, ignora vacío y duplicados), `func removeProject(_:)`
  - `struct RdpUser: Equatable { var username: String; var domain: String }`; `func rdpUser(_ key: String) -> RdpUser`, `func setRdpUser(_ key: String, _ user: RdpUser)` (clave JSON `rdp`, formato Linux `{"username","domain"}`)
  - `func rdpPort(for key: String, isFree: (Int) -> Bool) -> Int` — devuelve el guardado en `rdp_ports`; si no hay, asigna el primero ≥ 33890 que no use otra VM en `rdp_ports` y para el que `isFree` sea true, y lo guarda en memoria
  - `var gcloudPath: String?` y `var terminalFontSize: Int` (default 13), guardados bajo la clave `macos` (`{"gcloud_path": ..., "terminal_font_size": ...}`) para no chocar con las `prefs` de Linux

Almacenamiento: diccionario `[String: Any]` leído con `JSONSerialization`, para conservar claves desconocidas.

- [ ] **Step 1: Tests** (en un directorio temporal):
  `testRoundTrip` (proyectos + rdpUser), `testUnknownRdpUserIsEmpty`, `testCorruptFileGivesEmpty`, `testSaveCreatesDirectory`, `testAddProjectTrimsAndDedups` (`" p1 "`, `"p1"`, `""` → `["p1"]`), `testRemoveProject`,
  `testPreservesUnknownKeys` (archivo con `favorites`, `groups`, `prefs` de Linux → tras `save()` siguen iguales),
  `testRdpPortAssignsAndPersists` (primera VM → 33890; segunda → 33891; tras guardar y recargar, la primera sigue en 33890),
  `testRdpPortSkipsBusyPorts` (`isFree` false para 33890 → 33891),
  `testMacSettingsUnderMacosKey` (gcloudPath y terminalFontSize se guardan bajo `macos`; default 13).
- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implementar.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5:** Commit `macos: núcleo — configuración compatible con Linux`.

### Task 5: Entorno de `gcloud` y ejecución de procesos

**Files:**
- Create: `Sources/IAPDeckCore/GcloudLocator.swift`, `ProcessRunner.swift`
- Test: `Tests/IAPDeckCoreTests/GcloudLocatorTests.swift`, `ProcessRunnerTests.swift`

**Interfaces:**
- Produces:
  - `struct GcloudEnvironment: Sendable { let gcloudPath: String; let environment: [String: String]; func argv(_ command: [String]) -> [String] }` — `argv` sustituye el primer elemento `"gcloud"` por `gcloudPath`.
  - `enum GcloudLocator`:
    - `static func locate(preferredPath: String?, home: String, isExecutable: (String) -> Bool, loginShellLookup: () -> String?) -> String?` — orden: preferida, `/opt/homebrew/bin/gcloud`, `/usr/local/bin/gcloud`, `HOME/google-cloud-sdk/bin/gcloud`, `loginShellLookup()`
    - `static func childEnvironment(base: [String: String], gcloudPath: String) -> [String: String]` — `PATH` = dir de gcloud, `/usr/bin`, `/bin`, y luego el PATH de `base`, sin duplicados
    - `static func parseLoginEnv(_ data: Data) -> [String: String]?` — toma lo que hay tras el marcador `__IAPDECK_ENV__\0` y parte por `\0` en `CLAVE=valor`; sin marcador → nil
    - `static func captureLoginEnvironment(shell: String, timeout: TimeInterval = 5) -> [String: String]?` — ejecuta `shell -l -c 'printf "__IAPDECK_ENV__\0"; env -0'`; si tarda más que `timeout`, lo mata y devuelve nil
    - `static func resolve(preferredPath: String?) -> GcloudEnvironment?` — combina lo anterior con el sistema real (base = entorno de login o, si nil, `ProcessInfo.processInfo.environment`; shell = `$SHELL` o `/bin/zsh`; la búsqueda por shell usa `command -v gcloud`)
  - `struct ProcessResult: Sendable { let status: Int32; let stdout: String; let stderr: String }`
  - `func runProcess(_ argv: [String], environment: [String: String]) async -> ProcessResult` — si no se puede lanzar, `status == -1` y el motivo en `stderr`

- [ ] **Step 1: Tests:**
  `testLocatePrefersSavedPath`, `testLocateFallsBackInOrder` (solo `/usr/local/bin/gcloud` ejecutable → esa), `testLocateUsesLoginShellLast`, `testLocateReturnsNilWhenNothing`,
  `testChildEnvironmentPathOrder` (gcloud en `/opt/homebrew/bin/gcloud`, base PATH `/foo:/usr/bin` → `/opt/homebrew/bin:/usr/bin:/bin:/foo`; el resto de variables de `base` se conservan), `testArgvReplacesGcloud`,
  `testLoginEnvIgnoresNoiseBeforeMarker` (datos `"Bienvenido\n__IAPDECK_ENV__\0A=1\0B=x=y\0"` → `["A":"1","B":"x=y"]`), `testLoginEnvWithoutMarkerIsNil`,
  `testLoginEnvTimeoutReturnsNil` (shell = script temporal que hace `sleep 30`, timeout 1 → nil en < 3 s),
  `testRunProcessCapturesOutput` (`["/bin/sh","-c","echo out; echo err >&2; exit 3"]` → status 3, stdout `"out\n"`, stderr `"err\n"`), `testRunProcessMissingExecutable` (status -1).
- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implementar con `Process` + `Pipe` (leer stdout/stderr en paralelo para no bloquear con salidas grandes).
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5:** Commit `macos: núcleo — localizar gcloud y entorno de login`.

### Task 6: `IapTunnel`

**Files:**
- Create: `Sources/IAPDeckCore/IapTunnel.swift`
- Test: `Tests/IAPDeckCoreTests/IapTunnelTests.swift`

**Interfaces:**
- Consumes: `GcloudErrors.message(fromStderr:)` (Task 2).
- Produces:
  - `func freePort() -> Int`, `func isPortOpen(_ port: Int) -> Bool` (conexión TCP a `127.0.0.1`, 0,3 s)
  - `enum TunnelError: Error, Equatable { case portInUse(Int), processFailed(String), timeout(String), cancelled }`
  - `final class IapTunnel: @unchecked Sendable`:
    `init(environment: [String: String], commandFactory: @escaping (Int) -> [String])` (argv completo con ejecutable absoluto),
    `var port: Int? { get }`, `var isAlive: Bool { get }`,
    `var onUnexpectedExit: (@Sendable (String) -> Void)?` (el proceso murió después de un `start` correcto; recibe el error legible),
    `func start(timeout: TimeInterval = 30, localPort: Int? = nil) async throws -> Int`, `func stop()`

Mismo comportamiento que `iapdeck/tunnel.py`: `start` llama primero a `stop`; con `localPort` ocupado lanza `.portInUse`; sondea cada 0,2 s; si el proceso muere → `.processFailed(mensaje de stderr o "gcloud terminó con código N")`; al vencer → `.timeout`; `stop()` desde otro hilo durante `start` → `.cancelled` y el proceso termina (SIGTERM, SIGKILL a los 5 s).

- [ ] **Step 1: Tests** (proceso falso: `/usr/bin/python3 -m http.server PORT --bind 127.0.0.1`):
  `testFreePortIsBindable`, `testStartWaitsForPortAndStopReleases` (tras `stop`, `isPortOpen` false y `isAlive` false),
  `testProcessFailureCarriesStderr` (`/bin/sh -c "echo 'ERROR: (gcloud.x) boom' >&2; exit 1"` → `.processFailed("boom")`),
  `testTimeout` (`/bin/sleep 60`, timeout 1 → `.timeout`, y el proceso ya no existe),
  `testPreferredLocalPort`, `testLocalPortInUseIsRejected`,
  `testStopCancelsStartInProgress` (`/bin/sleep 60`, `stop()` a los 0,5 s → `.cancelled`),
  `testUnexpectedExitIsReported` (servidor arranca, se le mata con `kill`, `onUnexpectedExit` se llama una vez).
- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implementar (estado protegido con un lock; `Process.terminationHandler` para detectar la muerte).
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5:** Commit `macos: núcleo — túnel IAP`.

### Task 7: `Keychain`

**Files:**
- Create: `Sources/IAPDeckCore/Keychain.swift`
- Test: `Tests/IAPDeckCoreTests/KeychainTests.swift`

**Interfaces:**
- Produces: `struct Keychain { init(service: String = "io.github.bgzhangg.IapDeck.rdp"); func store(key: String, password: String) throws; func lookup(key: String) -> String?; func delete(key: String) throws }` — `kSecClassGenericPassword`, `kSecAttrAccount = key`; `store` sustituye si ya existe; `delete` de algo inexistente no es error.

- [ ] **Step 1: Tests** con `service: "io.github.bgzhangg.IapDeck.tests"` y borrado en `tearDown`:
  `testStoreLookupDelete`, `testStoreReplaces`, `testLookupMissingIsNil`, `testDeleteMissingIsNoError`, `testRoundTripUnusualPassword` (`"pä ss\\wörd/€"`).
- [ ] **Step 2:** `swift test` → FAIL. **Step 3:** Implementar. **Step 4:** `swift test` → PASS.
- [ ] **Step 5:** Commit `macos: núcleo — contraseñas RDP en el Llavero`.

### Task 8: App — proyecto Xcode, ventana y barra lateral

**Files:**
- Create: `macos/IAPDeck.xcodeproj` (target app macOS 14, bundle id `io.github.bgzhangg.IapDeck`, sin App Sandbox, depende del paquete local `IAPDeckCore` y de SwiftTerm `https://github.com/migueldeicaza/SwiftTerm` desde la última 1.x; target `IAPDeckTests`)
- Create: `macos/IAPDeck/IAPDeckApp.swift` (escena `Window` única, `Settings`, comandos), `AppDelegate.swift`, `AppModel.swift`, `SettingsView.swift`
- Create: `macos/IAPDeck/Sidebar/SidebarView.swift`, `VMRow.swift`, `AddProjectSheet.swift`, `GcloudMissingView.swift`
- Create: `macos/IAPDeck/Sessions/Session.swift`, `SessionTabsView.swift` (barra de pestañas y estado vacío; las pestañas SSH/RDP llegan en Tasks 9–10)
- Test: `macos/IAPDeckTests/AppModelTests.swift`
- Create: `macos/README.md` (requisitos: Xcode, `brew install --cask gcloud-cli`, Windows App; compilar y ejecutar), y sección «macOS» en `README.md` raíz que enlaza ahí

**Interfaces:**
- Consumes: todo el núcleo.
- Produces:
  - `struct ProjectState: Identifiable { let id: String; var instances: [Instance]; var error: String?; var isLoading: Bool }`
  - `enum SessionKind { case ssh, rdp }`; `@Observable final class Session: Identifiable { let id: UUID; let instance: Instance; let kind: SessionKind; func close() }` (Tasks 9–10 añaden el estado de cada tipo)
  - `@MainActor @Observable final class AppModel`:
    `init(config: Config, gcloud: GcloudEnvironment?, runner: @escaping ([String], [String: String]) async -> ProcessResult = runProcess)`,
    `var projects: [ProjectState]`, `var sessions: [Session]`, `var selectedSessionID: UUID?`, `var searchText: String`, `var gcloud: GcloudEnvironment?`,
    `func reload(project: String) async`, `func reloadAll() async`, `func addProject(_ id: String) async`, `func removeProject(_ id: String)`,
    `func powerAction(_ action: InstanceAction, on inst: Instance) async` (lanza la acción, sondea `describeStatus` cada 3 s hasta un estado no transitorio o 3 min, y recarga el proyecto),
    `func connect(_ inst: Instance) async` (VM no `RUNNING` → `pendingStart = inst` para que la vista pregunte; si ya hay una sesión RDP abierta a esa VM → la selecciona; si no, crea la sesión),
    `func startAndConnect(_ inst: Instance) async`, `func closeSession(_ id: UUID)`, `func closeAll()`, `var pendingStart: Instance?`,
    `func filtered(_ project: ProjectState) -> [Instance]` (búsqueda por nombre, IP o zona, sin distinguir mayúsculas)

- [ ] **Step 1: Tests de `AppModel`** con un `runner` falso que devuelve JSON fijo:
  `testReloadParsesInstances`, `testReloadErrorIsReadable` (stderr `"ERROR: (gcloud.compute.instances.list) Some requests did not succeed:\n - Required 'compute.instances.list' permission for 'projects/x'"` → `error == "Required 'compute.instances.list' permission for 'projects/x'"`),
  `testAuthErrorSuggestsLogin` (stderr de reautenticación → `error` contiene `"gcloud auth login"`),
  `testFilterByNameIPZone`, `testConnectStoppedVMAsksToStart` (`pendingStart` == inst, sin sesiones),
  `testConnectTwiceToSameWindowsVMReusesSession` (dos `connect` → una sola sesión, seleccionada),
  `testAddProjectPersists` (tras `addProject`, `Config` guardada contiene el proyecto).
- [ ] **Step 2:** `xcodebuild test -project macos/IAPDeck.xcodeproj -scheme IAPDeck -destination 'platform=macOS'` → FAIL.
- [ ] **Step 3:** Implementar `AppModel` y las vistas: `NavigationSplitView` según el boceto del spec; fila de VM (punto verde/ámbar/gris según `stateKind`, `apple.terminal`/`pc` como icono de SO, zona e IP en secundario); fila de proyecto con ⚠ y mensaje; menús contextuales (VM: Conectar, Encender, Apagar, Reiniciar con confirmación en Apagar/Reiniciar; proyecto: Actualizar, Quitar); doble clic = Conectar; alerta «X está apagada. ¿Encenderla y conectar?»; `GcloudMissingView` si `gcloud == nil` (texto con `brew install --cask gcloud-cli`, campo de ruta que guarda `Config.gcloudPath` y reintenta `GcloudLocator.resolve`); atajos ⌘N, ⌘F, ⌘R, ⌃⌘S, ⌃⇥/⌃⇧⇥, ⌘W (cierra la pestaña activa); Preferencias (ruta de gcloud, tamaño de letra). `AppDelegate`: `applicationShouldTerminateAfterLastWindowClosed` → true; `applicationShouldTerminate` pide confirmación si hay sesiones y llama a `closeAll()`.
- [ ] **Step 4:** `xcodebuild test ...` → PASS; `xcodebuild build ...` sin avisos nuevos.
- [ ] **Step 5: [Usuario]** Abrir la app desde el Finder (no desde la Terminal): añadir un proyecto real, ver sus VMs, buscar, apagar y encender una VM de prueba, comprobar un proyecto sin permisos.
- [ ] **Step 6:** Commit `macos: app — ventana, barra lateral y proyecto Xcode`.

### Task 9: App — pestaña SSH

**Files:**
- Create: `macos/IAPDeck/Sessions/SshSessionView.swift` (`NSViewRepresentable` de `LocalProcessTerminalView`)
- Modify: `macos/IAPDeck/Sessions/Session.swift`, `SessionTabsView.swift`

**Interfaces:**
- Consumes: `Commands.ssh`, `GcloudEnvironment.argv` y `.environment`, `Config.terminalFontSize`, `AppModel.closeSession`.
- Produces: `Session` de tipo `.ssh` con `var ended: Bool`, `func reconnect()`; `close()` termina el proceso (SIGTERM al hijo de la pty).

- [ ] **Step 1:** Implementar: `startProcess(executable: argv[0], args: Array(argv.dropFirst()), environment: ["K=V", …])`; `processTerminated` → `ended = true` y capa «Sesión terminada» con botón **Reconectar**; fuente monoespaciada del sistema al tamaño de `terminalFontSize`; ⌘C/⌘V; ⌘+clic abre enlaces (`NSWorkspace.open`).
- [ ] **Step 2:** `xcodebuild build ...` → BUILD SUCCEEDED.
- [ ] **Step 3: [Usuario]** Abrir tres SSH en paralelo; `exit` en una → «Sesión terminada» → Reconectar funciona; cerrar una pestaña y salir con ⌘Q (pide confirmación). Después, en la Terminal, `pgrep -fl "gcloud|ssh "` no muestra procesos de IAP Deck.
- [ ] **Step 4:** Commit `macos: app — pestaña SSH con SwiftTerm`.

### Task 10: App — pestaña RDP, credenciales y portapapeles

**Files:**
- Create: `macos/IAPDeck/Sessions/RdpSessionView.swift`, `CredentialsSheet.swift`, `PasswordClipboard.swift`
- Modify: `macos/IAPDeck/Sessions/Session.swift`, `macos/IAPDeck/Sidebar/SidebarView.swift` (menú «Cambiar credenciales…» en VMs Windows), `macos/README.md`
- Test: `macos/IAPDeckTests/PasswordClipboardTests.swift`

**Interfaces:**
- Consumes: `IapTunnel`, `Commands.tunnel`, `Config.rdpPort(for:isFree:)` (con `!isPortOpen`), `Config.rdpUser`/`setRdpUser`, `RdpFile`, `Keychain`, `GcloudErrors`.
- Produces:
  - `final class PasswordClipboard { init(pasteboard: NSPasteboard = .general, clearAfter: TimeInterval = 30); func copy(_ password: String); }` — escribe el texto y el tipo `org.nspasteboard.ConcealedType`; programa el borrado y solo borra si `pasteboard.changeCount` sigue siendo el de su escritura.
  - `Session` de tipo `.rdp` con `var state: RdpState` (`.connecting`, `.open(port: Int)`, `.failed(String)`, `.disconnected`, `.windowsAppMissing`), `func openInWindowsApp()`, `func reconnect()`, `func disconnect()`, `func copyPassword()`; `close()` para el túnel y borra el `.rdp`.

- [ ] **Step 1: Tests de `PasswordClipboard`** con `NSPasteboard(name: .init("IAPDeckTests-\(UUID())"))` y `clearAfter: 0.3`:
  `testCopyWritesStringAndConcealedType`, `testClearsAfterDelay`, `testDoesNotClearIfUserCopiedSomethingElse`.
- [ ] **Step 2:** `xcodebuild test ...` → FAIL. **Step 3:** Implementar `PasswordClipboard`. **Step 4:** `xcodebuild test ...` → PASS.
- [ ] **Step 5:** Implementar la sesión RDP y su vista según el spec («Pestaña RDP», «Contraseña y portapapeles»): primera conexión a una VM Windows sin usuario guardado → `CredentialsSheet` (usuario, dominio, contraseña, casilla «Guardar contraseña en el Llavero» marcada); puerto fijo con `Config.rdpPort` y `save()`; puerto ocupado → mensaje y botón «Usar otro puerto solo esta vez» (`freePort()`); `.rdp` en `FileManager.default.temporaryDirectory/IAPDeck-rdp/` con `RdpFile.write`; abrir con `NSWorkspace.shared.open([url], withApplicationAt:configuration:)` buscando `com.microsoft.rdc.macos` con `urlForApplication(withBundleIdentifier:)` (si no está → `.windowsAppMissing` con botón a `macappstore://apps.apple.com/app/id1295203466`); si hay contraseña guardada, `PasswordClipboard.copy` y aviso «Contraseña copiada: pégala con ⌘V en Windows App»; botones Abrir de nuevo en Windows App, Copiar contraseña, Reconectar, Desconectar; `onUnexpectedExit` → `.failed(mensaje)` con Reconectar.
- [ ] **Step 6:** `xcodebuild test ...` y `xcodebuild build ...` → PASS / BUILD SUCCEEDED.
- [ ] **Step 7: [Usuario]** Conectar a la VM Windows: se pide usuario y contraseña la primera vez; Windows App abre la sesión; ⌘V pega la contraseña; a los 30 s el portapapeles queda vacío; volver a conectar usa el mismo puerto; Desconectar cierra el túnel; cerrar la pestaña borra el `.rdp`; «Cambiar credenciales…» permite olvidar la contraseña (y desaparece del Llavero: `security find-generic-password -s io.github.bgzhangg.IapDeck.rdp` no la encuentra).
- [ ] **Step 8:** Completar `macos/README.md` (uso, atajos, RDP con Windows App y portapapeles, dónde está la config). Commit `macos: app — RDP con Windows App y contraseña del Llavero`.
