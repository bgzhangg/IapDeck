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

    public init(id: String) { self.id = id }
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
    public var projects: [ProjectState] = []
    public var sessions: [Session] = []
    public var selectedSessionID: UUID?
    public var searchText = ""
    public var pendingStart: Instance?
    public var pendingCredentials: CredentialsRequest?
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
    @ObservationIgnored var locator: @Sendable (String?) -> GcloudEnvironment? = {
        GcloudLocator.resolve(preferredPath: $0)
    }
    @ObservationIgnored var pollInterval: TimeInterval = 3
    @ObservationIgnored var pollTimeout: TimeInterval = 180

    public init(config: Config,
                gcloud: GcloudEnvironment?,
                keychain: Keychain = Keychain(),
                runner: @escaping ProcessRunnerFunction = { await runProcess($0, environment: $1) },
                sessionFactory: ((Instance, SessionKind) -> Session)? = nil) {
        self.config = config
        self.gcloud = gcloud
        self.keychain = keychain
        self.runner = runner
        self.sessionFactory = sessionFactory
        self.projects = config.projects.map(ProjectState.init(id:))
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
        } else if let current = gcloud {
            let where_ = preferred.map { " en \($0)" } ?? ""
            alertMessage = "No se encontró gcloud\(where_). Se sigue usando \(current.gcloudPath)."
        }
    }

    // MARK: Proyectos

    private func index(of project: String) -> Int? {
        projects.firstIndex { $0.id == project }
    }

    public func reload(project: String) async {
        guard let i = index(of: project) else { return }
        guard let gcloud else {
            projects[i].error = "No se encontró gcloud."
            return
        }
        projects[i].isLoading = true
        let result = await runner(gcloud.argv(Commands.listInstances(project: project)), gcloud.environment)
        guard let j = index(of: project) else { return }
        projects[j].isLoading = false
        if result.status == 0 {
            do {
                projects[j].instances = try parseInstances(project: project, json: Data(result.stdout.utf8))
                projects[j].error = nil
            } catch {
                projects[j].error = "gcloud devolvió una respuesta que no se entiende."
            }
        } else {
            projects[j].error = Self.readableError(result)
        }
    }

    public func reloadAll() async {
        await withTaskGroup(of: Void.self) { group in
            for p in projects.map(\.id) {
                group.addTask { await self.reload(project: p) }
            }
        }
    }

    public func addProject(_ id: String) async {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        config.addProject(trimmed)
        saveConfig()
        if index(of: trimmed) == nil {
            projects.append(ProjectState(id: trimmed))
        }
        await reload(project: trimmed)
    }

    public func removeProject(_ id: String) {
        config.removeProject(id)
        saveConfig()
        projects.removeAll { $0.id == id }
    }

    public func filtered(_ project: ProjectState) -> [Instance] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return project.instances }
        return project.instances.filter {
            $0.name.lowercased().contains(q)
                || ($0.internalIP ?? "").lowercased().contains(q)
                || $0.zone.lowercased().contains(q)
        }
    }

    public func instance(forKey key: String) -> Instance? {
        for p in projects {
            if let i = p.instances.first(where: { $0.key == key }) { return i }
        }
        return nil
    }

    // MARK: Encender / apagar / reiniciar

    /// Lanza la acción, sondea el estado hasta el esperado (o 3 min) y recarga el proyecto.
    @discardableResult
    public func powerAction(_ action: InstanceAction, on inst: Instance) async -> Bool {
        guard let gcloud else { return false }
        busyInstances.insert(inst.key)
        defer { busyInstances.remove(inst.key) }
        let result = await runner(gcloud.argv(Commands.instanceAction(inst, action)), gcloud.environment)
        guard result.status == 0 else {
            alertMessage = "No se pudo \(Self.verb(action)) \(inst.name): \(Self.readableError(result))"
            return false
        }
        setStatus(of: inst, to: action == .stop ? "STOPPING" : (action == .start ? "STAGING" : inst.status))
        let target = action == .stop ? "TERMINATED" : "RUNNING"
        let deadline = Date().addingTimeInterval(pollTimeout)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: UInt64(pollInterval * 1_000_000_000))
            let d = await runner(gcloud.argv(Commands.describeStatus(inst)), gcloud.environment)
            if d.status == 0, d.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == target { break }
        }
        await reload(project: inst.project)
        return true
    }

    private func setStatus(of inst: Instance, to status: String) {
        guard let p = index(of: inst.project),
              let i = projects[p].instances.firstIndex(where: { $0.key == inst.key }) else { return }
        let old = projects[p].instances[i]
        projects[p].instances[i] = Instance(project: old.project, zone: old.zone, name: old.name,
                                            status: status, os: old.os, internalIP: old.internalIP)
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
            if let existing = sessions.first(where: { $0.kind == .rdp && $0.instance.key == inst.key }) {
                selectedSessionID = existing.id
                return
            }
            if !config.hasRdpUser(inst.key) {
                pendingCredentials = CredentialsRequest(instance: inst, connectAfter: true)
                return
            }
        }
        openSession(inst, kind: inst.isWindows ? .rdp : .ssh)
    }

    public func startAndConnect(_ inst: Instance) async {
        pendingStart = nil
        guard await powerAction(.start, on: inst) else { return }
        let updated = instance(forKey: inst.key) ?? inst
        if updated.isRunning {
            await connect(updated)
        } else {
            alertMessage = "\(inst.name) no terminó de encenderse. Inténtalo de nuevo en un momento."
        }
    }

    private func openSession(_ inst: Instance, kind: SessionKind) {
        let session = (sessionFactory ?? makeLiveSession)(inst, kind)
        sessions.append(session)
        selectedSessionID = session.id
    }

    /// Sesión real (se sustituye en los tests).
    func makeLiveSession(_ inst: Instance, _ kind: SessionKind) -> Session {
        let session = Session(instance: inst, kind: kind)
        guard let gcloud else { return session }
        switch kind {
        case .ssh:
            let ssh = SshSession(instance: inst, gcloud: gcloud, fontSize: config.terminalFontSize)
            session.ssh = ssh
            ssh.start()
        case .rdp:
            let rdp = RdpSession(
                instance: inst, config: config, environment: gcloud.environment,
                tunnelCommand: { gcloud.argv(Commands.tunnel(inst, remotePort: 3389, localPort: $0)) },
                keychain: keychain, clipboard: clipboard, opener: rdpOpener,
                rdpDirectory: RdpSession.defaultDirectory())
            session.rdp = rdp
            Task { await rdp.connect() }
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
            session.ssh?.setFontSize(config.terminalFontSize)
        }
    }

    func saveConfig() {
        do { try config.save() } catch {
            alertMessage = "No se pudo guardar la configuración: \(error.localizedDescription)"
        }
    }

    // MARK: Errores

    static func readableError(_ result: ProcessResult) -> String {
        let message = GcloudErrors.message(fromStderr: result.stderr)
        if GcloudErrors.isAuthError(message) || GcloudErrors.isAuthError(result.stderr) {
            return "La sesión de gcloud ha caducado o no hay cuenta activa. Ejecuta «gcloud auth login» en la Terminal y actualiza (⌘R)."
        }
        return message.isEmpty ? "gcloud terminó con código \(result.status)." : message
    }
}
