import AppKit
import SwiftUI

struct SerialSessionView: View {
    @Bindable var session: SerialSession

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if session.isReading { ProgressView().controlSize(.small) }
                if let error = session.error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .lineLimit(2)
                        .help(error)
                } else {
                    Text(session.text.isEmpty && !session.isReading ? "La VM no ha escrito nada en el puerto serie."
                                                                    : "Puerto serie 1")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Seguir", isOn: $session.isFollowing)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help("Leer lo nuevo cada 5 segundos")
                Button("Recargar") { session.reload() }
            }
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            Divider()
            LogTextView(text: session.text, revision: session.revision)
        }
    }
}

/// Texto largo de solo lectura: añade lo nuevo sin volver a pintar lo anterior y sigue
/// el final solo si el usuario ya estaba ahí.
private struct LogTextView: NSViewRepresentable {
    let text: String
    let revision: Int

    final class Coordinator {
        var revision = -1
        var length = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isRichText = false
            view.usesFindBar = true
            view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            view.textContainerInset = NSSize(width: 8, height: 8)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, let storage = view.textStorage else { return }
        let state = context.coordinator
        let new = text as NSString
        guard state.revision != revision || state.length != new.length else { return }
        let atEnd = scroll.contentView.bounds.maxY >= view.frame.height - 30
        if state.revision == revision, new.length > state.length {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor.textColor,
            ]
            storage.append(NSAttributedString(string: new.substring(from: state.length), attributes: attributes))
        } else {
            view.string = text
        }
        state.revision = revision
        state.length = new.length
        if atEnd { view.scrollToEndOfDocument(nil) }
    }
}
