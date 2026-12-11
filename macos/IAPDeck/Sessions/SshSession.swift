import AppKit
import Darwin
import IAPDeckCore
import Observation
import SwiftTerm

/// Terminal SwiftTerm con un comando de gcloud: `gcloud compute ssh --tunnel-through-iap`
/// o `gcloud auth login`.
@MainActor
@Observable
public final class SshSession {
    public let command: [String]
    /// La sesión terminó (el usuario hizo `exit` o se cayó la conexión).
    public private(set) var ended = false
    public private(set) var exitCode: Int32?
    /// Cambia en cada reconexión, para que la vista use la terminal nueva.
    public private(set) var generation = 0

    @ObservationIgnored private let gcloud: GcloudEnvironment
    @ObservationIgnored private var fontSize: Int
    @ObservationIgnored public private(set) var terminalView: LocalProcessTerminalView
    @ObservationIgnored private let delegate = TerminalDelegate()
    @ObservationIgnored private var closed = false
    /// Se llama cuando el proceso termina por sí solo (no al cerrar la pestaña).
    @ObservationIgnored public var onExit: ((Int32?) -> Void)?

    public convenience init(instance: Instance, gcloud: GcloudEnvironment, fontSize: Int) {
        self.init(command: gcloud.argv(Commands.ssh(instance)), gcloud: gcloud, fontSize: fontSize)
    }

    public init(command: [String], gcloud: GcloudEnvironment, fontSize: Int) {
        self.command = command
        self.gcloud = gcloud
        self.fontSize = fontSize
        self.terminalView = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        delegate.onTerminated = { [weak self] source, code in self?.processTerminated(source, code) }
    }

    /// Entorno del proceso de la terminal: el de gcloud más TERM y un idioma UTF-8.
    nonisolated static func terminalEnvironment(_ base: [String: String]) -> [String] {
        var env = base
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        if env["LANG"] == nil, env["LC_ALL"] == nil, env["LC_CTYPE"] == nil {
            env["LANG"] = "en_US.UTF-8"
        }
        return env.map { "\($0.key)=\($0.value)" }.sorted()
    }

    public func start() {
        configure(terminalView)
        let argv = command
        terminalView.startProcess(executable: argv[0],
                                  args: Array(argv.dropFirst()),
                                  environment: Self.terminalEnvironment(gcloud.environment),
                                  execName: nil)
    }

    public func reconnect() {
        guard !closed else { return }
        Self.kill(terminalView)
        terminalView = LocalProcessTerminalView(frame: terminalView.frame)
        ended = false
        exitCode = nil
        generation += 1
        start()
    }

    /// Termina el proceso y todo su grupo (gcloud y el ssh que lanza).
    public func close() {
        closed = true
        Self.kill(terminalView)
    }

    public func setFontSize(_ size: Int) {
        fontSize = size
        terminalView.font = Self.font(size)
    }

    private func configure(_ view: LocalProcessTerminalView) {
        view.font = Self.font(fontSize)
        view.processDelegate = delegate
        view.optionAsMetaKey = false
    }

    private static func font(_ size: Int) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: CGFloat(size), weight: .regular)
    }

    private func processTerminated(_ source: TerminalView, _ code: Int32?) {
        guard source === terminalView, !closed else { return }
        ended = true
        exitCode = code
        onExit?(code)
    }

    /// SIGTERM al grupo del proceso (forkpty lo hace líder de sesión) y SIGKILL a los 3 s si sigue vivo.
    private static func kill(_ view: LocalProcessTerminalView) {
        let pid = view.process?.shellPid ?? 0
        view.terminate()
        guard pid > 0 else { return }
        killpg(pid, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            if killpg(pid, 0) == 0 { killpg(pid, SIGKILL) }
        }
    }
}

/// Recibe los avisos de SwiftTerm (pueden llegar fuera del hilo principal).
private final class TerminalDelegate: LocalProcessTerminalViewDelegate {
    var onTerminated: (@MainActor (TerminalView, Int32?) -> Void)?

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        let handler = onTerminated
        DispatchQueue.main.async {
            MainActor.assumeIsolated { handler?(source, exitCode) }
        }
    }
}
