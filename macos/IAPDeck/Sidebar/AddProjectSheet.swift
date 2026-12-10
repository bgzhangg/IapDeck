import SwiftUI

struct AddProjectSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var projectID = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Añadir proyecto").font(.headline)
            TextField("ID del proyecto (p. ej. mi-proyecto-123)", text: $projectID)
                .textFieldStyle(.roundedBorder)
                .frame(width: 340)
                .onSubmit(add)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Añadir", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(projectID.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
    }

    private func add() {
        let id = projectID
        guard !id.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        dismiss()
        Task { await model.addProject(id) }
    }
}
