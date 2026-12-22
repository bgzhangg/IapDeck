import IAPDeckCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 420)
        } detail: {
            if model.gcloud == nil {
                GcloudMissingView(model: model)
            } else {
                SessionTabsView(model: model)
                    .overlay(alignment: .bottomTrailing) { NoticesView(model: model) }
            }
        }
        .frame(minWidth: 800, minHeight: 480)
        .sheet(isPresented: $model.showAddProject) {
            AddProjectSheet(model: model)
        }
        .sheet(item: $model.pendingCredentials) { request in
            CredentialsSheet(model: model, request: request)
        }
        .sheet(item: $model.toolSheet) { sheet in
            ToolSheetView(model: model, sheet: sheet)
        }
        .alert(startTitle, isPresented: startBinding, presenting: model.pendingStart) { inst in
            Button("Encender y conectar") { Task { await model.startAndConnect(inst) } }
            Button("Cancelar", role: .cancel) { model.pendingStart = nil }
        } message: { _ in
            Text("¿Encenderla y conectar?")
        }
        .alert("IAP Deck", isPresented: alertBinding) {
            Button("Aceptar", role: .cancel) { model.alertMessage = nil }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }

    private var startTitle: String {
        "\(model.pendingStart?.name ?? "La VM") está apagada"
    }

    private var startBinding: Binding<Bool> {
        Binding(get: { model.pendingStart != nil }, set: { if !$0 { model.pendingStart = nil } })
    }

    private var alertBinding: Binding<Bool> {
        Binding(get: { model.alertMessage != nil }, set: { if !$0 { model.alertMessage = nil } })
    }
}
