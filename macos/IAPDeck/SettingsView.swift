import IAPDeckCore
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @ViewState private var gcloudPath = ""
    @ViewState private var fontSize = 13
    @ViewState private var restore = RestoreMode.ask
    @ViewState private var minutes = 2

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
            Section("Sesiones") {
                Picker("Restaurar sesiones al abrir", selection: $restore) {
                    Text("Preguntar").tag(RestoreMode.ask)
                    Text("Siempre").tag(RestoreMode.always)
                    Text("Nunca").tag(RestoreMode.never)
                }
                .onChange(of: restore) { _, new in
                    if new != model.config.restoreSessions { model.setRestoreSessions(new) }
                }
            }
            Section("Lista de VMs") {
                Picker("Actualizar automáticamente", selection: $minutes) {
                    Text("Nunca").tag(0)
                    ForEach(refreshOptions, id: \.self) { Text("Cada \($0) min").tag($0) }
                }
                .onChange(of: minutes) { _, new in
                    if new != model.config.autoRefreshMinutes { model.setAutoRefresh(minutes: new) }
                }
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
            restore = model.config.restoreSessions
            minutes = model.config.autoRefreshMinutes
        }
    }

    /// Los intervalos habituales y el que hubiera en la configuración, si es otro.
    private var refreshOptions: [Int] {
        Set([1, 2, 5, 10, minutes]).filter { $0 > 0 }.sorted()
    }

    private func apply() {
        Task { await model.setGcloudPath(gcloudPath) }
    }
}
