import Foundation
import IAPDeckCore
import Observation

public enum TunnelState: Equatable, Sendable {
    case connecting
    case open(Int)
    case failed(String)
    case closed
}

/// Túnel IAP suelto a cualquier puerto de una VM, para usarlo con otras herramientas.
@MainActor
@Observable
public final class TunnelSession {
    public let instance: Instance
    public let remotePort: Int
    /// Puerto local pedido; nil = uno libre cualquiera.
    public let localPort: Int?
    public private(set) var state: TunnelState = .connecting

    /// Se llama si el túnel se cae después de abrirse (no al cerrarlo).
    @ObservationIgnored public var onDropped: (() -> Void)?
    @ObservationIgnored private let environment: [String: String]
    @ObservationIgnored private let command: (Int) -> [String]
    @ObservationIgnored private var tunnel: IapTunnel?
    @ObservationIgnored private var finished = false

    public init(instance: Instance, remotePort: Int, localPort: Int?, environment: [String: String],
                command: @escaping (Int) -> [String]) {
        self.instance = instance
        self.remotePort = remotePort
        self.localPort = localPort
        self.environment = environment
        self.command = command
    }

    public var address: String? {
        if case .open(let port) = state { return "localhost:\(port)" }
        return nil
    }

    public func start() async {
        guard !finished else { return }
        state = .connecting
        if let old = tunnel {
            tunnel = nil
            await old.stopAndWait()
            guard !finished else { return }
        }
        let t = IapTunnel(environment: environment, commandFactory: command)
        t.onUnexpectedExit = { [weak self, weak t] message in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let t, self.tunnel === t, !self.finished else { return }
                    self.state = .failed("El túnel se cerró inesperadamente. \(message)")
                    self.onDropped?()
                }
            }
        }
        tunnel = t
        do {
            let port = try await t.start(localPort: localPort)
            guard tunnel === t, !finished else { t.stop(); return }
            state = .open(port)
        } catch {
            guard tunnel === t, !finished else { return }
            state = .failed(error.localizedDescription)
        }
    }

    /// Cierra el túnel pero deja la pestaña, para poder reabrirlo.
    public func stop() {
        tunnel?.stop()
        tunnel = nil
        state = .closed
    }

    public func close() {
        finished = true
        tunnel?.stop()
        tunnel = nil
    }
}
