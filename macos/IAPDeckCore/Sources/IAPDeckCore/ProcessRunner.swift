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

/// Ejecuta `argv` (sin shell) con el entorno dado y devuelve su salida completa.
/// Si no se puede lanzar, `status == -1` y el motivo va en `stderr`.
public func runProcess(_ argv: [String], environment: [String: String]) async -> ProcessResult {
    guard let exe = argv.first else {
        return ProcessResult(status: -1, stdout: "", stderr: "Comando vacío")
    }
    return await withCheckedContinuation { cont in
        DispatchQueue.global().async {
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
            // Leer las dos salidas en paralelo para que ninguna llene su búfer y bloquee.
            var errData = Data()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global().async {
                errData = err.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
            let outData = out.fileHandleForReading.readDataToEndOfFile()
            group.wait()
            p.waitUntilExit()
            cont.resume(returning: ProcessResult(status: p.terminationStatus,
                                                 stdout: String(decoding: outData, as: UTF8.self),
                                                 stderr: String(decoding: errData, as: UTF8.self)))
        }
    }
}
