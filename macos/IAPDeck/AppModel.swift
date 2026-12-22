import Foundation
import IAPDeckCore
import Observation

public typealias ProcessRunnerFunction = @Sendable ([String], [String: String]) async -> ProcessResult

/// Estado de un proyecto en la barra lateral.
public struct ProjectState: Identifiable, Equatable {
    public let id: String
    public var instances: [Instance] = []
    public var error: String?
    public var isLoading = false
    /// Ya se cargaron sus VMs al menos una vez (aunque no tenga ninguna).
    public var loaded = false

    public init(id: String) { self.id = id }
}

/// Una VM favorita: cargada (`instance`) o, si no, el motivo (`note`).
public struct FavoriteEntry: Identifiable, Equatable {
    public let key: String
    public let instance: Instance?
    public let note: String?
    public var id: String { key }
    public var name: String { instance?.name ?? key.split(separator: "/").last.map(String.init) ?? key }
    public var project: String { key.split(separator: "/").first.map(String.init) ?? "" }
}

/// Petición de usuario/contraseña RDP para una VM Windows.
public struct CredentialsRequest: Identifiable, Equatable {
    public let instance: Instance
    /// true: abrir la sesión al guardar (primera conexión); false: solo editar.
    public let connectAfter: Bool
    public var id: String { instance.key }
}

@MainActor
@Observable
public final class AppModel {
    public let config: Config
    public var gcloud: GcloudEnvironment?
    public var isLocatingGcloud = false
    /// Árbol de la barra lateral: los proyectos añadidos, por organización.
    public var groups: [ProjectGroup] = []
    /// Todo lo que ve la cuenta, por organización (para el explorador de «Añadir proyectos»).
    public var allGroups: [ProjectGroup] = []
    public var isLoadingTree = false
    public var treeError: String?
    /// `projects list` ha funcionado al menos una vez con la cuenta actual.
    public var treeLoaded = false
    /// VMs ya cargadas, por proyecto.
    public var projectStates: [String: ProjectState] = [:]
    /// Proyectos desplegados en la barra lateral (se guardan en la config).
    public var expandedProjects: Set<String>
    /// Claves «proyecto/zona/vm» de las VMs favoritas (formato Linux), en su orden.
    public var favorites: [String]
    /// Grupos plegados de la barra lateral (ids de `ProjectGroup` y «favorites»).
    public var collapsedGroups: Set<String>
    /// Aviso de sesión de gcloud caducada o sin cuenta activa.
    public var authProblem: String?
    /// Cuenta activa de gcloud y las demás disponibles.
    public var account: String?
    public var accounts: [String] = []
    public var sessions: [Session] = []
    public var selectedSessionID: UUID?
    public var searchText = ""
    public var pendingStart: Instance?
    public var pendingCredentials: CredentialsRequest? {
        didSet { if pendingCredentials == nil { presentNextCredentials() } }
    }
    /// Hoja abierta de las herramientas de una VM (túnel, archivos, opciones…).
    public var toolSheet: ToolSheet?
    /// Avisos breves sobre el contenido (transferencias, VM lista, sesión caída…).
    public var notices: [Notice] = []
    /// Grupos de VMs, en orden alfabético.
    public var vmGroups: [VMGroup] = []
    /// VMs con sesión abierta la última vez que se cerró la app.
    public private(set) var lastSessions: [Instance]
    public var alertMessage: String?
    public var busyInstances: Set<String> = []
    public var showAddProject = false
    /// Cambia para pedir a la barra lateral que enfoque la búsqueda (⌘F).
    public var searchFocusRequest = 0

    @ObservationIgnored public let keychain: Keychain
    @ObservationIgnored lazy var clipboard = PasswordClipboard()
    @ObservationIgnored lazy var rdpOpener: RdpOpener = WindowsAppOpener()
    @ObservationIgnored let runner: ProcessRunnerFunction
    @ObservationIgnored var sessionFactory: ((Instance, SessionKind) -> Session)?
    /// Crea la pestaña de inicio de sesión (se sustituye en los tests).
    @ObservationIgnored var loginFactory: ((String?) -> Session)?
    @ObservationIgnored var locator: @Sendable (String?) -> GcloudEnvironment? = {
        GcloudLocator.resolve(preferredPath: $0)
    }
    @ObservationIgnored var pollInterval: TimeInterval = 3
    @ObservationIgnored var pollTimeout: TimeInterval = 180
    @ObservationIgnored private var cloudProjects: [CloudProject] = []
    @ObservationIgnored private var organizations: [Organization] = []
    @ObservationIgnored private var folderOrganizations: [String: String] = [:]
    /// Cambia al cambiar de cuenta: las cargas en curso de la cuenta anterior se descartan.
    @ObservationIgnored private var cacheGeneration = 0
    @ObservationIgnored private var treeLoadID = 0
    @ObservationIgnored private var loginAccount: String?
    @ObservationIgnored var credentialsQueue: [CredentialsRequest] = []
    @ObservationIgnored var autoRefreshTask: Task<Void, Never>?
    @ObservationIgnored var autoRefreshUnit: TimeInterval = 60
    @ObservationIgnored var noticeDuration: TimeInterval = 6
    @ObservationIgnored private var didShutDown = false
    /// Falta restaurar las sesiones de la última vez (modo «Siempre»): hasta entonces no se pierden.
    @ObservationIgnored private var autoRestorePending: Bool
    @ObservationIgnored var terminateProcesses: () -> Void = { RunningProcesses.shared.terminateAll() }
    /// Notificación del sistema (título, texto y VM a la que ofrecer conectarse). La pone AppDelegate.
    @ObservationIgnored var systemNotifier: ((String, String, Instance?) -> Void)?
    @ObservationIgnored var isAppActive: () -> Bool = { true }

    public init(config: Config,
                gcloud: GcloudEnvironment?,
                keychain: Keychain = Keychain(),
                runner: @escaping ProcessRunnerFunction = {
                    // Una copia de archivos puede tardar lo que haga falta; el resto, no.
                    await runProcess($0, environment: $1, timeout: $0.contains("scp") ? nil : 180)
                },
                sessionFactory: ((Instance, SessionKind) -> Session)? = nil) {
        self.config = config
        self.gcloud = gcloud
        self.keychain = keychain
        self.runner = runner
        self.sessionFactory = sessionFactory
        self.expandedProjects = Set(config.expandedProjects)
        self.favorites = config.favorites
        self.collapsedGroups = Set(config.collapsedGroups)
        self.lastSessions = config.lastSessions
        self.autoRestorePending = config.restoreSessions == .always && !config.lastSessions.isEmpty
        rebuildGroups()
        syncVMGroups()
    }

    // MARK: gcloud

    /// Busca gcloud (puede tardar unos segundos: lanza un shell de login) y recarga todo.
    /// Si ya había uno y la nueva búsqueda falla, se sigue usando (las pestañas abiertas siguen a la vista).
    public func locateGcloud() async {
        isLocatingGcloud = true
        let preferred = config.gcloudPath
        let locator = self.locator
        let found = await Task.detached { locator(preferred) }.value
        isLocatingGcloud = false
        if let found {
            gcloud = found
            await reloadAll()
            if autoRestorePending {
                autoRestorePending = false
                await restoreSessions()
            }
        } else if let current = gcloud {
            let where_ = preferred.map { " en \($0)" } ?? ""
            alertMessage = "No se encontró gcloud\(where_). Se sigue usando \(current.gcloudPath)."
        }
    }

    // MARK: Árbol de proyectos

    private func rebuildGroups() {
        groups = buildSidebarGroups(projects: cloudProjects, organizations: organizations,
                                    folderOrganizations: folderOrganizations, added: config.projects)
        allGroups = buildProjectGroups(projects: cloudProjects, organizations: organizations,
                                       folderOrganizations: folderOrganizations, manual: [])
    }

    /// Pide a gcloud los proyectos y organizaciones de la cuenta y rehace el árbol.
    public func reloadTree() async {
        guard let gcloud else {
            treeError = "No se encontró gcloud."
            return
        }
        let generation = cacheGeneration
        treeLoadID += 1
        let loadID = treeLoadID
        isLoadingTree = true
        defer { if loadID == treeLoadID { isLoadingTree = false } }
        let runner = self.runner
        async let projectsResult = runner(gcloud.argv(Commands.listProjects()), gcloud.environment)
        async let orgsResult = runner(gcloud.argv(Commands.listOrganizations()), gcloud.environment)
        let (pr, or) = await (projectsResult, orgsResult)
        // Si entretanto cambió la cuenta, este resultado ya no vale.
        guard generation == cacheGeneration else { return }

        var cloud: [CloudProject] = []
        var parsed = false
        if pr.status == 0, let list = try? parseProjects(json: Data(pr.stdout.utf8)) {
            cloud = list
            parsed = true
        }
        // Sin permiso para listar organizaciones se agrupa igual, por su ID.
        let orgs = or.status == 0 ? ((try? parseOrganizations(json: Data(or.stdout.utf8))) ?? []) : []
        let folders = Set(cloud.compactMap { $0.parent?.kind == .folder ? $0.parent?.id : nil })
        let folderOrgs = await resolveFolderOrganizations(folders) { id in
            let r = await runner(gcloud.argv(Commands.describeFolder(id)), gcloud.environment)
            guard r.status == 0 else { return nil }
            return try? parseFolderParent(json: Data(r.stdout.utf8))
        }
        guard generation == cacheGeneration else { return }

        if parsed {
            treeError = nil
            treeLoaded = true
            authProblem = nil
        } else if pr.status == 0 {
            treeError = "gcloud devolvió una respuesta que no se entiende."
        } else {
            let message = report(pr)
            treeError = Self.isAuthError(pr) ? nil : message
        }
        cloudProjects = cloud
        organizations = orgs
        folderOrganizations = folderOrgs
        rebuildGroups()
    }

    /// Lista filtrada por el buscador.
    public var filteredGroups: [FilteredGroup] {
        let loaded = projectStates.compactMapValues { $0.loaded ? $0.instances : nil }
        return filterGroups(groups, instances: loaded, query: searchText)
    }

    /// Despliega o pliega un proyecto; al desplegarlo por primera vez carga sus VMs.
    public func setExpanded(_ project: String, _ expanded: Bool) async {
        markExpanded(project, expanded)
        if expanded { await loadIfNeeded(project) }
    }

    /// Solo cambia y guarda el estado desplegado (sin cargar nada).
    public func markExpanded(_ project: String, _ expanded: Bool) {
        guard expandedProjects.contains(project) != expanded else { return }
        if expanded { expandedProjects.insert(project) } else { expandedProjects.remove(project) }
        config.expandedProjects = expandedProjects.sorted()
        saveConfig()
    }

    /// Carga las VMs si nunca se cargaron bien (y no se están cargando ya).
    public func loadIfNeeded(_ project: String) async {
        let state = projectStates[project]
        if state == nil || !(state!.loaded || state!.isLoading) {
            await reload(project: project)
        }
    }

    public func reload(project: String) async {
        let generation = cacheGeneration
        // Solo proyectos de la barra lateral (uno quitado no debe volver a aparecer).
        guard isAdded(project) else { return }
        var state = projectStates[project] ?? ProjectState(id: project)
        // Ya hay una carga en curso de este proyecto: no se lanza otra.
        guard !state.isLoading else { return }
        guard let gcloud else {
            state.error = "No se encontró gcloud."
            projectStates[project] = state
            return
        }
        state.isLoading = true
        projectStates[project] = state
        let result = await runner(gcloud.argv(Commands.listInstances(project: project)), gcloud.environment)
        guard generation == cacheGeneration, isAdded(project) else { return }
        var s = projectStates[project] ?? ProjectState(id: project)
        s.isLoading = false
        if result.status == 0 {
            do {
                s.instances = try parseInstances(project: project, json: Data(result.stdout.utf8))
                s.error = nil
                s.loaded = true
            } catch {
                s.error = "gcloud devolvió una respuesta que no se entiende."
            }
        } else {
            s.error = report(result)
        }
        projectStates[project] = s
    }

    /// Recarga el árbol y los proyectos desplegados (⌘R).
    public func reloadAll() async {
        await refreshAccounts()
        await reloadTree()
        await refreshInstances()
    }

    /// Recarga las VMs que están a la vista: proyectos desplegados y los que tienen favoritos
    /// o VMs en algún grupo (aunque estén plegados).
    public func refreshInstances() async {
        let shortcuts = favorites + vmGroups.flatMap(\.keys)
        let wanted = expandedProjects.union(shortcuts.compactMap(Self.project(ofKey:)))
        await forEachProject(wanted.intersection(config.projects).sorted()) { await self.reload(project: $0) }
    }

    /// Como mucho 6 a la vez: cada una es un proceso de gcloud, que no es ligero.
    private func forEachProject(_ projects: [String], _ body: @escaping @MainActor (String) async -> Void) async {
        await withTaskGroup(of: Void.self) { group in
            for (index, project) in projects.enumerated() {
                if index >= 6 { await group.next() }
                group.addTask { await body(project) }
            }
        }
    }

    // MARK: Favoritos y grupos plegados

    public static let favoritesGroupID = "favorites"

    static func project(ofKey key: String) -> String? {
        key.split(separator: "/", omittingEmptySubsequences: false).first.map(String.init)
    }

    public func isFavorite(_ key: String) -> Bool { favorites.contains(key) }

    public func setFavorite(_ instances: [Instance], _ favorite: Bool) {
        for inst in instances { config.setFavorite(inst.key, favorite) }
        favorites = config.favorites
        saveConfig()
    }

    /// Favoritas cuyas VMs ya están cargadas, en el orden en que se añadieron.
    public var favoriteInstances: [Instance] {
        favorites.compactMap(instance(forKey:))
    }

    /// Todas las favoritas, con el motivo de las que no se pueden mostrar.
    public var favoriteEntries: [FavoriteEntry] { entries(forKeys: favorites) }

    /// Las VMs de `keys` (favoritas o de un grupo), con el motivo de las que no se pueden mostrar.
    func entries(forKeys keys: [String]) -> [FavoriteEntry] {
        keys.map { key in
            if let inst = instance(forKey: key) { return FavoriteEntry(key: key, instance: inst, note: nil) }
            let project = Self.project(ofKey: key) ?? ""
            let note: String
            if !isAdded(project) {
                note = "Proyecto no añadido"
            } else if let error = projectStates[project]?.error {
                note = error
            } else if projectStates[project]?.loaded == true {
                note = "Ya no existe"
            } else {
                note = "Cargando…"
            }
            return FavoriteEntry(key: key, instance: nil, note: note)
        }
    }

    public var filteredFavorites: [FavoriteEntry] { filtered(favoriteEntries) }

    func filtered(_ entries: [FavoriteEntry]) -> [FavoriteEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return entries }
        return entries.filter { entry in
            if let inst = entry.instance { return !filterInstances([inst], query: q).isEmpty }
            return entry.key.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    /// Quita favoritas por su clave (para las que no tienen fila de VM).
    public func removeFavorites(keys: [String]) {
        for key in keys { config.setFavorite(key, false) }
        favorites = config.favorites
        saveConfig()
    }

    public func isGroupCollapsed(_ id: String) -> Bool { collapsedGroups.contains(id) }

    public func setGroupCollapsed(_ id: String, _ collapsed: Bool) {
        guard collapsedGroups.contains(id) != collapsed else { return }
        if collapsed { collapsedGroups.insert(id) } else { collapsedGroups.remove(id) }
        saveCollapsedGroups()
    }

    /// Pliega o despliega todas las organizaciones (y demás grupos de proyectos), no los favoritos.
    public func setAllGroupsCollapsed(_ collapsed: Bool) {
        let ids = Set(groups.map(\.id))
        if collapsed { collapsedGroups.formUnion(ids) } else { collapsedGroups.subtract(ids) }
        saveCollapsedGroups()
    }

    func saveCollapsedGroups() {
        config.collapsedGroups = collapsedGroups.sorted()
        saveConfig()
    }

    /// Añade un proyecto a la barra lateral (del explorador o escrito a mano).
    public func addProject(_ id: String) async {
        await addProjects([id])
    }

    /// Añade varios proyectos a la barra lateral y carga sus VMs.
    public func addProjects(_ ids: [String]) async {
        let existing = Set(config.projects)
        let new = ids.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !existing.contains($0) }
        guard !new.isEmpty else { return }
        new.forEach(config.addProject)
        new.forEach { markExpanded($0, true) }
        saveConfig()
        rebuildGroups()
        await forEachProject(new) { await self.loadIfNeeded($0) }
    }

    public func isAdded(_ project: String) -> Bool { config.projects.contains(project) }

    public func removeProject(_ id: String) {
        config.removeProject(id)
        expandedProjects.remove(id)
        config.expandedProjects = expandedProjects.sorted()
        saveConfig()
        projectStates[id] = nil
        rebuildGroups()
    }

    public func instance(forKey key: String) -> Instance? {
        for p in projectStates.values {
            if let i = p.instances.first(where: { $0.key == key }) { return i }
        }
        return nil
    }

    // MARK: Cuentas de gcloud

    static let noAccountMessage = "No hay ninguna cuenta activa en gcloud."

    public func refreshAccounts() async {
        guard let gcloud else { return }
        let r = await runner(gcloud.argv(Commands.listAccounts()), gcloud.environment)
        guard r.status == 0, let parsed = try? parseAccounts(json: Data(r.stdout.utf8)) else { return }
        accounts = parsed.accounts
        account = parsed.active
        if parsed.active == nil {
            authProblem = Self.noAccountMessage
        } else if authProblem == Self.noAccountMessage {
            authProblem = nil
        }
    }

    /// Cambia la cuenta activa de gcloud y recarga todo con ella.
    public func switchAccount(_ newAccount: String) async {
        guard let gcloud, newAccount != account else { return }
        let r = await runner(gcloud.argv(Commands.setAccount(newAccount)), gcloud.environment)
        guard r.status == 0 else {
            alertMessage = "No se pudo cambiar a la cuenta \(newAccount): \(Self.readableError(r))"
            return
        }
        invalidateCache()
        authProblem = nil
        await reloadAll()
    }

    /// Olvida lo cargado con la cuenta anterior; las cargas en curso se descartan.
    func invalidateCache() {
        cacheGeneration += 1
        projectStates = [:]
        treeLoaded = false
    }

    /// Abre (o selecciona) la pestaña con `gcloud auth login [cuenta]`.
    public func openLogin(account: String?) {
        if let existing = sessions.first(where: { $0.kind == .login }) {
            if loginAccount == account, existing.ssh?.ended != true {
                selectedSessionID = existing.id
                return
            }
            // Otra cuenta, o el intento anterior ya terminó: pestaña nueva.
            closeSession(existing.id)
        }
        loginAccount = account
        let session = (loginFactory ?? makeLoginSession)(account)
        sessions.append(session)
        selectedSessionID = session.id
    }

    func makeLoginSession(_ account: String?) -> Session {
        let session = Session(instance: nil, kind: .login, title: "Inicio de sesión")
        guard let gcloud else { return session }
        let terminal = SshSession(command: gcloud.argv(Commands.login(account: account)), gcloud: gcloud,
                                  fontSize: config.terminalFontSize)
        let id = session.id
        terminal.onExit = { [weak self] code in
            Task { await self?.loginEnded(id, code: code) }
        }
        session.ssh = terminal
        terminal.start()
        return session
    }

    /// Fin de `gcloud auth login`: si fue bien, cierra la pestaña y recarga con la sesión nueva.
    public func loginEnded(_ id: UUID, code: Int32?) async {
        guard code == 0, sessions.contains(where: { $0.id == id }) else { return }
        closeSession(id)
        // `gcloud auth login` deja activa la cuenta con la que se entró, que puede ser otra.
        invalidateCache()
        authProblem = nil
        await reloadAll()
    }

    // MARK: Encender / apagar / reiniciar

    /// Lanza la acción, sondea el estado hasta el esperado (o 3 min) y recarga el proyecto.
    /// Con `announce`, avisa cuando una VM que se encendió ya está lista.
    @discardableResult
    public func powerAction(_ action: InstanceAction, on inst: Instance, announce: Bool = true) async -> Bool {
        guard let gcloud else { return false }
        busyInstances.insert(inst.key)
        defer { busyInstances.remove(inst.key) }
        let result = await runner(gcloud.argv(Commands.instanceAction(inst, action)), gcloud.environment)
        guard result.status == 0 else {
            alertMessage = "No se pudo \(Self.verb(action)) \(inst.name): \(report(result))"
            return false
        }
        setStatus(of: inst, to: action == .stop ? "STOPPING" : (action == .start ? "STAGING" : inst.status))
        let target = action == .stop ? "TERMINATED" : "RUNNING"
        var reached = false
        let deadline = Date().addingTimeInterval(pollTimeout)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: UInt64(pollInterval * 1_000_000_000))
            let d = await runner(gcloud.argv(Commands.describeStatus(inst)), gcloud.environment)
            if d.status == 0, d.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == target {
                reached = true
                break
            }
        }
        // Si ya se estaba recargando, `reload` no hace nada y quedaría el estado intermedio.
        if reached { setStatus(of: inst, to: target) }
        await reload(project: inst.project)
        if action == .start, reached, announce {
            let ready = instance(forKey: inst.key) ?? inst.withStatus("RUNNING")
            notify("VM lista", "\(inst.name) ya está en ejecución.", connectTo: ready)
        }
        return true
    }

    private func setStatus(of inst: Instance, to status: String) {
        guard let i = projectStates[inst.project]?.instances.firstIndex(where: { $0.key == inst.key }),
              let old = projectStates[inst.project]?.instances[i] else { return }
        projectStates[inst.project]?.instances[i] = old.withStatus(status)
    }

    private static func verb(_ action: InstanceAction) -> String {
        switch action {
        case .start: return "encender"
        case .stop: return "apagar"
        case .reset: return "reiniciar"
        }
    }

    // MARK: Sesiones

    public func connect(_ inst: Instance) async {
        guard inst.isRunning else {
            pendingStart = inst
            return
        }
        if inst.isWindows {
            if let existing = sessions.first(where: { $0.kind == .rdp && $0.instance?.key == inst.key }) {
                selectedSessionID = existing.id
                return
            }
            if !config.hasRdpUser(inst.key) {
                requestCredentials(CredentialsRequest(instance: inst, connectAfter: true))
                return
            }
        }
        openSession(inst, kind: inst.isWindows ? .rdp : .ssh)
    }

    public func startAndConnect(_ inst: Instance) async {
        pendingStart = nil
        guard await powerAction(.start, on: inst, announce: false) else { return }
        let updated = instance(forKey: inst.key) ?? inst
        if updated.isRunning {
            await connect(updated)
        } else {
            alertMessage = "\(inst.name) no terminó de encenderse. Inténtalo de nuevo en un momento."
        }
    }

    private func openSession(_ inst: Instance, kind: SessionKind) {
        show((sessionFactory ?? makeLiveSession)(inst, kind))
    }

    func show(_ session: Session) {
        didShutDown = false // la ventana se volvió a abrir después de cerrarla
        sessions.append(session)
        selectedSessionID = session.id
    }

    /// Sesión real (se sustituye en los tests).
    func makeLiveSession(_ inst: Instance, _ kind: SessionKind) -> Session {
        let session = Session(instance: inst, kind: kind)
        guard let gcloud else { return session }
        switch kind {
        case .ssh:
            let ssh = SshSession(instance: inst, gcloud: gcloud, fontSize: config.terminalFontSize,
                                 settings: config.sshSettings(inst.key))
            ssh.onExit = { [weak self, id = session.id] _ in self?.sessionDropped(id) }
            session.ssh = ssh
            ssh.start()
        case .rdp:
            let rdp = RdpSession(
                instance: inst, config: config, environment: gcloud.environment,
                tunnelCommand: { gcloud.argv(Commands.tunnel(inst, remotePort: 3389, localPort: $0)) },
                keychain: keychain, clipboard: clipboard, opener: rdpOpener,
                rdpDirectory: RdpSession.defaultDirectory())
            rdp.onDropped = { [weak self, id = session.id] in self?.sessionDropped(id) }
            session.rdp = rdp
            Task { await rdp.connect() }
        case .login, .tunnel, .serial, .mosaic:
            break // tienen su propia forma de crearse
        }
        return session
    }

    public var selectedSession: Session? {
        sessions.first { $0.id == selectedSessionID }
    }

    public func closeSession(_ id: UUID) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[i].close()
        sessions.remove(at: i)
        if selectedSessionID == id {
            selectedSessionID = sessions.isEmpty ? nil : sessions[min(i, sessions.count - 1)].id
        }
    }

    public func closeAll() {
        sessions.forEach { $0.close() }
        sessions.removeAll()
        selectedSessionID = nil
    }

    /// Transferencias y demás operaciones en curso que se cortarían al salir.
    public var runningOperations: Int { notices.filter { $0.kind == .progress }.count }

    /// Al salir: recuerda las sesiones SSH y RDP abiertas y cierra todo. Se puede llamar varias
    /// veces: las siguientes no borran lo que se guardó en la primera.
    public func shutdown() {
        autoRefreshTask?.cancel()
        if !didShutDown {
            didShutDown = true
            let open = sessions.compactMap { $0.kind == .ssh || $0.kind == .rdp ? $0.instance : nil }
            config.setLastSessions((autoRestorePending ? lastSessions : []) + open)
            try? config.save()
        }
        closeAll()
        terminateProcesses()
    }

    public func selectNextSession() { moveSelection(by: 1) }
    public func selectPreviousSession() { moveSelection(by: -1) }

    private func moveSelection(by delta: Int) {
        guard !sessions.isEmpty else { return }
        let current = sessions.firstIndex { $0.id == selectedSessionID } ?? 0
        let next = ((current + delta) % sessions.count + sessions.count) % sessions.count
        selectedSessionID = sessions[next].id
    }

    // MARK: Credenciales RDP

    public func hasStoredPassword(_ inst: Instance) -> Bool {
        keychain.lookup(key: inst.key) != nil
    }

    /// Guarda usuario/dominio en la config y la contraseña en el Llavero.
    /// `password` vacío con `savePassword` conserva la que hubiera; `savePassword == false` la olvida.
    public func saveCredentials(for request: CredentialsRequest, user: Config.RdpUser,
                                password: String, savePassword: Bool) {
        config.setRdpUser(request.instance.key, user)
        saveConfig()
        do {
            if !savePassword {
                try keychain.delete(key: request.instance.key)
            } else if !password.isEmpty {
                try keychain.store(key: request.instance.key, password: password)
            }
        } catch {
            alertMessage = "No se pudo guardar la contraseña en el Llavero: \(error.localizedDescription)"
        }
        pendingCredentials = nil
        if request.connectAfter {
            openSession(request.instance, kind: .rdp)
        }
    }

    public func forgetPassword(for inst: Instance) {
        do { try keychain.delete(key: inst.key) } catch {
            alertMessage = "No se pudo borrar la contraseña del Llavero: \(error.localizedDescription)"
        }
    }

    // MARK: Preferencias

    public func setGcloudPath(_ path: String) async {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        config.gcloudPath = trimmed.isEmpty ? nil : trimmed
        saveConfig()
        await locateGcloud()
    }

    public func setTerminalFontSize(_ size: Int) {
        config.terminalFontSize = size
        saveConfig()
        applyFontSize()
    }

    func applyFontSize() {
        for session in sessions {
            session.terminals.forEach { $0.setFontSize(config.terminalFontSize) }
        }
    }

    func saveConfig() {
        do { try config.save() } catch {
            alertMessage = "No se pudo guardar la configuración: \(error.localizedDescription)"
        }
    }

    // MARK: Errores

    static func isAuthError(_ result: ProcessResult) -> Bool {
        GcloudErrors.isAuthError(GcloudErrors.message(fromStderr: result.stderr))
            || GcloudErrors.isAuthError(result.stderr)
    }

    /// Mensaje legible; si el error es de sesión, muestra además el aviso con «Iniciar sesión».
    func report(_ result: ProcessResult) -> String {
        if Self.isAuthError(result), authProblem != Self.noAccountMessage {
            authProblem = "La sesión de gcloud\(account.map { " de \($0)" } ?? "") ha caducado."
        }
        return Self.readableError(result)
    }

    static func readableError(_ result: ProcessResult) -> String {
        let message = GcloudErrors.message(fromStderr: result.stderr)
        if isAuthError(result) {
            return "La sesión de gcloud ha caducado o no hay cuenta activa. Pulsa «Iniciar sesión»."
        }
        return message.isEmpty ? "gcloud terminó con código \(result.status)." : message
    }
}
