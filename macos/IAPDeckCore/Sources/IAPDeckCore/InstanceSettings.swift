import Foundation

/// Opciones de RDP de una VM (clave "rdp_settings", formato Linux).
public struct RdpSettings: Equatable, Sendable {
    public enum Display: String, CaseIterable, Sendable { case dynamic, fullscreen, fixed }
    public static let scales = [100, 140, 180]

    public var display: Display
    public var width: Int
    public var height: Int
    /// Usar todos los monitores (solo en pantalla completa).
    public var multimon: Bool
    public var scale: Int
    /// Carpeta compartida en Linux. En Mac se conserva pero no se usa: ver `Config.sharesFolder`.
    public var drive: String
    public var sound: Bool

    public init(display: Display = .dynamic, width: Int = 1920, height: Int = 1080, multimon: Bool = false,
                scale: Int = 100, drive: String = "", sound: Bool = true) {
        self.display = display
        self.width = width
        self.height = height
        self.multimon = multimon
        self.scale = scale
        self.drive = drive
        self.sound = sound
    }

    /// Windows App no admite 140 ni 180: se usa el valor admitido más cercano.
    public var windowsAppScale: Int {
        switch scale {
        case 140: return 150
        case 180: return 175
        default: return 100
        }
    }
}

/// Opciones de SSH de una VM (clave "ssh_settings", formato Linux). Vacío = lo que decida gcloud.
public struct SshSettings: Equatable, Sendable {
    public var user: String
    public var keyFile: String

    public init(user: String = "", keyFile: String = "") {
        self.user = user
        self.keyFile = keyFile
    }
}

/// Qué hacer al abrir la app con las sesiones de la última vez.
public enum RestoreMode: String, CaseIterable, Sendable {
    case ask, always, never
}
