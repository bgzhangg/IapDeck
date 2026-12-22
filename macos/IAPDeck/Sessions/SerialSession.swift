import Foundation
import IAPDeckCore
import Observation

/// Salida del puerto serie de una VM: se lee entera y luego solo lo nuevo, cada pocos segundos.
@MainActor
@Observable
public final class SerialSession {
    /// Evita que el texto crezca sin límite.
    static let maxCharacters = 2_000_000

    public let instance: Instance
    public private(set) var text = ""
    /// Cambia cuando el texto deja de ser una continuación del anterior (recarga o recorte).
    public private(set) var revision = 0
    public private(set) var error: String?
    public private(set) var isReading = false
    public var isFollowing = true

    @ObservationIgnored private let read: (Int) async -> ProcessResult
    @ObservationIgnored private let describeError: (ProcessResult) -> String
    @ObservationIgnored private let interval: TimeInterval
    @ObservationIgnored private var nextStart = 0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var loop: Task<Void, Never>?

    /// `read(desde)` ejecuta `get-serial-port-output --start desde`.
    public init(instance: Instance, interval: TimeInterval = 5,
                describeError: @escaping (ProcessResult) -> String,
                read: @escaping (Int) async -> ProcessResult) {
        self.instance = instance
        self.interval = interval
        self.describeError = describeError
        self.read = read
    }

    public func start() {
        loop?.cancel()
        loop = Task { [weak self, interval] in
            await self?.fetch()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                if self.isFollowing { await self.fetch() }
            }
        }
    }

    /// Vuelve a leer la salida desde el principio.
    public func reload() {
        generation += 1
        nextStart = 0
        text = ""
        revision += 1
        isReading = false
        start()
    }

    func fetch() async {
        guard !isReading else { return }
        isReading = true
        let current = generation
        let result = await read(nextStart)
        guard current == generation else { return }
        isReading = false
        guard result.status == 0 else {
            error = describeError(result)
            return
        }
        error = nil
        if let next = parseSerialNextStart(result.stderr) { nextStart = next }
        guard !result.stdout.isEmpty else { return }
        text += result.stdout
        if text.count > Self.maxCharacters {
            text = String(text.suffix(Self.maxCharacters))
            revision += 1
        }
    }

    public func close() {
        generation += 1
        loop?.cancel()
        loop = nil
    }
}
