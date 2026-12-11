import Foundation
import IAPDeckCore
import Observation

public enum SessionKind: Sendable {
    case ssh, rdp, login
}

/// Una pestaña: SSH (terminal integrada), RDP (túnel + Windows App) o inicio de sesión de gcloud.
@MainActor
@Observable
public final class Session: Identifiable {
    public let id = UUID()
    /// VM de la sesión (nil en la pestaña de inicio de sesión).
    public let instance: Instance?
    public let kind: SessionKind
    public let title: String
    public var ssh: SshSession?
    public var rdp: RdpSession?

    public init(instance: Instance?, kind: SessionKind, title: String? = nil) {
        self.instance = instance
        self.kind = kind
        self.title = title ?? instance?.name ?? ""
    }

    /// Cierra el proceso o túnel de la sesión.
    public func close() {
        ssh?.close()
        rdp?.close()
    }
}
