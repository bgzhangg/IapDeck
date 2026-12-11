# IAP Deck macOS — organizaciones, buscador y cuentas: plan de implementación

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** La barra lateral de la app de Mac muestra todos los proyectos de la cuenta agrupados por organización, con carga de VMs al desplegar y buscador, y la app gestiona cuentas e inicio de sesión de gcloud.

**Architecture:** El núcleo (`IAPDeckCore`) gana parsers puros (proyectos, organizaciones, carpetas, cuentas), la construcción del árbol y el filtro de búsqueda, todo sin UI. `AppModel` orquesta las llamadas a gcloud (con el runner inyectable de siempre) y guarda el árbol, la caché de VMs por proyecto, los proyectos desplegados y la cuenta. La pestaña de inicio de sesión reutiliza la terminal SwiftTerm de SSH con otro comando.

**Tech Stack:** Swift 6 / SwiftUI (macOS 14), SwiftTerm 1.99.4, Swift Testing, `macos/test.sh`.

**Spec:** `docs/superpowers/specs/2026-12-10-iap-deck-macos-orgs-auth-design.md` (amplía `2026-12-10-iap-deck-macos-design.md`).

## Global Constraints

- Todo vive en `macos/`; no se toca `iapdeck/`, `bin/`, `scripts/`, `tests/`.
- `IAPDeckCore` importa solo Foundation y Security.
- Procesos con argv, nunca vía shell. Comandos de gcloud empiezan por `"gcloud"` y pasan por `GcloudEnvironment.argv`.
- Textos de la interfaz en español.
- `config.json` sigue siendo compatible con Linux: `projects` = proyectos añadidos a mano; lo propio de Mac va bajo la clave `macos` (`macos.expanded_projects`).
- Vistas con `@ViewState` (no `@State`); tests con Swift Testing; suite con `macos/test.sh`.

## Review Focus

1. Cuenta sin permiso para `organizations list` → los proyectos se agrupan como «Organización ID», nunca desaparecen. (Test en Task 2 y Task 3.)
2. Carpeta anidada o sin acceso → el proyecto va a su organización o a «Carpetas sin acceso»; un ciclo o una profundidad absurda no cuelga la app. (Task 2.)
3. Tokens caducados al listar proyectos → aviso con «Iniciar sesión» y los proyectos añadidos a mano siguen visibles. (Task 3 / Task 5.)
4. Proyecto añadido a mano que también aparece en la lista de la cuenta → una sola fila, en su organización. (Task 2.)
5. Cambiar de cuenta con proyectos desplegados → se vacía la caché de VMs y se recargan árbol y desplegados con la cuenta nueva. (Task 5.)

---

### Task 1: Núcleo — comandos, parsers y config

**Files:**
- Modify: `macos/IAPDeckCore/Sources/IAPDeckCore/Commands.swift`
- Create: `macos/IAPDeckCore/Sources/IAPDeckCore/CloudProjects.swift`
- Create: `macos/IAPDeckCore/Sources/IAPDeckCore/Accounts.swift`
- Modify: `macos/IAPDeckCore/Sources/IAPDeckCore/Config.swift`
- Test: `macos/IAPDeckCore/Tests/IAPDeckCoreTests/CloudProjectsTests.swift`, `AccountsTests.swift`, `CommandsTests.swift`, `ConfigTests.swift`

**Interfaces — Produces:**
- `Commands.listProjects() -> ["gcloud","projects","list","--format","json"]`
- `Commands.listOrganizations() -> ["gcloud","organizations","list","--format","json"]`
- `Commands.describeFolder(_ id: String) -> ["gcloud","resource-manager","folders","describe",id,"--format","json"]`
- `Commands.listAccounts() -> ["gcloud","auth","list","--format","json"]`
- `Commands.setAccount(_ a: String) -> ["gcloud","config","set","account",a]`
- `Commands.login(account: String?) -> ["gcloud","auth","login"] (+ [account])`
- `public struct ResourceRef: Equatable, Hashable, Sendable { enum Kind { organization, folder }; kind; id: String }` with `static func parse(_ s: String) -> ResourceRef?` for `"organizations/123"` / `"folders/456"`.
- `public struct CloudProject: Identifiable, Equatable, Hashable, Sendable { id: String; name: String; parent: ResourceRef? }`
- `public func parseProjects(json: Data) throws -> [CloudProject]` — only `lifecycleState == "ACTIVE"` (or missing); `parent {type,id}` → `ResourceRef` (`type` "organization" / "folder"); `name` falls back to `projectId`.
- `public struct Organization: Equatable, Sendable { id: String; displayName: String }`; `public func parseOrganizations(json: Data) throws -> [Organization]` (`name: "organizations/ID"`).
- `public func parseFolderParent(json: Data) throws -> ResourceRef?` (`parent` field).
- `public struct GcloudAccounts: Equatable { accounts: [String]; active: String? }`; `public func parseAccounts(json: Data) throws -> GcloudAccounts`.
- `Config.expandedProjects: [String]` (get/set, under `macos.expanded_projects`).

- [ ] **Step 1: Tests (RED).** `testParseProjectsActiveOnlyWithParents` (org parent, folder parent, no parent, DELETE_REQUESTED skipped, missing name → id); `testParseOrganizations`; `testParseFolderParent` (org, folder, missing → nil); `testResourceRefParse` (bad strings → nil); `testParseAccounts` (active + inactive; none active → nil; `[]`); commands tests with the exact arrays above; `testExpandedProjectsRoundTripKeepsLinuxKeys` (save/load, `projects` untouched).
- [ ] **Step 2:** `IAPDeckCore/test.sh` → fails to compile / fails.
- [ ] **Step 3:** Implement with `JSONSerialization` (same style as `parseInstances`); malformed JSON throws.
- [ ] **Step 4:** `IAPDeckCore/test.sh` → all pass.
- [ ] **Step 5:** Commit `macos: núcleo — proyectos, organizaciones y cuentas de gcloud`.

### Task 2: Núcleo — árbol por organización y búsqueda

**Files:**
- Create: `macos/IAPDeckCore/Sources/IAPDeckCore/ProjectTree.swift`
- Test: `macos/IAPDeckCore/Tests/IAPDeckCoreTests/ProjectTreeTests.swift`

**Interfaces — Consumes:** Task 1 types. **Produces:**
- `public func resolveFolderOrganizations(_ folders: Set<String>, parentOf: (String) async -> ResourceRef?) async -> [String: String]` — folder id → organization id; walks up with a shared cache; a folder whose chain fails (nil) or exceeds 20 levels or loops is absent from the result.
- `public struct ProjectGroup: Identifiable, Equatable, Sendable { enum Kind { manual, organization, noAccessFolders, noOrganization }; id: String; title: String; kind: Kind; projects: [CloudProject] }`
  - ids: `"manual"`, `"org:<id>"`, `"no-access"`, `"no-org"`; titles: «Añadidos a mano», displayName or «Organización <id>», «Carpetas sin acceso», «Sin organización».
- `public func buildProjectGroups(projects: [CloudProject], organizations: [Organization], folderOrganizations: [String: String], manual: [String]) -> [ProjectGroup]`
  - manual ids not in `projects` → group «Añadidos a mano» first (as `CloudProject(id:, name: id, parent: nil)`, in config order);
  - then organization groups sorted by title (`localizedStandardCompare`), then «Sin organización», then «Carpetas sin acceso»; empty groups omitted;
  - projects inside a group sorted by name, then id.
- `public struct FilteredProject: Equatable { project: CloudProject; instances: [Instance]?; vmMatch: Bool }`, `public struct FilteredGroup: Equatable { group: ProjectGroup; projects: [FilteredProject] }`
- `public func filterGroups(_ groups: [ProjectGroup], instances: [String: [Instance]], query: String) -> [FilteredGroup]` — case-insensitive, trimmed:
  - empty query → everything, `instances` as loaded (nil if not loaded), `vmMatch` false;
  - group title matches → all its projects, unfiltered instances;
  - project name or id matches → that project, unfiltered instances;
  - else loaded VMs matching name / internal IP / zone → project with only those, `vmMatch` true;
  - groups with no shown project are dropped.

- [ ] **Step 1: Tests (RED).** `testFolderChainResolvesToOrganization` (folder→folder→org, parentOf called once per folder thanks to the cache); `testFolderWithoutAccessIsAbsent`; `testFolderLoopStops`; `testGroupsOrderAndTitles` (two orgs out of order, unknown org «Organización 42», no-parent, no-access folder, manual-only project first); `testManualProjectListedByAccountAppearsOnce`; `testFilterByOrganization`, `testFilterByProjectNameOrId`, `testFilterByVMKeepsOnlyMatches` (`vmMatch` true), `testFilterIgnoresUnloadedProjectsForVMs`, `testEmptyQueryShowsAll`.
- [ ] **Step 2:** run → fails.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `IAPDeckCore/test.sh` → all pass.
- [ ] **Step 5:** Commit `macos: núcleo — árbol de proyectos por organización y búsqueda`.

### Task 3: App — modelo del árbol y carga al desplegar

**Files:**
- Modify: `macos/IAPDeck/AppModel.swift`
- Modify: `macos/IAPDeckTests/AppModelTests.swift` (FakeRunner + tests existentes que usan `model.projects`)

**Interfaces — Consumes:** Tasks 1–2. **Produces (on `AppModel`):**
- `var groups: [ProjectGroup]`, `var isLoadingTree: Bool`, `var treeError: String?`
- `var projectStates: [String: ProjectState]` (replaces `projects: [ProjectState]`; entry exists once a project has been loaded or is loading)
- `var expandedProjects: Set<String>` (initialised from `config.expandedProjects`)
- `var authProblem: String?` — banner text; set by any gcloud call failing with an auth error.
- `func reloadTree() async` — runs `listProjects` and `listOrganizations` concurrently; org failure is ignored; resolves folders with `describeFolder` through `resolveFolderOrganizations`; builds `groups` with `config.projects` as manual. On `listProjects` failure: `treeError` = readable message, `groups` = manual group only.
- `func setExpanded(_ project: String, _ expanded: Bool) async` — updates set, `config.expandedProjects` (sorted), saves; loads the project if expanding and it has no state.
- `func reload(project:) async` (same behaviour, now into `projectStates`).
- `func reloadAll() async` — `refreshAccounts()` (Task 5; until then a no-op stub is fine), `reloadTree()`, then every expanded project concurrently.
- `var filteredGroups: [FilteredGroup]` — `filterGroups(groups, instances: loaded instances, query: searchText)`.
- `func instance(forKey:)` searches `projectStates`.
- `addProject` appends to manual (config) then `reloadTree()` and expands it; `removeProject` only for manual ids.
- `readableError` stays static; a new instance method `report(_ result: ProcessResult) -> String` returns it and, for auth errors, sets `authProblem` = «La sesión de gcloud ha caducado.» (with « de CUENTA» when known). The readable text for auth errors becomes «La sesión de gcloud ha caducado. Pulsa «Iniciar sesión».».

- [ ] **Step 1: Tests (RED).** FakeRunner gains `responses: [String: ProcessResult]` matched by `argv.dropFirst().joined(separator: " ")` prefix (e.g. `"projects list"`, `"organizations list"`, `"resource-manager folders describe f1"`, `"auth list"`), falling back to today's behaviour. New tests: `testReloadTreeGroupsByOrganization`; `testReloadTreeWithoutOrgPermission`; `testReloadTreeAuthErrorKeepsManualAndSetsBanner`; `testExpandLoadsOnceAndPersists` (instances list called once, `config.expandedProjects` saved, reload from disk sees it); `testReloadAllReloadsExpandedOnly`; `testSearchFiltersLoadedVMs`. Adapt the existing tests to `projectStates`.
- [ ] **Step 2:** `./test.sh` → fails.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `./test.sh` → all pass.
- [ ] **Step 5:** Commit `macos: app — árbol de organizaciones y carga al desplegar`.

### Task 4: App — barra lateral en árbol con buscador

**Files:**
- Modify: `macos/IAPDeck/Sidebar/SidebarView.swift`
- Create: `macos/IAPDeck/Sidebar/ProjectRow.swift`

**Interfaces — Consumes:** Task 3 (`filteredGroups`, `expandedProjects`, `setExpanded`, `projectStates`, `isLoadingTree`, `treeError`).

- [ ] **Step 1:** `List(selection:)` with one `Section(isExpanded:)` per `FilteredGroup` (always expanded while searching; otherwise a local `collapsedGroups` set), and per project a `DisclosureGroup(isExpanded:)` bound to `expandedProjects` / `setExpanded` (forced open while searching when `vmMatch`). VM rows unchanged (`VMRow`, tag = key, same context menu and double-click). Project label (`ProjectRow`): name, id in secondary when different, spinner while loading, ⚠ with the error as help; under it the error line as today. Project context menu: Actualizar; «Quitar proyecto» only in the manual group. Search placeholder «Buscar organización, proyecto o VM». Tree spinner/`treeError` shown above the list. Empty state when there are no groups and nothing loading.
- [ ] **Step 2:** `swift build` (via `./test.sh`) green; launch with a fake gcloud (Task 6) to see it.
- [ ] **Step 3:** Commit `macos: app — barra lateral por organización con buscador`.

### Task 5: App — cuentas e inicio de sesión

**Files:**
- Modify: `macos/IAPDeck/AppModel.swift`, `macos/IAPDeck/Sessions/Session.swift`, `macos/IAPDeck/Sessions/SshSession.swift`, `macos/IAPDeck/Sessions/SessionTabsView.swift`, `macos/IAPDeck/Sidebar/SidebarView.swift`
- Create: `macos/IAPDeck/Sidebar/AccountHeader.swift`
- Test: `macos/IAPDeckTests/AppModelTests.swift`, `macos/IAPDeckTests/SshSessionTests.swift`

**Interfaces — Produces:**
- `SessionKind.login`; `Session.instance` becomes `Instance?`, `Session.init(instance: Instance?, kind:, title: String)`; callers use `instance?.key`.
- `SshSession.init(command: [String], gcloud: GcloudEnvironment, fontSize: Int)` plus `convenience init(instance:gcloud:fontSize:)` using `Commands.ssh`; `var onExit: ((Int32?) -> Void)?` called when the process ends (not on `close()`).
- On `AppModel`: `var account: String?`, `var accounts: [String]`; `func refreshAccounts() async` (`listAccounts`; none active → `authProblem` = «No hay ninguna cuenta activa en gcloud.»; success with active → clears an account-missing `authProblem`); `func switchAccount(_:) async` (`setAccount`; on success: `projectStates` emptied, `authProblem = nil`, `reloadAll()`; on failure `alertMessage`); `func openLogin(account: String?)` (one login tab at a time: reuse/select the existing one; title «Inicio de sesión»; built by `loginFactory: ((String?) -> Session)?`, default live SshSession with `Commands.login`, `onExit` → `loginEnded`); `func loginEnded(_ id: UUID, code: Int32?) async` (code 0 → close tab, `authProblem = nil`, `reloadAll()`; else keep the tab).
- `AccountHeader`: Menu with the account (or «Sin cuenta activa»), list with ✓ on the active one, «Añadir otra cuenta…» (`openLogin(nil)`), «Iniciar sesión de nuevo» (`openLogin(account)`). Banner under it when `authProblem != nil`: text + button «Iniciar sesión» (`openLogin(account)`).
- Tab icon for `.login`: `person.badge.key`; status dot like SSH.

- [ ] **Step 1: Tests (RED).** `testRefreshAccounts`; `testNoActiveAccountSetsBanner`; `testSwitchAccountClearsCacheAndReloads` (calls `config set account b`, then `projects list` again, expanded project's instances list again); `testOpenLoginOnlyOnce`; `testLoginSuccessClosesTabAndClearsBanner`; `testLoginFailureKeepsTab`; `testLoginCommand` (`Commands.login(account: "a@b")`).
- [ ] **Step 2:** `./test.sh` → fails.
- [ ] **Step 3:** Implement; replace the «Ejecuta gcloud auth login en la Terminal» guidance wherever it appears.
- [ ] **Step 4:** `./test.sh` → all pass.
- [ ] **Step 5:** Commit `macos: app — cuentas de gcloud e inicio de sesión`.

### Task 6: Prueba con gcloud falso y documentación

**Files:**
- Modify: `macos/README.md` (barra lateral por organización, cuentas, `macos.expanded_projects`)

- [ ] **Step 1:** Fake `gcloud` script in the scratchpad answering `projects list`, `organizations list`, `resource-manager folders describe`, `auth list`, `compute instances list`; launch the built app with `IAPDECK_CONFIG`; check in the fake's log that the expected commands ran and no crash.
- [ ] **Step 2:** Update README; `./test.sh` green.
- [ ] **Step 3:** Commit `macos: documentación de organizaciones y cuentas`.
- [ ] **[Usuario]:** with the real account — several organizations, folders, switching account, logging in, tokens expired.
