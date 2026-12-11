import IAPDeckCore
import SwiftUI

/// Explorador para añadir proyectos a la barra lateral: todas las organizaciones y proyectos
/// que ve la cuenta, con buscador, y un campo para escribir un ID que la cuenta no lista.
struct AddProjectSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var query = ""
    @ViewState private var chosen: Set<String> = []
    @ViewState private var manualID = ""

    private var shown: [FilteredGroup] {
        filterGroups(model.allGroups, instances: [:], query: query)
    }

    private var trimmedManual: String { manualID.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var toAdd: [String] {
        var ids = chosen
        if !trimmedManual.isEmpty && !model.isAdded(trimmedManual) { ids.insert(trimmedManual) }
        return ids.sorted()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Añadir proyectos").font(.headline)
                Spacer()
                if model.isLoadingTree { ProgressView().controlSize(.small) }
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Buscar organización o proyecto", text: $query)
                    .textFieldStyle(.plain)
            }
            .padding(7)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 7))

            List {
                ForEach(shown, id: \.group.id) { fg in
                    Section(fg.group.title) {
                        ForEach(fg.projects, id: \.project.id) { fp in
                            projectRow(fp.project)
                        }
                    }
                }
            }
            .listStyle(.inset)
            .frame(minHeight: 300)
            .overlay { emptyState }

            if let error = model.treeError ?? model.authProblem {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("Otro proyecto por ID:")
                TextField("mi-proyecto-123", text: $manualID)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
            }
            .help("Para proyectos que tu cuenta no lista, p. ej. si solo tienes permisos de Compute")
            if !trimmedManual.isEmpty && model.isAdded(trimmedManual) {
                Text("\(trimmedManual) ya está en la barra lateral.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text(toAdd.isEmpty ? "" : (toAdd.count == 1 ? "1 proyecto" : "\(toAdd.count) proyectos"))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Añadir", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(toAdd.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520, height: 560)
        .task {
            if model.allGroups.isEmpty && !model.isLoadingTree { await model.reloadTree() }
        }
    }

    private func projectRow(_ project: CloudProject) -> some View {
        let added = model.isAdded(project.id)
        let selected = added || chosen.contains(project.id)
        return Button {
            if chosen.contains(project.id) { chosen.remove(project.id) } else { chosen.insert(project.id) }
        } label: {
            HStack(spacing: 8) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
            Text(project.name).lineLimit(1)
            if project.name != project.id {
                Text(project.id).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if added {
                Text("Añadido").font(.caption).foregroundStyle(.secondary)
            }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(added)
        .opacity(added ? 0.6 : 1)
        .accessibilityValue(selected ? "Seleccionado" : "")
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.allGroups.isEmpty {
            if model.isLoadingTree {
                ProgressView("Cargando organizaciones y proyectos…")
            } else if model.treeError != nil || model.authProblem != nil {
                ContentUnavailableView {
                    Label("No se pudieron cargar los proyectos", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(model.treeError ?? model.authProblem ?? "")
                } actions: {
                    Button("Reintentar") { Task { await model.reloadTree() } }
                    if model.authProblem != nil {
                        Button("Iniciar sesión") {
                            dismiss()
                            model.openLogin(account: model.account)
                        }
                    }
                }
            } else {
                ContentUnavailableView("Sin proyectos", systemImage: "cloud",
                                       description: Text("Tu cuenta no ve ningún proyecto. Puedes escribir su ID abajo."))
            }
        } else if shown.isEmpty {
            ContentUnavailableView.search(text: query)
        }
    }

    private func add() {
        let ids = toAdd
        guard !ids.isEmpty else { return }
        dismiss()
        Task { await model.addProjects(ids) }
    }
}
