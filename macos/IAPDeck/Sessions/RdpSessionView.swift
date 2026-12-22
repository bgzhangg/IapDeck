import AppKit
import IAPDeckCore
import SwiftUI

struct RdpSessionView: View {
    let session: RdpSession
    let editCredentials: () -> Void
    let editOptions: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: "pc")
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.instance.name).font(.title2.weight(.semibold))
                    Text("\(session.instance.project) · \(session.instance.zone)")
                        .foregroundStyle(.secondary)
                }
            }

            status

            if let notice = session.notice {
                Label(notice, systemImage: "doc.on.clipboard")
                    .font(.callout)
            }

            // En ventanas estrechas los cuatro botones no caben en una fila.
            ViewThatFits(in: .horizontal) {
                HStack { windowsAppButtons; tunnelButtons }
                VStack(alignment: .leading) {
                    HStack { windowsAppButtons }
                    HStack { tunnelButtons }
                }
            }

            HStack(spacing: 16) {
                Button("Cambiar credenciales…", action: editCredentials)
                Button("Opciones de RDP…", action: editOptions)
            }
            .buttonStyle(.link)

            Spacer()

            Text("Windows App no avisa cuando cierras su ventana: el túnel sigue abierto hasta que pulses Desconectar o cierres esta pestaña.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var windowsAppButtons: some View {
        Button("Abrir de nuevo en Windows App") { session.openInWindowsApp() }
            .disabled(!(session.state == .open || session.state == .windowsAppMissing))
        Button("Copiar contraseña") { session.copyPassword() }
            .disabled(session.state != .open)
    }

    @ViewBuilder
    private var tunnelButtons: some View {
        Button("Reconectar") { Task { await session.reconnect() } }
            .disabled(session.state == .connecting)
        Button("Desconectar") { session.disconnect() }
            .disabled(session.state == .disconnected)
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
            Label("Túnel abierto en localhost:\(session.port.map(String.init) ?? "?")", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .textSelection(.enabled)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Label("No se pudo abrir el túnel", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(message)
                    .font(.callout)
                    .textSelection(.enabled)
            }
        case .portInUse(let port):
            VStack(alignment: .leading, spacing: 8) {
                Label("El puerto local \(port) de esta VM lo está usando otro programa.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Button("Usar otro puerto solo esta vez") { Task { await session.useOtherPortOnce() } }
            }
        case .disconnected:
            Label("Desconectado", systemImage: "circle.slash")
                .foregroundStyle(.secondary)
        case .windowsAppMissing:
            VStack(alignment: .leading, spacing: 8) {
                Label("Windows App no está instalada.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("El túnel está abierto en localhost:\(session.port.map(String.init) ?? "?"). Instala Windows App y pulsa «Abrir de nuevo en Windows App».")
                    .font(.callout)
                Button("Abrir en la App Store") { NSWorkspace.shared.open(WindowsAppOpener.appStoreURL) }
            }
        }
    }
}
