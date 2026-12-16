import SwiftUI

/// Cuenta activa de gcloud con su menú, y el aviso de sesión caducada.
struct AccountHeader: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 6) {
            Menu {
                if !model.accounts.isEmpty {
                    Section("Cuentas de gcloud") {
                        ForEach(model.accounts, id: \.self) { account in
                            Button {
                                Task { await model.switchAccount(account) }
                            } label: {
                                if account == model.account {
                                    Label(account, systemImage: "checkmark")
                                } else {
                                    Text(account)
                                }
                            }
                        }
                    }
                }
                Button("Añadir otra cuenta…") { model.openLogin(account: nil) }
                if let account = model.account {
                    Button("Iniciar sesión de nuevo") { model.openLogin(account: account) }
                }
            } label: {
                Label(model.account ?? "Sin cuenta activa", systemImage: "person.crop.circle")
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .menuStyle(.borderlessButton)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help("Cuenta de gcloud")

            if let problem = model.authProblem {
                // Sin .fixedSize(vertical:): dispara la altura mínima de la ventana (ver WindowLayoutTests).
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.yellow)
                        Text(problem)
                            .font(.caption)
                    }
                    Button("Iniciar sesión") { model.openLogin(account: model.account) }
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }
}
