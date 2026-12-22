import Foundation
import IAPDeckCore
import UserNotifications

/// Notificaciones del sistema. El permiso se pide la primera vez que hay algo que avisar.
@MainActor
final class SystemNotifications: NSObject, UNUserNotificationCenterDelegate {
    private nonisolated static let connectCategory = "vm-lista"
    private nonisolated static let connectAction = "conectar"

    var onConnect: ((Instance) -> Void)?
    private var pending: [String: Instance] = [:]
    private var configured = false

    func send(title: String, body: String, connectTo inst: Instance?) {
        // Sin paquete .app (p. ej. al ejecutar el binario suelto) este servicio no existe.
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        if !configured {
            configured = true
            center.delegate = self
            let connect = UNNotificationAction(identifier: Self.connectAction, title: "Conectar", options: .foreground)
            center.setNotificationCategories([
                UNNotificationCategory(identifier: Self.connectCategory, actions: [connect], intentIdentifiers: []),
            ])
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let id = UUID().uuidString
        if let inst {
            content.categoryIdentifier = Self.connectCategory
            pending[id] = inst
        }
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            try? await center.add(request)
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        guard response.actionIdentifier == Self.connectAction else { return }
        await connect(id)
    }

    private func connect(_ id: String) {
        guard let inst = pending.removeValue(forKey: id) else { return }
        onConnect?(inst)
    }
}
