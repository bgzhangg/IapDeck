import Foundation

/// Ruta de gcloud y entorno con el que se lanzan los procesos hijos.
public struct GcloudEnvironment: Sendable, Equatable {
    public let gcloudPath: String
    public let environment: [String: String]

    public init(gcloudPath: String, environment: [String: String]) {
        self.gcloudPath = gcloudPath
        self.environment = environment
    }

    /// Sustituye el "gcloud" inicial de un comando por la ruta real.
    public func argv(_ command: [String]) -> [String] {
        guard command.first == "gcloud" else { return command }
        return [gcloudPath] + command.dropFirst()
    }
}

/// Encuentra gcloud aunque la app se abra desde el Finder (sin el PATH del shell).
public enum GcloudLocator {
    static let envMarker = "__IAPDECK_ENV__"

    public static func locate(preferredPath: String?, home: String,
                              isExecutable: (String) -> Bool,
                              loginShellLookup: () -> String?) -> String? {
        var candidates: [String] = []
        if let p = preferredPath, !p.isEmpty { candidates.append(p) }
        candidates += ["/opt/homebrew/bin/gcloud", "/usr/local/bin/gcloud",
                       (home as NSString).appendingPathComponent("google-cloud-sdk/bin/gcloud")]
        if let found = candidates.first(where: isExecutable) { return found }
        return loginShellLookup()
    }

    /// `PATH` = directorio de gcloud, /usr/bin, /bin y después el PATH de `base`, sin duplicados.
    public static func childEnvironment(base: [String: String], gcloudPath: String) -> [String: String] {
        var env = base
        let gcloudDir = (gcloudPath as NSString).deletingLastPathComponent
        var seen = Set<String>()
        let parts = [gcloudDir, "/usr/bin", "/bin"]
            + (base["PATH"] ?? "").split(separator: ":").map(String.init)
        env["PATH"] = parts.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: ":")
        return env
    }

    /// Primer `gcloud` ejecutable en los directorios de un PATH.
    public static func findInPath(_ path: String, isExecutable: (String) -> Bool) -> String? {
        path.split(separator: ":").map { "\($0)/gcloud" }.first(where: isExecutable)
    }

    /// Lee lo que hay tras el marcador como `CLAVE=valor` separados por NUL.
    public static func parseLoginEnv(_ data: Data) -> [String: String]? {
        let marker = Data((envMarker + "\0").utf8)
        guard let range = data.range(of: marker) else { return nil }
        var env: [String: String] = [:]
        for chunk in data[range.upperBound...].split(separator: 0) {
            let entry = String(decoding: chunk, as: UTF8.self)
            guard let eq = entry.firstIndex(of: "="), eq != entry.startIndex else { continue }
            env[String(entry[..<eq])] = String(entry[entry.index(after: eq)...])
        }
        return env
    }

    /// Ejecuta `shell <flags> -c script` y devuelve su stdout, o nil si falla o tarda más de `timeout`.
    static func runLoginShell(_ shell: String, flags: [String] = ["-l"], script: String,
                              timeout: TimeInterval) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: shell)
        p.arguments = flags + ["-c", script]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        let lock = NSLock()
        var buffer = Data()
        out.fileHandleForReading.readabilityHandler = { h in
            let chunk = h.availableData
            lock.lock(); buffer.append(chunk); lock.unlock()
        }
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do { try p.run() } catch {
            out.fileHandleForReading.readabilityHandler = nil
            return nil
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            if done.wait(timeout: .now() + 0.5) == .timedOut { kill(p.processIdentifier, SIGKILL) }
            out.fileHandleForReading.readabilityHandler = nil
            return nil
        }
        out.fileHandleForReading.readabilityHandler = nil
        // Lo que quede en la tubería (sin esperar EOF: un nieto podría tenerla abierta).
        let fd = out.fileHandleForReading.fileDescriptor
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        var chunk = [UInt8](repeating: 0, count: 65536)
        lock.lock()
        while true {
            let n = read(fd, &chunk, chunk.count)
            if n <= 0 { break }
            buffer.append(contentsOf: chunk[0..<n])
        }
        let result = buffer
        lock.unlock()
        return p.terminationStatus == 0 ? result : nil
    }

    /// Entorno completo de un shell de login (CLOUDSDK_*, proxy, PATH…), o nil si falla o tarda.
    public static func captureLoginEnvironment(shell: String, timeout: TimeInterval = 5) -> [String: String]? {
        let script = "printf '\(envMarker)\\000'; env -0"
        // Interactivo y de login, como una ventana de Terminal: así se lee también ~/.zshrc,
        // donde suelen estar el PATH de gcloud, CLOUDSDK_* o el proxy. Si falla, solo de login.
        for flags in [["-i", "-l"], ["-l"]] {
            if let env = runLoginShell(shell, flags: flags, script: script, timeout: timeout).flatMap(parseLoginEnv) {
                return env
            }
        }
        return nil
    }

    /// Combina todo con el sistema real.
    public static func resolve(preferredPath: String?) -> GcloudEnvironment? {
        let processEnv = ProcessInfo.processInfo.environment
        let shell = processEnv["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        let loginEnv = captureLoginEnvironment(shell: shell)
        let base = loginEnv ?? processEnv
        let fm = FileManager.default
        let path = locate(
            preferredPath: preferredPath,
            home: base["HOME"] ?? NSHomeDirectory(),
            isExecutable: { fm.isExecutableFile(atPath: $0) },
            loginShellLookup: {
                if let env = loginEnv {
                    return findInPath(env["PATH"] ?? "", isExecutable: { fm.isExecutableFile(atPath: $0) })
                }
                guard let data = runLoginShell(shell, flags: ["-i", "-l"], script: "command -v gcloud",
                                               timeout: 5) else { return nil }
                let line = String(decoding: data, as: UTF8.self)
                    .split(separator: "\n").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
                return line.hasPrefix("/") && fm.isExecutableFile(atPath: line) ? line : nil
            })
        guard let gcloud = path else { return nil }
        return GcloudEnvironment(gcloudPath: gcloud, environment: childEnvironment(base: base, gcloudPath: gcloud))
    }
}
