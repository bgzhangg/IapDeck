import AppKit
import SwiftTerm
import SwiftUI

/// Muestra la terminal de una sesión SSH. La terminal vive en `SshSession`, así que
/// cambiar de pestaña no corta la conexión.
struct SshSessionView: View {
    let session: SshSession
    var retryTitle = "Reconectar"
    /// false en el mosaico: hay varias terminales, y ni todas pueden tener el foco ni Intro
    /// debe reconectar una mientras se escribe en otra.
    var isOnlyTerminal = true
    var takesFocus = true

    var body: some View {
        TerminalHost(terminal: session.terminalView, takesFocus: takesFocus)
            .id(session.generation)
            .overlay {
                if session.ended {
                    endedOverlay
                }
            }
    }

    private var endedOverlay: some View {
        VStack(spacing: 10) {
            Text("Sesión terminada").font(.headline)
            if let code = session.exitCode, code != 0 {
                Text("Código de salida \(code)").font(.caption).foregroundStyle(.secondary)
            }
            Button(retryTitle) { session.reconnect() }
                .keyboardShortcut(isOnlyTerminal ? .defaultAction : nil)
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct TerminalHost: NSViewRepresentable {
    let terminal: TerminalView
    let takesFocus: Bool

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        attach(to: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        if terminal.superview !== container {
            container.subviews.forEach { $0.removeFromSuperview() }
            attach(to: container)
        }
    }

    private func attach(to container: NSView) {
        terminal.removeFromSuperview()
        terminal.frame = container.bounds
        terminal.autoresizingMask = [.width, .height]
        container.addSubview(terminal)
        guard takesFocus else { return }
        DispatchQueue.main.async {
            terminal.window?.makeFirstResponder(terminal)
        }
    }
}
