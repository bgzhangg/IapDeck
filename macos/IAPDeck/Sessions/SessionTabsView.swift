import IAPDeckCore
import SwiftUI

struct SessionTabsView: View {
    @Bindable var model: AppModel

    var body: some View {
        if model.sessions.isEmpty {
            ContentUnavailableView {
                Label("Sin sesiones", systemImage: "rectangle.stack")
            } description: {
                Text("Haz doble clic en una VM para conectar.")
            }
        } else {
            VStack(spacing: 0) {
                tabBar
                Divider()
                if let session = model.selectedSession {
                    SessionContentView(model: model, session: session)
                        .id(session.id)
                } else {
                    Color.clear
                }
            }
        }
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(model.sessions) { session in
                    SessionTab(session: session,
                               selected: session.id == model.selectedSessionID,
                               select: { model.selectedSessionID = session.id },
                               close: { model.closeSession(session.id) })
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
        }
        .background(.bar)
    }
}

private struct SessionTab: View {
    let session: Session
    let selected: Bool
    let select: () -> Void
    let close: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)
            Image(systemName: session.kind.symbol)
                .foregroundStyle(.secondary)
            Text(session.title).lineLimit(1)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(selected || hovering ? 1 : 0.35)
            .help("Cerrar pestaña (⌘W)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(tabFill)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
        .help(session.instance.map { "\($0.project) / \($0.zone)" } ?? session.title)
    }

    private var statusColor: Color {
        if let ssh = session.ssh { return ssh.ended ? .gray : .green }
        switch session.rdp?.state {
        case .open?: return .green
        case .connecting?: return .orange
        case .failed?, .portInUse?, .windowsAppMissing?: return .red
        default: return .gray
        }
    }

    private var tabFill: AnyShapeStyle {
        if selected { return AnyShapeStyle(Color.accentColor.opacity(0.22)) }
        if hovering { return AnyShapeStyle(.quaternary) }
        return AnyShapeStyle(Color.clear)
    }
}

/// Contenido de la pestaña activa.
struct SessionContentView: View {
    let model: AppModel
    let session: Session

    var body: some View {
        if let ssh = session.ssh {
            SshSessionView(session: ssh, retryTitle: session.kind == .login ? "Reintentar" : "Reconectar")
        } else if let rdp = session.rdp {
            RdpSessionView(session: rdp) {
                model.pendingCredentials = CredentialsRequest(instance: rdp.instance, connectAfter: false)
            }
        } else {
            ContentUnavailableView(session.title, systemImage: session.kind.symbol)
        }
    }
}

extension SessionKind {
    var symbol: String {
        switch self {
        case .ssh: return "apple.terminal"
        case .rdp: return "pc"
        case .login: return "person.badge.key"
        }
    }
}
