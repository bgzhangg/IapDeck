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

    // MARK: Grupos de VMs (clave "groups", formato Linux)

    public var groups: [String: [String]] { data["groups"] as? [String: [String]] ?? [:] }

    /// Nombres de los grupos, en orden alfabético.
    public var groupNames: [String] {
        groups.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public func groups(of key: String) -> [String] {
        let all = groups
        return groupNames.filter { all[$0]?.contains(key) == true }
    }

    public func addToGroup(_ group: String, _ key: String) {
        let name = group.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var all = groups
        if all[name]?.contains(key) != true { all[name, default: []].append(key) }
        data["groups"] = all
    }

    /// Quita la VM del grupo; un grupo sin VMs desaparece.
    public func removeFromGroup(_ group: String, _ key: String) {
        var all = groups
        guard let keys = all[group] else { return }
        let rest = keys.filter { $0 != key }
        all[group] = rest.isEmpty ? nil : rest
        data["groups"] = all
    }

    public func deleteGroup(_ group: String) {
        var all = groups
        all[group] = nil
        data["groups"] = all
    }

    // MARK: Opciones por VM (claves "rdp_settings" y "ssh_settings", formato Linux)

    private func entry(_ section: String, _ key: String) -> [String: Any] {
        (data[section] as? [String: Any])?[key] as? [String: Any] ?? [:]
    }

    private func setEntry(_ section: String, _ key: String, _ values: [String: Any]) {
        var all = data[section] as? [String: Any] ?? [:]
        all[key] = entry(section, key).merging(values) { _, new in new }
        data[section] = all
    }

    public func rdpSettings(_ key: String) -> RdpSettings {
        let e = entry("rdp_settings", key)
        let d = RdpSettings()
        let scale = (e["scale"] as? NSNumber)?.intValue ?? d.scale
        return RdpSettings(display: (e["display"] as? String).flatMap(RdpSettings.Display.init) ?? d.display,
                           width: (e["width"] as? NSNumber)?.intValue ?? d.width,
                           height: (e["height"] as? NSNumber)?.intValue ?? d.height,
                           multimon: e["multimon"] as? Bool ?? d.multimon,
                           scale: RdpSettings.scales.contains(scale) ? scale : d.scale,
                           drive: e["drive"] as? String ?? d.drive,
                           sound: e["sound"] as? Bool ?? d.sound)
    }

    public func setRdpSettings(_ key: String, _ s: RdpSettings) {
        setEntry("rdp_settings", key, ["display": s.display.rawValue, "width": s.width, "height": s.height,
                                       "multimon": s.multimon, "scale": s.scale, "drive": s.drive,
                                       "sound": s.sound])
    }

    public func sshSettings(_ key: String) -> SshSettings {
        let e = entry("ssh_settings", key)
        return SshSettings(user: e["user"] as? String ?? "", keyFile: e["key_file"] as? String ?? "")
    }

    public func setSshSettings(_ key: String, _ s: SshSettings) {
        setEntry("ssh_settings", key, ["user": s.user, "key_file": s.keyFile])
    }

    // MARK: Sesiones de la última vez (clave "last_sessions", formato Linux)

    /// VMs con sesión abierta al cerrar. Se suponen encendidas: su estado real se sabe al cargarlas.
    public var lastSessions: [Instance] {
        (data["last_sessions"] as? [[String: Any]] ?? []).compactMap { item in
            guard let project = item["project"] as? String, let zone = item["zone"] as? String,
                  let name = item["name"] as? String else { return nil }
            let os = (item["os"] as? String).flatMap(GuestOS.init) ?? .linux
            return Instance(project: project, zone: zone, name: name, status: "RUNNING", os: os)
        }
    }

    public func setLastSessions(_ instances: [Instance]) {
        var seen: Set<String> = []
        data["last_sessions"] = instances.filter { seen.insert($0.key).inserted }.map {
            ["project": $0.project, "zone": $0.zone, "name": $0.name, "os": $0.os.rawValue]
        }
    }

    // MARK: Preferencias comunes con Linux (clave "prefs")

    private var prefs: [String: Any] {
        get { data["prefs"] as? [String: Any] ?? [:] }
        set { data["prefs"] = newValue }
    }

    public var restoreSessions: RestoreMode {
        get { (prefs["restore_sessions"] as? String).flatMap(RestoreMode.init) ?? .ask }
        set { prefs["restore_sessions"] = newValue.rawValue }
    }

    /// Cada cuántos minutos se actualizan las VMs (0 = nunca).
    public var autoRefreshMinutes: Int {
        get { max(0, (prefs["auto_refresh_minutes"] as? NSNumber)?.intValue ?? 2) }
        set { prefs["auto_refresh_minutes"] = newValue }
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

    /// VMs Windows que comparten la carpeta elegida en los ajustes de Windows App
    /// (el `.rdp` no puede indicar qué carpeta, así que aquí solo se activa o no).
    public func sharesFolder(_ key: String) -> Bool {
        (mac["share_folder"] as? [String] ?? []).contains(key)
    }

    public func setSharesFolder(_ key: String, _ share: Bool) {
        let others = (mac["share_folder"] as? [String] ?? []).filter { $0 != key }
        mac["share_folder"] = share ? others + [key] : others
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
