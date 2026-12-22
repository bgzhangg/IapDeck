import Foundation
import IAPDeckCore

/// Hojas de las herramientas de una VM.
public enum ToolSheet: Identifiable, Equatable {
    case tunnel(Instance)
    case rdpOptions(Instance)
    case sshOptions(Instance)
    case resetPassword(Instance)
    case newPassword(Instance, username: String, password: String, saved: Bool)
    case upload(Instance, [URL])
    case download(Instance)
    case newGroup([Instance])

    public var id: String {
        switch self {
        case .tunnel(let i): return "tunnel " + i.key
        case .rdpOptions(let i): return "rdp " + i.key
        case .sshOptions(let i): return "ssh " + i.key
        case .resetPassword(let i): return "reset " + i.key
        case .newPassword(let i, _, _, _): return "password " + i.key
        case .upload(let i, _): return "upload " + i.key
        case .download(let i): return "download " + i.key
        case .newGroup(let list): return "group " + list.map(\.key).joined(separator: " ")
        }
    }
}

/// Aviso breve sobre el contenido de la ventana.
public struct Notice: Identifiable, Equatable {
    public enum Kind: Sendable { case info, progress, error }
    public enum Action: Equatable {
        case connect(Instance)
        case reveal(URL)
        case show(ToolSheet)
    }

    public let id = UUID()
    public let text: String
    public let kind: Kind
    public let action: Action?
}

extension AppModel {
    // MARK: Avisos

    /// Los informativos se quitan solos; los de progreso y error, no.
    @discardableResult
    public func addNotice(_ text: String, kind: Notice.Kind = .info, action: Notice.Action? = nil) -> UUID {
        let notice = Notice(text: text, kind: kind, action: action)
        notices.append(notice)
        // Los que llevan algo que solo se puede ver ahí no caducan.
        if case .show? = action { return notice.id }
        if kind == .info {
            // Con un botón que pulsar se deja más tiempo.
            let seconds = action == nil ? noticeDuration : noticeDuration * 3
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                self?.dismissNotice(notice.id)
            }
        }
        return notice.id
    }

    public func dismissNotice(_ id: UUID) {
        notices.removeAll { $0.id == id }
    }

    /// Aviso en la ventana y, si la app está en segundo plano, también notificación del sistema.
    func notify(_ title: String, _ body: String, connectTo inst: Instance? = nil) {
        addNotice(body, action: inst.map(Notice.Action.connect))
        if !isAppActive() { systemNotifier?(title, body, inst) }
    }

    /// Una sesión terminó por sí sola: se avisa si el usuario no la está viendo.
    func sessionDropped(_ id: UUID) {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        guard selectedSessionID != id || !isAppActive() else { return }
        notify("Sesión terminada", "Se cerró la sesión con \(session.title).")
    }

    // MARK: Credenciales en cola

    /// Pide credenciales; si ya hay una hoja abierta (al conectar a un grupo), espera su turno.
    func requestCredentials(_ request: CredentialsRequest) {
        if pendingCredentials == nil {
            pendingCredentials = request
        } else if pendingCredentials != request, !credentialsQueue.contains(request) {
            credentialsQueue.append(request)
        }
    }

    func presentNextCredentials() {
        guard !credentialsQueue.isEmpty else { return }
        Task { [weak self] in
            // SwiftUI necesita cerrar la hoja anterior antes de abrir la siguiente.
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self, self.pendingCredentials == nil, !self.credentialsQueue.isEmpty else { return }
            self.pendingCredentials = self.credentialsQueue.removeFirst()
        }
    }

    // MARK: Túnel a cualquier puerto

    public func openTunnel(_ inst: Instance, remotePort: Int, localPort: Int?) {
        guard let gcloud else { return }
        let tunnel = TunnelSession(instance: inst, remotePort: remotePort, localPort: localPort,
                                   environment: gcloud.environment) {
            gcloud.argv(Commands.tunnel(inst, remotePort: remotePort, localPort: $0))
        }
        let session = Session(instance: inst, kind: .tunnel, title: "\(inst.name):\(remotePort)")
        tunnel.onDropped = { [weak self, id = session.id] in self?.sessionDropped(id) }
        session.tunnel = tunnel
        show(session)
        Task { await tunnel.start() }
    }

    // MARK: Puerto serie

    public func openSerial(_ inst: Instance) {
        if let existing = sessions.first(where: { $0.kind == .serial && $0.instance?.key == inst.key }) {
            selectedSessionID = existing.id
            return
        }
        guard let gcloud else { return }
        let runner = self.runner
        let serial = SerialSession(instance: inst,
                                   describeError: { [weak self] in self?.report($0) ?? $0.stderr },
                                   read: { await runner(gcloud.argv(Commands.serialOutput(inst, start: $0)), gcloud.environment) })
        let session = Session(instance: inst, kind: .serial, title: "\(inst.name) (serie)")
        session.serial = serial
        show(session)
        serial.start()
    }

    // MARK: Archivos (VMs Linux)

    public func upload(_ urls: [URL], to inst: Instance, remoteDir: String) async {
        let what = urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) elementos"
        await transfer(Commands.scpUpload(inst, localPaths: urls.map(\.path), remoteDir: remoteDir,
                                          config.sshSettings(inst.key)),
                       progress: "Subiendo \(what) a \(inst.name)…",
                       done: "Subida completada: \(what) está en \(inst.name):\(remoteDir)",
                       failure: "No se pudo subir \(what) a \(inst.name)", action: nil)
    }

    public func download(_ remotePath: String, from inst: Instance, to folder: URL) async {
        await transfer(Commands.scpDownload(inst, remotePath: remotePath, localDir: folder.path,
                                            config.sshSettings(inst.key)),
                       progress: "Descargando \(remotePath) de \(inst.name)…",
                       done: "Descargado en \(folder.lastPathComponent)",
                       failure: "No se pudo descargar \(remotePath) de \(inst.name)", action: .reveal(folder))
    }

    private func transfer(_ command: [String], progress: String, done: String, failure: String,
                          action: Notice.Action?) async {
        guard let gcloud else { return }
        let id = addNotice(progress, kind: .progress)
        let result = await runner(gcloud.argv(command), gcloud.environment)
        dismissNotice(id)
        if result.status == 0 {
            addNotice(done, action: action)
        } else {
            addNotice("\(failure): \(report(result))", kind: .error)
        }
    }

    // MARK: Contraseña de Windows

    /// Crea o restablece el usuario en la VM, guarda las credenciales y las muestra.
    public func resetWindowsPassword(_ inst: Instance, username: String) async {
        guard let gcloud else { return }
        let id = addNotice("Restableciendo la contraseña de \(username) en \(inst.name)…", kind: .progress)
        let result = await runner(gcloud.argv(Commands.resetWindowsPassword(inst, username: username)), gcloud.environment)
        dismissNotice(id)
        guard result.status == 0 else {
            addNotice("No se pudo restablecer la contraseña en \(inst.name): \(report(result))", kind: .error)
            return
        }
        guard let new = try? parseResetWindowsPassword(json: Data(result.stdout.utf8)) else {
            addNotice("gcloud devolvió una respuesta que no se entiende.", kind: .error)
            return
        }
        config.setRdpUser(inst.key, .init(username: new.username, domain: ""))
        saveConfig()
        let saved = (try? keychain.store(key: inst.key, password: new.password)) != nil
        let sheet = ToolSheet.newPassword(inst, username: new.username, password: new.password, saved: saved)
        if toolSheet == nil, pendingCredentials == nil, !showAddProject {
            toolSheet = sheet
        } else {
            // No quitar la hoja en la que el usuario está escribiendo.
            addNotice("La contraseña nueva de \(inst.name) está lista.", action: .show(sheet))
        }
    }

    // MARK: Opciones por VM

    public func saveRdpOptions(_ inst: Instance, _ settings: RdpSettings, shareFolder: Bool) {
        config.setRdpSettings(inst.key, settings)
        config.setSharesFolder(inst.key, shareFolder)
        saveConfig()
    }

    public func saveSshOptions(_ inst: Instance, _ settings: SshSettings) {
        config.setSshSettings(inst.key, settings)
        saveConfig()
    }

    // MARK: Actualización automática

    public func setAutoRefresh(minutes: Int) {
        config.autoRefreshMinutes = minutes
        saveConfig()
        scheduleAutoRefresh()
    }

    public func setRestoreSessions(_ mode: RestoreMode) {
        config.restoreSessions = mode
        saveConfig()
    }

    /// Recarga las VMs a la vista cada `autoRefreshMinutes` (0 = nunca).
    public func scheduleAutoRefresh() {
        autoRefreshTask?.cancel()
        autoRefreshTask = nil
        let minutes = config.autoRefreshMinutes
        guard minutes > 0 else { return }
        let seconds = Double(minutes) * autoRefreshUnit
        autoRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                guard !Task.isCancelled, let self else { return }
                await self.refreshInstances()
            }
        }
    }
}
