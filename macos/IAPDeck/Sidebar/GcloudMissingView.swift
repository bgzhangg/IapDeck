import SwiftUI

struct GcloudMissingView: View {
    let model: AppModel
    @ViewState private var path = ""

    var body: some View {
        if model.isLocatingGcloud {
            ProgressView("Buscando gcloud…")
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Label("No se encuentra Google Cloud CLI", systemImage: "exclamationmark.triangle")
                    .font(.title2.weight(.semibold))
                Text("IAP Deck usa `gcloud` para listar las VMs y abrir los túneles. Instálalo con Homebrew y vuelve a intentarlo:")
                Text("brew install --cask gcloud-cli")
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .padding(8)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                Text("Después podrás iniciar sesión en Google Cloud desde IAP Deck.")
                Divider()
                Text("Si ya está instalado en otro sitio, indica la ruta:")
                HStack {
                    TextField("/ruta/a/google-cloud-sdk/bin/gcloud", text: $path)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(retry)
                    Button("Usar esta ruta", action: retry)
                }
                Button("Buscar de nuevo") { Task { await model.locateGcloud() } }
            }
            .frame(maxWidth: 520)
            .padding(32)
            .onAppear { path = model.config.gcloudPath ?? "" }
        }
    }

    private func retry() {
        Task { await model.setGcloudPath(path) }
    }
}
