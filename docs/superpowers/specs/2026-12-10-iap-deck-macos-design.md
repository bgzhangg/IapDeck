# IAP Deck para macOS — diseño

## Intención

El usuario trabaja con IAP Deck a diario en Bazzite (Linux) y también va a usar un Mac.
Quiere la misma herramienta en los dos sitios: lista de proyectos y VMs de Google
Cloud, y muchas sesiones SSH/RDP por IAP en paralelo, cada una en su pestaña.

La versión de Linux (Python + GTK 4, en `iapdeck/`) no sirve en Mac tal cual (VTE y
libsecret solo existen en Linux, y la integración es la de un escritorio Linux). El usuario
prefiere una **app nativa de Mac** a portar la de GTK, aunque eso suponga mantener dos
interfaces. Las dos versiones conviven en este mismo repositorio.

Se sigue el mismo proceso que con Linux: una v1 con lo esencial y después se van
añadiendo funciones poco a poco.

## Objetivos (v1)

Los mismos que la v1 de Linux (`2026-12-03-iap-deck-design.md`):

- Barra lateral: proyectos añadidos por el usuario → VMs, con estado (punto de color),
  zona, IP interna, Windows/Linux, y búsqueda (nombre, IP o zona).
- Doble clic / botón Conectar:
  - VM Linux → pestaña con terminal SSH integrada.
  - VM Windows → túnel IAP en un puerto local fijo por VM + sesión RDP en **Windows App** de
    Microsoft (ver «RDP»).
- Muchas sesiones en paralelo, cada una en su pestaña; cerrar la pestaña cierra su túnel
  y su proceso.
- Reconectar una sesión caída.
- Contraseña RDP opcional guardada en el **Llavero de macOS**, que IAP Deck copia al
  portapapeles al abrir la sesión (ver «RDP»).
- Encender / apagar / reiniciar una VM desde el menú contextual.
- Errores de `gcloud` legibles (proyecto sin permisos, API desactivada, sesión de gcloud
  caducada) en la fila del proyecto o en la pestaña, nunca un fallo de la app.

## No objetivos (v1)

Todo lo que Linux añadió después de su v1 queda para versiones posteriores, en este
orden aproximado de prioridad (decide el usuario cuando llegue el momento):
favoritos y grupos, restaurar sesiones, actualización automática de la lista, opciones de
SSH por VM (usuario y clave), opciones de RDP por VM, varias cuentas de gcloud e inicio de
sesión desde la app, túneles a cualquier puerto, transferencia de archivos, puerto serie,
restablecer contraseña de Windows, mosaico de terminales con «Escribir en todas»,
notificaciones, FreeRDP como alternativa a Windows App.

También fuera: App Store, firma/notarización, actualizaciones automáticas de la app,
compartir código con la versión de Linux.

## Anti-objetivos

- Pasar contraseñas por la línea de comandos o escribirlas en disco fuera del Llavero
  (ni en el `.rdp` ni en `config.json`).
- Reimplementar autenticación OAuth: se usa la sesión de `gcloud` del usuario.
- Que se sienta como una app de Linux trasplantada: atajos, menús, Preferencias y
  ventanas siguen las convenciones de macOS.
- Romper o mover la versión de Linux: `iapdeck/`, `bin/`, `scripts/`, `tests/` no cambian.

## Restricciones

- **Se compila en un Mac con Xcode.** El código se escribe y prueba en el Mac del usuario
  (sesión local de Claude Code). macOS 14 Sonoma o posterior.
- **Sin App Sandbox**: la app lanza `gcloud`, `ssh` y lee `~/.config/gcloud`. Uso personal,
  sin firma de distribución (firma local de desarrollo de Xcode).
- **PATH**: una app abierta desde el Finder no hereda el PATH del shell. `gcloud` se busca
  en este orden: ruta guardada en Preferencias, `/opt/homebrew/bin`, `/usr/local/bin`,
  `~/google-cloud-sdk/bin`, y como último recurso el PATH de un shell de login
  (`$SHELL -l -c 'command -v gcloud'`). Los procesos hijos (`gcloud`, que a su vez lanza
  `ssh` y Python) reciben un PATH que incluye el directorio de `gcloud`, `/usr/bin` y `/bin`.
  Además, al arrancar se captura **el entorno completo** de un shell de login
  (`$SHELL -l -c 'env -0'`, con tiempo límite) y se pasa a los procesos hijos, para que
  `gcloud` use la misma cuenta, configuración, Python y proxy que en la Terminal
  (`CLOUDSDK_*`, `HTTPS_PROXY`…). Si falla, se usa el entorno de la app más el PATH de arriba.
  Si no se encuentra, la ventana muestra un aviso con cómo instalarlo
  (`brew install --cask gcloud-cli`) y un campo para indicar la ruta.
- **RDP no se puede incrustar** en la pestaña (igual que en Linux): la sesión vive en
  Windows App, en su propia ventana.
- **Windows App no informa** de cuándo empieza o termina cada sesión (un solo proceso con
  muchas ventanas). IAP Deck no puede saber si el usuario cerró la ventana de RDP: la
  pestaña mantiene el túnel hasta que el usuario pulsa Desconectar o cierra la pestaña.

## Enfoques considerados

1. **Reutilizar la app GTK en Mac** (GTK por Homebrew + adaptadores por plataforma):
   un solo código, pero aspecto no nativo y sin terminal integrada (VTE no existe en Mac).
   Descartado: el usuario quiere app nativa.
2. **App nativa SwiftUI (elegido)**, con piezas de AppKit donde SwiftUI no llega,
   **SwiftTerm** para la terminal y **Windows App** para RDP. Núcleo reescrito en Swift
   (el de Python son ~560 líneas). Cada función nueva se hace dos veces: es el precio
   aceptado de lo nativo.
3. **AppKit puro**: más control, el doble de código para la misma interfaz. Descartado.
   Electron/Tauri: no nativos. Descartados.

Para RDP se consideraron:

- **FreeRDP (`sdl-freerdp` de Homebrew)**: igual que Linux, credenciales desde el
  Llavero sin preguntar; ventana poco «de Mac» (Retina, varios monitores, teclado).
- **Windows App de Microsoft (elegido por el usuario)**: ventana nativa, Retina,
  pantalla completa, varios monitores, buen portapapeles. Windows App no acepta la
  contraseña desde el `.rdp` en Mac, así que IAP Deck la guarda en el Llavero y la deja en
  el portapapeles para pegarla (elegido por el usuario frente a teclearla cada vez o
  adelantar FreeRDP).

## Diseño

### Ubicación en el repositorio

```
macos/
  IAPDeck.xcodeproj          ← proyecto de la app (target macOS, sin sandbox)
  IAPDeck/                   ← código de la app (SwiftUI/AppKit)
  IAPDeckCore/               ← paquete Swift local, sin SwiftUI/AppKit
    Package.swift
    Sources/IAPDeckCore/
    Tests/IAPDeckCoreTests/
  README.md                  ← instalación y uso en Mac
```

El `README.md` raíz gana una sección corta «macOS» que enlaza a `macos/README.md`.
Se añaden a `.gitignore` las entradas de Xcode (`xcuserdata/`, `DerivedData/`, `.build/`).

### Núcleo: `IAPDeckCore` (paquete Swift, probado con `swift test`)

Equivale a `model.py`, `commands.py`, `config.py`, `tunnel.py` y `errors.py` de Linux.
Solo Foundation y Security (sin SwiftUI/AppKit); se puede probar sin pantalla.

| Tipo | Responsabilidad (espejo de Linux) |
|---|---|
| `Instance` | `project, zone, name, status, os (.windows/.linux), internalIP`; `isRunning`, `stateKind` (running/transition/stopped), `key = "project/zone/name"`. `parseInstances(project:json:)` con la misma detección de SO (licencias con "windows" o `guestOsFeatures` `WINDOWS`), zona = último segmento de la URL, orden por nombre |
| `Commands` | Mismas líneas de `gcloud` que `commands.py`: `listInstances`, `ssh` (`--tunnel-through-iap`), `tunnel` (`start-iap-tunnel NAME PORT --local-host-port=localhost:LOCAL`), `instanceAction` (start/stop/reset, `--async`) |
| `RdpFile` | Genera el contenido del archivo `.rdp` (ver «RDP») |
| `Keychain` | `store(key:password:)`, `lookup(key:)`, `delete(key:)` sobre `kSecClassGenericPassword`, servicio `io.github.bgzhangg.IapDeck.rdp`, cuenta = clave de la VM. Solo Security.framework |
| `GcloudErrors` | `message(fromStderr:)` e `isAuthError(_:)`, mismas reglas que `errors.py` |
| `Config` | JSON con **el mismo formato que Linux** (claves `projects`, `rdp`, …; las claves desconocidas se conservan al guardar, para que un archivo copiado de Linux no pierda nada). Ruta: `~/Library/Application Support/IAP Deck/config.json`. Escritura atómica |
| `IapTunnel` | Puerto preferido opcional (falla con mensaje claro si está ocupado) o puerto libre, lanza `gcloud compute start-iap-tunnel`, espera a que `127.0.0.1:port` acepte TCP (30 s), error con el stderr de gcloud si el proceso muere, `stop()` cancela también un arranque en curso y nunca deja procesos huérfanos. Interfaz `async` |
| `GcloudLocator` | Encuentra `gcloud` y construye el entorno de los procesos hijos (entorno del shell de login + PATH, ver «PATH») |

Los tests cubren lo mismo que `tests/` de Linux (incluido el túnel con un proceso falso
que abre un puerto, y uno que falla) más el contenido del `.rdp` y el localizador de gcloud
con rutas simuladas.

### App: `IAPDeck`

**Ventana principal** (`NavigationSplitView`):

```
┌──────────────────────┬─────────────────────────────────────────────┐
│ 🔍 Buscar             │ [web-01 ×] [db-02 ×] [win-ad ×]              │
│ ▾ mi-proyecto      ⟳ │                                             │
│   ● web-01  🐧 a     │   (terminal SSH de web-01)                  │
│   ● db-02   🐧 b     │                                             │
│   ○ win-ad  ⊞ a      │                                             │
│ ▸ otro-proyecto ⚠    │                                             │
│ +                    │                                             │
└──────────────────────┴─────────────────────────────────────────────┘
```

- Barra lateral: lista con secciones por proyecto (`List` + `DisclosureGroup`). Fila de VM:
  punto de estado, nombre, icono de SO, zona e IP como texto secundario. Fila de proyecto
  con error: icono ⚠ y el mensaje legible debajo. Menú contextual de la VM: Conectar,
  Encender, Apagar, Reiniciar (Apagar/Reiniciar piden confirmación). Menú contextual del
  proyecto: Actualizar, Quitar proyecto.
- Zona de sesiones: **barra de pestañas propia** dentro de la columna de detalle (como el
  `Adw.TabView` de Linux), no las pestañas de ventana de macOS, para que la barra lateral
  sea una sola. Sin sesiones: estado vacío con «Haz doble clic en una VM para conectar».
- VM apagada → Conectar ofrece encenderla y conecta cuando esté `RUNNING`.

**Pestaña SSH**: `LocalProcessTerminalView` de SwiftTerm ejecutando el comando `ssh`
del núcleo con el entorno de `GcloudLocator`. Copiar/pegar con ⌘C/⌘V, ⌘+clic abre enlaces.
Al terminar el proceso: «Sesión terminada» y botón Reconectar.

**Pestaña RDP**:

1. Abre el túnel (`IapTunnel`, puerto 3389 remoto → **puerto local fijo por VM**).
   Así cada VM tiene siempre la misma dirección (`localhost:PUERTO`) y Windows App puede
   recordar su contraseña y su certificado. El puerto se asigna la primera vez (el primero
   libre desde 33890 que no use otra VM) y se guarda en `Config` bajo la clave nueva
   `rdp_ports` (`{ "project/zone/name": 33890 }`); Linux la ignora y la conserva. Si al
   conectar ese puerto está ocupado por otro proceso, la pestaña lo dice y ofrece usar uno
   libre solo esta vez.
2. Escribe un `.rdp` en un directorio temporal privado de la app (permisos 0600) y lo abre
   con Windows App (`NSWorkspace.open(_:withApplicationAt:configuration:)`, app con
   bundle id `com.microsoft.rdc.macos`).
3. La pestaña muestra: VM, `localhost:PUERTO`, estado del túnel, y botones
   **Abrir de nuevo en Windows App**, **Reconectar** (túnel nuevo + `.rdp` nuevo) y
   **Desconectar** (cierra el túnel). Si el proceso del túnel muere, la pestaña lo dice
   con el error de gcloud y ofrece Reconectar.
4. Cerrar la pestaña cierra el túnel y borra el `.rdp`.

Contenido del `.rdp` (sin contraseña):
`full address:s:localhost:PUERTO`, `username:s:DOMINIO\usuario` (o solo usuario) si está
guardado, título con el nombre de la VM, resolución dinámica, portapapeles activado.

Usuario y dominio por VM se guardan en `Config` (`rdp`, mismo formato que Linux). La
primera vez que se conecta a una VM Windows, un diálogo pide usuario, dominio y
contraseña, con la casilla «Guardar contraseña en el Llavero» (marcada por defecto).
Todo es opcional: si se deja vacío, Windows App preguntará. El menú contextual de la VM
Windows tiene «Cambiar credenciales…» para editarlas u olvidar la contraseña.

**Contraseña y portapapeles**: si la VM tiene contraseña en el Llavero, al abrir el `.rdp`
IAP Deck la copia al portapapeles, marcada como oculta
(`org.nspasteboard.ConcealedType`, para que los gestores de portapapeles no la guarden), y
la pestaña dice «Contraseña copiada: pégala con ⌘V en Windows App». A los 30 segundos la
borra, solo si el portapapeles sigue conteniendo lo que puso IAP Deck (comprobando
`changeCount`). La pestaña tiene también el botón **Copiar contraseña**, que repite el
proceso. Si en el primer punto de control resulta que Windows App ya recuerda la
contraseña por VM, el usuario puede simplemente no guardarla y todo funciona igual.

Si Windows App no está instalada: aviso en la pestaña con botón para abrirla en la
App Store.

**Menús y atajos** (convenciones de Mac):

| Acción | Atajo |
|---|---|
| Añadir proyecto | ⌘N |
| Buscar VM | ⌘F |
| Actualizar | ⌘R |
| Cerrar pestaña | ⌘W |
| Pestaña siguiente / anterior | ⌃⇥ / ⌃⇧⇥ |
| Mostrar/ocultar barra lateral | ⌃⌘S |
| Preferencias (ruta de gcloud, tamaño de letra de la terminal) | ⌘, |

**Una sola ventana** (`Window`, no `WindowGroup`). Cerrar la ventana equivale a salir de la
app. Si hay sesiones abiertas, al cerrar la ventana o salir (⌘Q) se pide confirmación; al
salir se cierran todos los túneles y procesos SSH. Así las sesiones pueden vivir en el estado
de la ventana, sin túneles corriendo sin interfaz.

**Textos de la UI en español**, como en Linux.

### Identidad

- Nombre «IAP Deck», bundle id `io.github.bgzhangg.IapDeck` (igual que Linux).
- Icono: provisional (símbolo SF) en v1.

## Decisiones tomadas en el diseño (revisables)

- SwiftUI + SwiftTerm + Windows App; macOS 14+; sin sandbox; sin App Store.
- Núcleo como paquete Swift aparte para poder probarlo sin pantalla.
- Mismo formato de `config.json` que Linux, en la ruta estándar de Mac.
- Barra de pestañas propia en lugar de pestañas de ventana de macOS.
- La contraseña RDP vive solo en el Llavero; nunca en `config.json`, el `.rdp` ni argv.
- Puerto local fijo por VM para RDP (clave `rdp_ports` en la config).
- Una sola ventana; cerrarla sale de la app.
- Los procesos hijos heredan el entorno del shell de login del usuario.

## Lo que queda al constructor

- Cómo se crea el proyecto Xcode (a mano o con XcodeGen), organización de archivos
  dentro de `IAPDeck/`, y si SwiftTerm entra por Swift Package Manager con la versión
  que corresponda.
- Claves exactas del `.rdp` que Windows App respeta (comprobarlas a mano en el Mac).
- Detalles visuales: colores del punto de estado, iconos de SO, espaciado.
- Cómo se refresca el estado de una VM tras Encender/Apagar (sondeo con
  `instances describe` o recargar el proyecto).

## Cómo se verifica

- El agente que programa en el Mac ejecuta `swift test` (núcleo) y `xcodebuild` (app).
- Lo que necesita interfaz o GCP real lo comprueba el usuario en puntos de control del
  plan, con sus propios proyectos: una VM Linux, una VM Windows y una VM que se pueda
  apagar y encender. Windows App instalada desde la App Store.
- **Primer punto de control, antes de construir la pestaña RDP completa**: con un túnel
  abierto a mano (`gcloud compute start-iap-tunnel VM 3389 --local-host-port=localhost:33890`)
  y un `.rdp` mínimo, comprobar qué claves respeta Windows App y si recuerda contraseña y
  certificado al reconectar al mismo puerto.

## Revisión (para el plan)

Los mismos puntos que Linux, adaptados:

- Proyecto sin permisos / API Compute desactivada → error legible en la barra lateral.
- Sesión de gcloud caducada → mensaje que diga que hay que ejecutar `gcloud auth login`.
- `gcloud` no encontrado al abrir desde el Finder → aviso útil, no un fallo.
- VM apagada → Conectar ofrece encenderla.
- El túnel no llega a abrir el puerto → la pestaña muestra el error de gcloud.
- Cerrar pestaña / salir de la app → no quedan procesos `gcloud` ni `ssh` huérfanos.
- Contraseña con espacios, `\` o caracteres no ASCII → se guarda y se copia literal.
- El usuario copia otra cosa antes de los 30 s → IAP Deck no borra su portapapeles.
- `config.json` copiado de Linux (con favoritos, grupos, etc.) → se carga y, al guardar,
  conserva las claves que la v1 de Mac no usa.
