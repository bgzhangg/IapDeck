import IAPDeckCore
import SwiftUI

struct SessionTabsView: View {
    @Bindable var model: AppModel

    var body: some View {
        if model.sessions.isEmpty {
            QuickConnectView(model: model)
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
        if let mosaic = session.mosaic { return mosaic.connectedCount == 0 ? .gray : .green }
        if let serial = session.serial { return serial.error == nil ? .green : .red }
        switch session.tunnel?.state {
        case .open?: return .green
        case .connecting?: return .orange
        case .failed?: return .red
        case .closed?: return .gray
        case nil: break
        }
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
            } editOptions: {
                model.toolSheet = .rdpOptions(rdp.instance)
            }
        } else if let tunnel = session.tunnel {
            TunnelSessionView(session: tunnel)
        } else if let serial = session.serial {
            SerialSessionView(session: serial)
        } else if let mosaic = session.mosaic {
            MosaicSessionView(session: mosaic)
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
        case .tunnel: return "arrow.left.arrow.right"
        case .serial: return "text.alignleft"
        case .mosaic: return "square.grid.2x2"
        }
    }
}
