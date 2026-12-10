import IAPDeckCore
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @ViewState private var gcloudPath = ""
    @ViewState private var fontSize = 13

    var body: some View {
        Form {
            Section("Google Cloud CLI") {
                TextField("Ruta de gcloud", text: $gcloudPath, prompt: Text("Automática"))
                    .onSubmit(apply)
                LabeledContent("En uso") {
                    Text(model.isLocatingGcloud ? "Buscando…" : (model.gcloud?.gcloudPath ?? "No encontrado"))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Button("Aplicar y buscar de nuevo", action: apply)
                    .disabled(model.isLocatingGcloud)
            }
            Section("Terminal") {
                Stepper("Tamaño de letra: \(fontSize) pt", value: $fontSize, in: 9...28)
                    .onChange(of: fontSize) { _, new in model.setTerminalFontSize(new) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .onAppear {
            gcloudPath = model.config.gcloudPath ?? ""
            fontSize = model.config.terminalFontSize
        }
    }

    private func apply() {
        Task { await model.setGcloudPath(gcloudPath) }
    }
}
