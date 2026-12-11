import IAPDeckCore
import SwiftUI

struct CredentialsSheet: View {
    let model: AppModel
    let request: CredentialsRequest
    @Environment(\.dismiss) private var dismiss
    @ViewState private var username = ""
    @ViewState private var domain = ""
    @ViewState private var password = ""
    @ViewState private var savePassword = true
    @ViewState private var hasStored = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Credenciales de \(request.instance.name)").font(.headline)
            Text("Todo es opcional: lo que dejes vacío lo pedirá Windows App.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Form {
                TextField("Usuario", text: $username)
                TextField("Dominio", text: $domain, prompt: Text("Opcional"))
                SecureField("Contraseña", text: $password,
                            prompt: Text(hasStored ? "Guardada (déjala vacía para conservarla)" : "Opcional"))
                Toggle("Guardar contraseña en el Llavero", isOn: $savePassword)
            }
            .frame(width: 380)
            if hasStored {
                Button("Olvidar la contraseña guardada", role: .destructive) {
                    model.forgetPassword(for: request.instance)
                    hasStored = false
                }
                .buttonStyle(.link)
            }
            Text("IAP Deck copia la contraseña al portapapeles al abrir la sesión; pégala con ⌘V en Windows App.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) {
                    model.pendingCredentials = nil
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button(request.connectAfter ? "Conectar" : "Guardar") {
                    model.saveCredentials(for: request,
                                          user: .init(username: username.trimmingCharacters(in: .whitespaces),
                                                      domain: domain.trimmingCharacters(in: .whitespaces)),
                                          password: password, savePassword: savePassword)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 420, alignment: .leading)
        .padding(20)
        .onAppear {
            let user = model.config.rdpUser(request.instance.key)
            username = user.username
            domain = user.domain
            hasStored = model.hasStoredPassword(request.instance)
        }
    }
}
