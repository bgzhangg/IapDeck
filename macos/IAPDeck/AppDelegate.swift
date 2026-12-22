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
            if model.config.restoreSessions == .always { await model.restoreSessions() }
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
        return true
    }

    private func confirmClosingSessions() -> Bool {
        let count = model.sessions.count
        guard count > 0 else { return true }
        let alert = NSAlert()
        alert.messageText = count == 1 ? "Hay 1 sesión abierta" : "Hay \(count) sesiones abiertas"
        alert.informativeText = "Al salir se cerrarán sus túneles y conexiones."
        alert.addButton(withTitle: "Salir")
        alert.addButton(withTitle: "Cancelar")
        return alert.runModal() == .alertFirstButtonReturn
    }
}
