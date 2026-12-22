import Foundation
import IAPDeckCore
import Observation

/// Varias terminales SSH en cuadrícula, con la opción de escribir en todas a la vez.
@MainActor
@Observable
public final class MosaicSession {
    public struct Pane: Identifiable {
        public let instance: Instance
        public let ssh: SshSession
        public var id: String { instance.key }
    }

    public let panes: [Pane]
    /// Lo que se escribe en una terminal se envía también a las demás.
    public var isBroadcasting = false
    /// Se llama cuando terminan todas las terminales.
    @ObservationIgnored public var onAllEnded: (() -> Void)?

    public init(panes: [Pane]) {
        self.panes = panes
        for (index, pane) in panes.enumerated() {
            pane.ssh.onInput = { [weak self] data in self?.forward(data, from: index) }
            pane.ssh.onExit = { [weak self] _ in
                guard let self, self.panes.allSatisfy({ $0.ssh.ended }) else { return }
                self.onAllEnded?()
            }
        }
    }

    public var connectedCount: Int { panes.filter { !$0.ssh.ended }.count }

    /// Columnas de la cuadrícula: lo más cuadrada posible.
    public var columns: Int { Self.columns(for: panes.count) }

    nonisolated static func columns(for count: Int) -> Int {
        max(1, Int(Double(count).squareRoot().rounded(.up)))
    }

    private func forward(_ data: [UInt8], from source: Int) {
        guard isBroadcasting else { return }
        for (index, pane) in panes.enumerated() where index != source {
            pane.ssh.send(data)
        }
    }

    public func start() { panes.forEach { $0.ssh.start() } }

    public func close() { panes.forEach { $0.ssh.close() } }
}
