import IAPDeckCore
import SwiftUI

private struct PowerConfirmation: Identifiable {
    let action: InstanceAction
    let instances: [Instance]
    var id: String { action.rawValue + instances.map(\.key).joined() }

    var title: String {
        let names = instances.map(\.name).joined(separator: ", ")
        return action == .stop ? "¿Apagar \(names)?" : "¿Reiniciar \(names)?"
    }
}

struct SidebarView: View {
    @Bindable var model: AppModel
    @ViewState private var selection: Set<String> = []
    @ViewState private var collapsed: Set<String> = []
    @ViewState private var confirmation: PowerConfirmation?
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchField
            List(selection: $selection) {
                ForEach(model.projects) { project in
                    Section(isExpanded: expandedBinding(project.id)) {
                        if let error = project.error {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .selectionDisabled()
                        }
                        ForEach(model.filtered(project)) { inst in
                            VMRow(instance: inst, busy: model.busyInstances.contains(inst.key))
                                .tag(inst.key)
                        }
                    } header: {
                        projectHeader(project)
                    }
                }
            }
            .listStyle(.sidebar)
            .contextMenu(forSelectionType: String.self) { keys in
                vmMenu(instances(keys))
            } primaryAction: { keys in
                connect(instances(keys))
            }
            .overlay {
                if model.projects.isEmpty {
                    ContentUnavailableView {
                        Label("Sin proyectos", systemImage: "cloud")
                    } description: {
                        Text("Añade un proyecto de Google Cloud con ⌘N.")
                    } actions: {
                        Button("Añadir proyecto…") { model.showAddProject = true }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button { Task { await model.reloadAll() } } label: {
                    Label("Actualizar", systemImage: "arrow.clockwise")
                }
                .help("Actualizar (⌘R)")
                Button { model.showAddProject = true } label: {
                    Label("Añadir proyecto", systemImage: "plus")
                }
                .help("Añadir proyecto (⌘N)")
            }
        }
        .onChange(of: model.searchFocusRequest) { searchFocused = true }
        .confirmationDialog(confirmation?.title ?? "", isPresented: confirmationBinding, presenting: confirmation) { c in
            Button(c.action == .stop ? "Apagar" : "Reiniciar", role: .destructive) {
                for inst in c.instances { Task { await model.powerAction(c.action, on: inst) } }
            }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Buscar (nombre, IP o zona)", text: $model.searchText)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onExitCommand { model.searchText = ""; searchFocused = false }
            if !model.searchText.isEmpty {
                Button { model.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(7)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func projectHeader(_ project: ProjectState) -> some View {
        HStack(spacing: 6) {
            Text(project.id)
            if project.error != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help(project.error ?? "")
            }
            Spacer()
            if project.isLoading {
                ProgressView().controlSize(.mini)
            }
        }
        .contextMenu {
            Button("Actualizar") { Task { await model.reload(project: project.id) } }
            Divider()
            Button("Quitar proyecto", role: .destructive) { model.removeProject(project.id) }
        }
    }

    @ViewBuilder
    private func vmMenu(_ insts: [Instance]) -> some View {
        if !insts.isEmpty {
            Button("Conectar") { connect(insts) }
            Divider()
            Button("Encender") { for i in insts { Task { await model.powerAction(.start, on: i) } } }
            Button("Apagar…") { confirmation = PowerConfirmation(action: .stop, instances: insts) }
            Button("Reiniciar…") { confirmation = PowerConfirmation(action: .reset, instances: insts) }
            if insts.count == 1, let inst = insts.first, inst.isWindows {
                Divider()
                Button("Cambiar credenciales…") {
                    model.pendingCredentials = CredentialsRequest(instance: inst, connectAfter: false)
                }
            }
        }
    }

    private func instances(_ keys: Set<String>) -> [Instance] {
        keys.compactMap(model.instance(forKey:)).sorted { $0.name < $1.name }
    }

    private func connect(_ insts: [Instance]) {
        Task { for inst in insts { await model.connect(inst) } }
    }

    private func expandedBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { !collapsed.contains(id) },
                set: { if $0 { collapsed.remove(id) } else { collapsed.insert(id) } })
    }

    private var confirmationBinding: Binding<Bool> {
        Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } })
    }
}
