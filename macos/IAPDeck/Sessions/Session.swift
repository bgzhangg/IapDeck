import Foundation
import IAPDeckCore
import Observation

public enum SessionKind: Sendable {
    case ssh, rdp, login, tunnel, serial, mosaic
}

/// Una pestaña: SSH (terminal integrada), RDP (túnel + Windows App), inicio de sesión de gcloud,
/// túnel suelto a un puerto, puerto serie o mosaico de terminales.
@MainActor
@Observable
public final class Session: Identifiable {
    public let id = UUID()
    /// VM de la sesión (nil en el inicio de sesión y en el mosaico).
    public let instance: Instance?
    public let kind: SessionKind
    public let title: String
    public var ssh: SshSession?
    public var rdp: RdpSession?
    public var tunnel: TunnelSession?
    public var serial: SerialSession?
    public var mosaic: MosaicSession?

    public init(instance: Instance?, kind: SessionKind, title: String? = nil) {
        self.instance = instance
        self.kind = kind
        self.title = title ?? instance?.name ?? ""
    }

    /// Todas las terminales de la pestaña.
    var terminals: [SshSession] {
        (ssh.map { [$0] } ?? []) + (mosaic?.panes.map(\.ssh) ?? [])
    }

    /// Cierra los procesos o túneles de la sesión.
    public func close() {
        ssh?.close()
        rdp?.close()
        tunnel?.close()
        serial?.close()
        mosaic?.close()
    }
}
