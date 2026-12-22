import Foundation

/// Archivo `.rdp` para Windows App. Nunca lleva contraseña.
public enum RdpFile {
    public static func contents(port: Int, username: String, domain: String,
                                settings: RdpSettings = RdpSettings(), shareFolder: Bool = false) -> String {
        var lines = ["full address:s:localhost:\(port)"]
        if !username.isEmpty {
            lines.append("username:s:" + (domain.isEmpty ? username : "\(domain)\\\(username)"))
        }
        let fullscreen = settings.display == .fullscreen
        lines += [
            "screen mode id:i:\(fullscreen ? 2 : 1)",
            "use multimon:i:\(fullscreen && settings.multimon ? 1 : 0)",
            "dynamic resolution:i:\(settings.display == .fixed ? 0 : 1)",
            "redirectclipboard:i:1",
            "audiomode:i:\(settings.sound ? 0 : 2)",
            // «*» activa la carpeta elegida en Windows App > Ajustes > General.
            "drivestoredirect:s:\(shareFolder ? "*" : "")",
        ]
        if settings.display == .fixed {
            lines += ["desktopwidth:i:\(settings.width)", "desktopheight:i:\(settings.height)"]
        }
        if settings.scale != 100 { lines.append("desktopscalefactor:i:\(settings.windowsAppScale)") }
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
