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
    @ViewState private var collapsedGroups: Set<String> = []
    @ViewState private var confirmation: PowerConfirmation?
    @FocusState private var searchFocused: Bool

    private var searching: Bool {
        !model.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.gcloud != nil {
                AccountHeader(model: model)
            }
            searchField
            treeStatus
            List(selection: $selection) {
                ForEach(model.filteredGroups, id: \.group.id) { fg in
                    Section(isExpanded: groupBinding(fg.group.id)) {
                        ForEach(fg.projects, id: \.project.id) { fp in
                            DisclosureGroup(isExpanded: projectBinding(fp)) {
                                projectContent(fp)
                            } label: {
                                ProjectRow(project: fp.project, state: model.projectStates[fp.project.id])
                                    .contextMenu { projectMenu(fp.project, in: fg.group) }
                            }
                        }
                    } header: {
                        Text(fg.group.title)
                    }
                }
            }
            .listStyle(.sidebar)
            .contextMenu(forSelectionType: String.self) { keys in
                vmMenu(instances(keys))
            } primaryAction: { keys in
                connect(instances(keys))
            }
            .overlay { emptyState }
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
                .help("Añadir un proyecto a mano (⌘N)")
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

    @ViewBuilder
    private var treeStatus: some View {
        if model.isLoadingTree {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Cargando proyectos…").foregroundStyle(.secondary)
            }
            .font(.caption)
            .padding(.bottom, 6)
        } else if let error = model.treeError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if searching && model.filteredGroups.isEmpty && !model.groups.isEmpty {
            ContentUnavailableView.search(text: model.searchText)
        } else if model.groups.isEmpty && model.treeLoaded && !model.isLoadingTree {
            ContentUnavailableView {
                Label("Sin proyectos", systemImage: "cloud")
            } description: {
                Text("Tu cuenta no ve ningún proyecto. Puedes añadir uno a mano con ⌘N.")
            } actions: {
                Button("Añadir proyecto…") { model.showAddProject = true }
            }
        }
    }

    @ViewBuilder
    private func projectContent(_ fp: FilteredProject) -> some View {
        let state = model.projectStates[fp.project.id]
        if let error = state?.error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .selectionDisabled()
        }
        if let vms = fp.instances {
            if vms.isEmpty && !searching {
                Text("Sin VMs")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .selectionDisabled()
            }
            ForEach(vms) { inst in
                VMRow(instance: inst, busy: model.busyInstances.contains(inst.key))
                    .tag(inst.key)
            }
        }
    }

    @ViewBuilder
    private func projectMenu(_ project: CloudProject, in group: ProjectGroup) -> some View {
        Button("Actualizar") { Task { await model.reload(project: project.id) } }
        if group.kind == .manual {
            Divider()
            Button("Quitar proyecto", role: .destructive) { model.removeProject(project.id) }
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Buscar organización, proyecto o VM", text: $model.searchText)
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

    private func groupBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { searching || !collapsedGroups.contains(id) },
                set: { open in
                    guard !searching else { return }
                    if open { collapsedGroups.remove(id) } else { collapsedGroups.insert(id) }
                })
    }

    /// Mientras se busca, los proyectos con VMs coincidentes se ven abiertos.
    private func projectBinding(_ fp: FilteredProject) -> Binding<Bool> {
        let id = fp.project.id
        return Binding(get: { (searching && fp.vmMatch) || model.expandedProjects.contains(id) },
                       set: { open in
                           // Abierto a la fuerza por la búsqueda: no se toca lo guardado.
                           guard !(searching && fp.vmMatch) else { return }
                           model.markExpanded(id, open)
                           if open { Task { await model.loadIfNeeded(id) } }
                       })
    }

    private var confirmationBinding: Binding<Bool> {
        Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } })
    }
}
