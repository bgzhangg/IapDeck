import AppKit
import IAPDeckCore
import Observation

public enum RdpState: Equatable, Sendable {
    case connecting
    case open
    case failed(String)
    /// El puerto fijo de la VM lo ocupa otro proceso.
    case portInUse(Int)
    case disconnected
    case windowsAppMissing
}

/// Abre un `.rdp` en Windows App. Devuelve false si Windows App no está instalada.
@MainActor
public protocol RdpOpener: AnyObject {
    func open(_ url: URL) -> Bool
}

@MainActor
public final class WindowsAppOpener: RdpOpener {
    public static let bundleID = "com.microsoft.rdc.macos"
    public static let appStoreURL = URL(string: "macappstore://apps.apple.com/app/id1295203466")!

    public init() {}

    public func open(_ url: URL) -> Bool {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else {
            return false
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration)
        return true
    }
}

/// Sesión RDP: túnel IAP a un puerto local fijo por VM y `.rdp` abierto en Windows App.
@MainActor
@Observable
public final class RdpSession {
    public let instance: Instance
    public private(set) var state: RdpState = .connecting
    public private(set) var port: Int?
    /// Aviso para el usuario (p. ej. «Contraseña copiada…»).
    public private(set) var notice: String?
    /// Se llama si el túnel se cae después de abrirse (no al cerrarlo).
    @ObservationIgnored public var onDropped: (() -> Void)?

    @ObservationIgnored private let config: Config
    @ObservationIgnored private let environment: [String: String]
    @ObservationIgnored private let tunnelCommand: (Int) -> [String]
    @ObservationIgnored private let keychain: Keychain
    @ObservationIgnored private let clipboard: PasswordClipboard
    @ObservationIgnored private let opener: RdpOpener
    @ObservationIgnored private let rdpDirectory: URL
    @ObservationIgnored private var tunnel: IapTunnel?
    @ObservationIgnored private var rdpFile: URL?
    @ObservationIgnored private var closed = false

    public init(instance: Instance, config: Config, environment: [String: String],
                tunnelCommand: @escaping (Int) -> [String], keychain: Keychain,
                clipboard: PasswordClipboard, opener: RdpOpener, rdpDirectory: URL) {
        self.instance = instance
        self.config = config
        self.environment = environment
        self.tunnelCommand = tunnelCommand
        self.keychain = keychain
        self.clipboard = clipboard
        self.opener = opener
        self.rdpDirectory = rdpDirectory
    }

    /// Directorio privado para los `.rdp` de una sesión.
    public static func defaultDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("IAPDeck-rdp")
            .appendingPathComponent(UUID().uuidString)
    }

    var tunnelProcessIdentifier: Int32? { tunnel?.lastProcessIdentifier }

    public var hasStoredPassword: Bool { keychain.lookup(key: instance.key) != nil }

    /// Abre el túnel (en el puerto fijo de la VM, o `oneOffPort` solo esta vez) y Windows App.
    public func connect(oneOffPort: Int? = nil) async {
        guard !closed else { return }
        state = .connecting
        notice = nil
        if let old = tunnel {
            // Esperar a que el túnel anterior suelte el puerto fijo antes de reabrirlo.
            tunnel = nil
            await old.stopAndWait()
            guard !closed else { return }
        }
        let fixedPort = config.rdpPort(for: instance.key, isFree: { !isPortOpen($0) })
        try? config.save()
        let t = IapTunnel(environment: environment, commandFactory: tunnelCommand)
        t.onUnexpectedExit = { [weak self, weak t] message in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let t, self.tunnel === t, !self.closed else { return }
                    self.state = .failed(message)
                    self.onDropped?()
                }
            }
        }
        tunnel = t
        do {
            let p = try await t.start(localPort: oneOffPort ?? fixedPort)
            guard tunnel === t, !closed else { t.stop(); return }
            port = p
            state = .open
            openInWindowsApp()
        } catch let error as TunnelError {
            guard tunnel === t, !closed else { return }
            switch error {
            case .portInUse(let p): state = .portInUse(p)
            case .cancelled: break
            default: state = .failed(error.localizedDescription)
            }
        } catch {
            guard tunnel === t, !closed else { return }
            state = .failed(error.localizedDescription)
        }
    }

    public func reconnect() async {
        await connect()
    }

    /// El puerto fijo está ocupado: usa uno libre solo para esta conexión.
    public func useOtherPortOnce() async {
        await connect(oneOffPort: freePort())
    }

    /// Escribe el `.rdp` y lo abre en Windows App; copia la contraseña si está guardada.
    public func openInWindowsApp() {
        guard let port, !closed else { return }
        let user = config.rdpUser(instance.key)
        do {
            let url = try RdpFile.write(RdpFile.contents(port: port, username: user.username, domain: user.domain,
                                                             settings: config.rdpSettings(instance.key),
                                                             shareFolder: config.sharesFolder(instance.key)),
                                        vmName: instance.name, in: rdpDirectory)
            rdpFile = url
            guard opener.open(url) else {
                state = .windowsAppMissing
                return
            }
            if state == .windowsAppMissing { state = .open }
            copyPassword(automatic: true)
        } catch {
            state = .failed("No se pudo crear el archivo .rdp: \(error.localizedDescription)")
        }
    }

    public func copyPassword() {
        copyPassword(automatic: false)
    }

    private func copyPassword(automatic: Bool) {
        if let password = keychain.lookup(key: instance.key) {
            clipboard.copy(password)
            notice = "Contraseña copiada: pégala con ⌘V en Windows App. Se borrará del portapapeles en 30 s."
        } else if !automatic {
            notice = "No hay contraseña guardada para esta VM."
        }
    }

    /// Cierra el túnel (Windows App no avisa de cuándo se cierra su ventana).
    public func disconnect() {
        tunnel?.stop()
        tunnel = nil
        notice = nil
        state = .disconnected
    }

    /// Cierra el túnel y borra el `.rdp`.
    public func close() {
        closed = true
        tunnel?.stop()
        tunnel = nil
        try? FileManager.default.removeItem(at: rdpDirectory)
    }
}
