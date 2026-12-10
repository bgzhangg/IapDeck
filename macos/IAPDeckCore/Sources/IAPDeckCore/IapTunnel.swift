import Foundation

public enum TunnelError: Error, Equatable, Sendable {
    case portInUse(Int)
    case processFailed(String)
    case timeout(String)
    case cancelled
}

extension TunnelError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .portInUse(let p): return "El puerto local \(p) ya está en uso."
        case .processFailed(let m): return m
        case .timeout(let m): return "El túnel no respondió a tiempo." + (m.isEmpty ? "" : "\n\(m)")
        case .cancelled: return "Conexión cancelada."
        }
    }
}

/// Un puerto TCP libre en 127.0.0.1 asignado por el sistema.
public func freePort() -> Int {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return 0 }
    defer { close(fd) }
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    let ok = withUnsafeMutablePointer(to: &addr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
            bind(fd, sa, len) == 0 && getsockname(fd, sa, &len) == 0
        }
    }
    return ok ? Int(UInt16(bigEndian: addr.sin_port)) : 0
}

/// True si algo acepta conexiones TCP en 127.0.0.1:port (espera como mucho 0,3 s).
public func isPortOpen(_ port: Int) -> Bool {
    guard port > 0, port < 65536 else { return false }
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = UInt16(port).bigEndian
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    let rc = withUnsafePointer(to: &addr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    if rc == 0 { return true }
    guard errno == EINPROGRESS else { return false }
    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
    guard poll(&pfd, 1, 300) == 1 else { return false }
    var err: Int32 = 0
    var errLen = socklen_t(MemoryLayout<Int32>.size)
    getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &errLen)
    return err == 0
}

/// Túnel IAP local: lanza `commandFactory(port)` y espera a que el puerto acepte TCP.
/// `stop()` (desde cualquier hilo) cancela también un `start()` en curso y nunca deja
/// el proceso huérfano. Espejo de `iapdeck/tunnel.py`.
public final class IapTunnel: @unchecked Sendable {
    private let environment: [String: String]
    private let commandFactory: (Int) -> [String]
    private let lock = NSLock()
    private var process: Process?
    private var generation = 0
    private var established = false
    private var _port: Int?
    private var _lastPID: Int32?
    private var _onUnexpectedExit: (@Sendable (String) -> Void)?

    public init(environment: [String: String], commandFactory: @escaping (Int) -> [String]) {
        self.environment = environment
        self.commandFactory = commandFactory
    }

    public var port: Int? { locked { _port } }

    public var isAlive: Bool { locked { process?.isRunning ?? false } }

    /// PID del último proceso lanzado (diagnóstico y tests).
    public var lastProcessIdentifier: Int32? { locked { _lastPID } }

    /// El proceso murió después de un `start` correcto; recibe el error legible.
    public var onUnexpectedExit: (@Sendable (String) -> Void)? {
        get { locked { _onUnexpectedExit } }
        set { locked { _onUnexpectedExit = newValue } }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    public func start(timeout: TimeInterval = 30, localPort: Int? = nil) async throws -> Int {
        // Una sola sección: un stop() que llegue a partir de aquí cambia `generation` y se respeta.
        let (gen, previous): (Int, Process?) = locked {
            generation += 1
            established = false
            let p = process
            process = nil
            return (generation, p)
        }
        if let previous { Self.terminate(previous) }
        if let lp = localPort, isPortOpen(lp) { throw TunnelError.portInUse(lp) }
        let port = localPort ?? freePort()

        let proc = Process()
        let argv = commandFactory(port)
        guard let exe = argv.first else { throw TunnelError.processFailed("Comando vacío") }
        proc.executableURL = URL(fileURLWithPath: exe)
        proc.arguments = Array(argv.dropFirst())
        proc.environment = environment
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        let errPipe = Pipe()
        proc.standardError = errPipe
        let stderr = StderrBuffer()
        errPipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { stderr.append(d) }
        }

        proc.terminationHandler = { [weak self] _ in
            guard let self else { return }
            let callback: (@Sendable (String) -> Void)? = self.locked {
                guard self.process === proc, self.generation == gen, self.established else { return nil }
                self.process = nil
                self.established = false
                return self._onUnexpectedExit
            }
            if let callback {
                Thread.sleep(forTimeInterval: 0.05) // deja llegar el final de stderr
                callback(Self.message(stderr.text, status: proc.terminationStatus))
            }
        }

        do {
            try proc.run()
        } catch {
            errPipe.fileHandleForReading.readabilityHandler = nil
            throw TunnelError.processFailed("No se pudo ejecutar \(exe): \(error.localizedDescription)")
        }
        let stillCurrent: Bool = locked {
            guard generation == gen else { return false }
            process = proc
            _port = port
            _lastPID = proc.processIdentifier
            return true
        }
        if !stillCurrent {
            Self.terminate(proc)
            throw TunnelError.cancelled
        }

        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if locked({ generation != gen }) {
                Self.terminate(proc)
                throw TunnelError.cancelled
            }
            if !proc.isRunning {
                locked { if process === proc { process = nil } }
                if locked({ generation != gen }) { throw TunnelError.cancelled }
                try? await Task.sleep(nanoseconds: 50_000_000)
                throw TunnelError.processFailed(Self.message(stderr.text, status: proc.terminationStatus))
            }
            if isPortOpen(port) {
                if proc.isRunning {
                    let ok: Bool = locked {
                        guard generation == gen else { return false }
                        established = true
                        return true
                    }
                    if ok { return port }
                    Self.terminate(proc)
                    throw TunnelError.cancelled
                }
                continue // el puerto lo ocupa otro proceso: lo detecta la siguiente vuelta
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        let msg = GcloudErrors.message(fromStderr: stderr.text)
        stop()
        throw TunnelError.timeout(msg)
    }

    public func stop() {
        if let proc = detach() { Self.terminate(proc) }
    }

    /// Como `stop()`, pero espera (hasta `timeout`) a que el proceso termine y libere el puerto.
    public func stopAndWait(timeout: TimeInterval = 6) async {
        guard let proc = detach() else { return }
        Self.terminate(proc)
        let deadline = Date().addingTimeInterval(timeout)
        while proc.isRunning, Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    /// Cancela cualquier arranque en curso y devuelve el proceso actual, si lo hay.
    private func detach() -> Process? {
        locked {
            generation += 1
            established = false
            let p = process
            process = nil
            return p
        }
    }

    private static func message(_ stderr: String, status: Int32) -> String {
        let m = GcloudErrors.message(fromStderr: stderr)
        return m.isEmpty ? "gcloud terminó con código \(status)" : m
    }

    /// SIGTERM y, si sigue vivo a los 5 s, SIGKILL. No bloquea a quien llama.
    private static func terminate(_ proc: Process) {
        guard proc.isRunning else { return }
        let pid = proc.processIdentifier
        proc.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
            if proc.isRunning { kill(pid, SIGKILL) }
        }
    }
}

private final class StderrBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func append(_ d: Data) { lock.lock(); data.append(d); lock.unlock() }
    var text: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data, as: UTF8.self) }
}
