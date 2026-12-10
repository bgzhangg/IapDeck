import Foundation
import IAPDeckCore
import Observation

public enum SessionKind: Sendable {
    case ssh, rdp
}

/// Una pestaña: SSH (terminal integrada) o RDP (túnel + Windows App).
@MainActor
@Observable
public final class Session: Identifiable {
    public let id = UUID()
    public let instance: Instance
    public let kind: SessionKind
    public var ssh: SshSession?
    public var rdp: RdpSession?

    public init(instance: Instance, kind: SessionKind) {
        self.instance = instance
        self.kind = kind
    }

    public var title: String { instance.name }

    /// Cierra el proceso o túnel de la sesión.
    public func close() {
        ssh?.close()
        rdp?.close()
    }
}
