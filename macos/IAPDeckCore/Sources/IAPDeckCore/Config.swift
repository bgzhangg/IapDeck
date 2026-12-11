import Foundation

/// Configuración en JSON con el mismo formato que la versión de Linux.
/// Las claves que esta versión no usa se conservan tal cual al guardar.
public final class Config {
    public struct RdpUser: Equatable, Sendable {
        public var username: String
        public var domain: String
        public init(username: String, domain: String) {
            self.username = username
            self.domain = domain
        }
    }

    public static let firstRdpPort = 33890

    public let url: URL
    private var data: [String: Any]

    private init(url: URL, data: [String: Any]) {
        self.url = url
        self.data = data
    }

    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("IAP Deck").appendingPathComponent("config.json")
    }

    public static func load(from url: URL) -> Config {
        let parsed = (try? Data(contentsOf: url))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        return Config(url: url, data: parsed ?? [:])
    }

    public func save() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let json = try JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys])
        try json.write(to: url, options: .atomic)
    }

    // MARK: Proyectos

    public var projects: [String] { data["projects"] as? [String] ?? [] }

    public func addProject(_ project: String) {
        let p = project.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty, !projects.contains(p) else { return }
        data["projects"] = projects + [p]
    }

    public func removeProject(_ project: String) {
        data["projects"] = projects.filter { $0 != project }
    }

    // MARK: Favoritos (clave "favorites", formato Linux: claves «proyecto/zona/vm»)

    public var favorites: [String] { data["favorites"] as? [String] ?? [] }

    public func isFavorite(_ key: String) -> Bool { favorites.contains(key) }

    public func setFavorite(_ key: String, _ favorite: Bool) {
        if favorite {
            if !isFavorite(key) { data["favorites"] = favorites + [key] }
        } else {
            data["favorites"] = favorites.filter { $0 != key }
        }
    }

    // MARK: Usuario RDP (clave "rdp", formato Linux)

    public func rdpUser(_ key: String) -> RdpUser {
        let entry = (data["rdp"] as? [String: Any])?[key] as? [String: Any] ?? [:]
        return RdpUser(username: entry["username"] as? String ?? "",
                       domain: entry["domain"] as? String ?? "")
    }

    /// True si ya se guardó usuario/dominio para la VM (aunque estén vacíos).
    public func hasRdpUser(_ key: String) -> Bool {
        (data["rdp"] as? [String: Any])?[key] != nil
    }

    public func setRdpUser(_ key: String, _ user: RdpUser) {
        var rdp = data["rdp"] as? [String: Any] ?? [:]
        var entry = rdp[key] as? [String: Any] ?? [:]
        entry["username"] = user.username
        entry["domain"] = user.domain
        rdp[key] = entry
        data["rdp"] = rdp
    }

    // MARK: Puerto RDP fijo por VM (clave "rdp_ports")

    /// Puerto local guardado para la VM; si no hay, asigna el primero ≥ 33890 que no use
    /// otra VM y que `isFree` acepte (queda en memoria hasta `save()`).
    public func rdpPort(for key: String, isFree: (Int) -> Bool) -> Int {
        var ports = data["rdp_ports"] as? [String: Any] ?? [:]
        if let saved = (ports[key] as? NSNumber)?.intValue { return saved }
        let used = Set(ports.values.compactMap { ($0 as? NSNumber)?.intValue })
        var port = Self.firstRdpPort
        while port < 65535, used.contains(port) || !isFree(port) { port += 1 }
        ports[key] = port
        data["rdp_ports"] = ports
        return port
    }

    // MARK: Ajustes propios de macOS (clave "macos")

    private var mac: [String: Any] {
        get { data["macos"] as? [String: Any] ?? [:] }
        set { data["macos"] = newValue }
    }

    public var gcloudPath: String? {
        get { (mac["gcloud_path"] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        set { mac["gcloud_path"] = newValue }
    }

    public var terminalFontSize: Int {
        get { (mac["terminal_font_size"] as? NSNumber)?.intValue ?? 13 }
        set { mac["terminal_font_size"] = newValue }
    }

    /// Grupos plegados en la barra lateral (organizaciones, «favorites»…).
    public var collapsedGroups: [String] {
        get { mac["collapsed_groups"] as? [String] ?? [] }
        set { mac["collapsed_groups"] = newValue }
    }

    /// Proyectos desplegados en la barra lateral (se recargan al abrir la app).
    public var expandedProjects: [String] {
        get { mac["expanded_projects"] as? [String] ?? [] }
        set { mac["expanded_projects"] = newValue }
    }
}
