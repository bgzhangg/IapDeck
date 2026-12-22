import AppKit
import IAPDeckCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let notifications = SystemNotifications()
    let model = AppModel(config: Config.load(from: AppDelegate.configURL()), gcloud: nil)

    /// `IAPDECK_CONFIG` permite usar otra configuración (desarrollo y pruebas).
    static func configURL() -> URL {
        if let path = ProcessInfo.processInfo.environment["IAPDECK_CONFIG"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return Config.defaultURL()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.isAppActive = { NSApp.isActive }
        model.systemNotifier = { [notifications] in notifications.send(title: $0, body: $1, connectTo: $2) }
        notifications.onConnect = { [model] inst in
            NSApp.activate()
            Task { await model.connect(model.instance(forKey: inst.key) ?? inst) }
        }
        Task {
            await model.locateGcloud()
            model.scheduleAutoRefresh()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard confirmClosingSessions() else { return .terminateCancel }
        model.shutdown()
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
        model.clipboard.clearNow()
    }

    /// Cerrar la ventana equivale a salir: pide confirmación si hay sesiones.
    func confirmCloseWindow() -> Bool {
        guard confirmClosingSessions() else { return false }
        model.shutdown()
        // Con los Ajustes abiertos, la app no se cerraría sola al cerrar esta ventana.
        DispatchQueue.main.async { NSApp.terminate(nil) }
        return true
    }

    private func confirmClosingSessions() -> Bool {
        guard let warning = QuitWarning(sessions: model.sessions.count, operations: model.runningOperations) else { return true }
        let alert = NSAlert()
        alert.messageText = warning.title
        alert.informativeText = warning.detail
        alert.addButton(withTitle: "Salir")
        alert.addButton(withTitle: "Cancelar")
        return alert.runModal() == .alertFirstButtonReturn
    }
}

/// Texto de la confirmación al salir; nil si no hay nada que se vaya a cortar.
struct QuitWarning: Equatable {
    let title: String
    let detail: String

    init?(sessions: Int, operations: Int) {
        guard sessions + operations > 0 else { return nil }
        var parts: [String] = []
        if sessions > 0 { parts.append(sessions == 1 ? "1 sesión abierta" : "\(sessions) sesiones abiertas") }
        if operations > 0 { parts.append(operations == 1 ? "1 operación en curso" : "\(operations) operaciones en curso") }
        title = "Hay " + parts.joined(separator: " y ")
        var lines: [String] = []
        if sessions > 0 { lines.append("Al salir se cerrarán sus túneles y conexiones.") }
        if operations > 0 { lines.append("Las transferencias y demás operaciones en curso se cortarán a medias.") }
        detail = lines.joined(separator: " ")
    }
}
