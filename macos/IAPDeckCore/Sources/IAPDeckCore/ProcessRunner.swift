import Darwin
import Foundation

public struct ProcessResult: Sendable, Equatable {
    public let status: Int32
    public let stdout: String
    public let stderr: String

    public init(status: Int32, stdout: String, stderr: String) {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// Procesos de `runProcess` en marcha, para no dejar ninguno al salir de la app.
public final class RunningProcesses: @unchecked Sendable {
    public static let shared = RunningProcesses()

    private let lock = NSLock()
    private var processes: Set<Process> = []

    func insert(_ p: Process) { lock.withLock { _ = processes.insert(p) } }
    func remove(_ p: Process) { lock.withLock { _ = processes.remove(p) } }

    /// Termina todos, con los procesos que hayan lanzado (gcloud lanza scp, y este, otro gcloud).
    public func terminateAll() {
        for p in lock.withLock({ processes }) where p.isRunning { terminateTree(p.processIdentifier) }
    }
}

/// SIGTERM a un proceso y a todos sus descendientes.
func terminateTree(_ pid: pid_t) {
    // Antes de terminar al padre: después, los hijos pasan a depender de launchd.
    let children = childProcesses(of: pid)
    kill(pid, SIGTERM)
    children.forEach(terminateTree)
}

func childProcesses(of pid: pid_t) -> [pid_t] {
    var pids = [pid_t](repeating: 0, count: 256)
    let count = proc_listchildpids(pid, &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    return count > 0 ? Array(pids.prefix(Int(count))).filter { $0 > 0 } : []
}

private final class DataBox: @unchecked Sendable {
    var data = Data()
}

/// Ejecuta `argv` (sin shell) con el entorno dado y devuelve su salida completa.
/// Si no se puede lanzar, `status == -1` y el motivo va en `stderr`. Pasado `timeout`, lo termina.
///
/// Usa hilos propios: con las colas globales, muchas llamadas a la vez agotan sus hilos y ninguna
/// puede leer su salida de error, así que se bloquean todas.
public func runProcess(_ argv: [String], environment: [String: String],
                       timeout: TimeInterval? = nil) async -> ProcessResult {
    guard let exe = argv.first else {
        return ProcessResult(status: -1, stdout: "", stderr: "Comando vacío")
    }
    return await withCheckedContinuation { cont in
        Thread.detachNewThread {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = Array(argv.dropFirst())
            p.environment = environment
            let out = Pipe(), err = Pipe()
            p.standardOutput = out
            p.standardError = err
            p.standardInput = FileHandle.nullDevice
            do {
                try p.run()
            } catch {
                cont.resume(returning: ProcessResult(status: -1, stdout: "",
                                                     stderr: "No se pudo ejecutar \(exe): \(error.localizedDescription)"))
                return
            }
            RunningProcesses.shared.insert(p)
            let timedOut = DataBox()
            var timer: DispatchSourceTimer?
            if let timeout {
                let t = DispatchSource.makeTimerSource(queue: .main)
                t.schedule(deadline: .now() + timeout)
                t.setEventHandler {
                    guard p.isRunning else { return }
                    timedOut.data = Data([1])
                    terminateTree(p.processIdentifier)
                }
                t.resume()
                timer = t
            }
            // Leer las dos salidas en paralelo para que ninguna llene su búfer y bloquee.
            let errData = DataBox()
            let errDone = DispatchSemaphore(value: 0)
            Thread.detachNewThread {
                errData.data = err.fileHandleForReading.readDataToEndOfFile()
                errDone.signal()
            }
            let outData = out.fileHandleForReading.readDataToEndOfFile()
            errDone.wait()
            p.waitUntilExit()
            timer?.cancel()
            RunningProcesses.shared.remove(p)
            let stderr = timedOut.data.isEmpty ? String(decoding: errData.data, as: UTF8.self) : "gcloud tardó demasiado en responder."
            cont.resume(returning: ProcessResult(status: p.terminationStatus,
                                                 stdout: String(decoding: outData, as: UTF8.self), stderr: stderr))
        }
    }
}
