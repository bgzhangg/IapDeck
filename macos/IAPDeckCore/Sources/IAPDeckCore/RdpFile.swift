import Foundation

/// Archivo `.rdp` para Windows App. Nunca lleva contraseña.
public enum RdpFile {
    public static func contents(port: Int, username: String, domain: String) -> String {
        var lines = ["full address:s:localhost:\(port)"]
        if !username.isEmpty {
            lines.append("username:s:" + (domain.isEmpty ? username : "\(domain)\\\(username)"))
        }
        lines += [
            "screen mode id:i:1",
            "dynamic resolution:i:1",
            "redirectclipboard:i:1",
            "audiomode:i:0",
        ]
        return lines.map { $0 + "\r\n" }.joined()
    }

    /// Escribe `<vmName>.rdp` en `dir` (creado con 0700) con permisos 0600.
    /// Windows App usa el nombre del archivo como título de la conexión.
    public static func write(_ contents: String, vmName: String, in dir: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let safe = vmName.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let url = dir.appendingPathComponent(safe + ".rdp")
        try? fm.removeItem(at: url)
        guard fm.createFile(atPath: url.path, contents: Data(contents.utf8),
                            attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        return url
    }
}
