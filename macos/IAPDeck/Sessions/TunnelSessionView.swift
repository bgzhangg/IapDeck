import AppKit
import IAPDeckCore
import SwiftUI

struct TunnelSessionView: View {
    let session: TunnelSession

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: SessionKind.tunnel.symbol)
                    .font(.system(size: 30))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(session.instance.name):\(String(session.remotePort))").font(.title2.weight(.semibold))
                    Text("\(session.instance.project) · \(session.instance.zone)").foregroundStyle(.secondary)
                }
            }
            status
            HStack {
                if let address = session.address {
                    Button("Copiar dirección") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(address, forType: .string)
                    }
                }
                switch session.state {
                case .connecting, .open:
                    Button("Cerrar túnel") { session.stop() }
                case .failed, .closed:
                    Button("Abrir túnel") { Task { await session.start() } }
                        .keyboardShortcut(.defaultAction)
                }
            }
            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var status: some View {
        switch session.state {
        case .connecting:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Abriendo el túnel IAP…")
            }
        case .open:
            VStack(alignment: .leading, spacing: 6) {
                Label("Túnel abierto en \(session.address ?? "")", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .textSelection(.enabled)
                Text("Conecta tus herramientas a esa dirección. El túnel sigue abierto mientras lo esté la pestaña.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Label("El túnel no está abierto", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(message).font(.callout).textSelection(.enabled)
            }
        case .closed:
            Label("Túnel cerrado", systemImage: "circle.slash").foregroundStyle(.secondary)
        }
    }
}
