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
                favoritesSection
                ForEach(model.filteredGroups, id: \.group.id) { fg in
                    Section {
                        if isExpanded(fg.group.id) {
                            ForEach(fg.projects, id: \.project.id) { fp in
                                DisclosureGroup(isExpanded: projectBinding(fp)) {
                                    projectContent(fp)
                                } label: {
                                    ProjectRow(project: fp.project, state: model.projectStates[fp.project.id])
                                        .contextMenu { projectMenu(fp.project, in: fg.group) }
                                }
                            }
                        }
                    } header: {
                        GroupHeader(title: fg.group.title, count: fg.projects.count,
                                    collapsed: !isExpanded(fg.group.id),
                                    toggle: { toggleGroup(fg.group.id) })
                            .contextMenu { groupMenu }
                    }
                    .collapsible(false)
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
                .help("Añadir proyectos (⌘N)")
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

    private static let favoriteTagPrefix = "fav:"

    @ViewBuilder
    private var favoritesSection: some View {
        let id = AppModel.favoritesGroupID
        let shown = model.filteredFavorites
        if !model.favorites.isEmpty && (!searching || !shown.isEmpty) {
            Section {
                if isExpanded(id) {
                    ForEach(shown) { entry in
                        if let inst = entry.instance {
                            VMRow(instance: inst, busy: model.busyInstances.contains(inst.key), showProject: true)
                                .tag(Self.favoriteTagPrefix + inst.key)
                        } else {
                            MissingFavoriteRow(entry: entry)
                                .selectionDisabled()
                                .contextMenu {
                                    Button("Quitar de favoritos") { model.removeFavorites(keys: [entry.key]) }
                                }
                        }
                    }
                }
            } header: {
                GroupHeader(title: "Favoritos", systemImage: "star.fill", count: model.favorites.count,
                            collapsed: !isExpanded(id), toggle: { toggleGroup(id) })
                    .contextMenu { groupMenu }
            }
            .collapsible(false)
        }
    }

    @ViewBuilder
    private var groupMenu: some View {
        Button("Plegar todas las organizaciones") { model.setAllGroupsCollapsed(true) }
        Button("Desplegar todas las organizaciones") { model.setAllGroupsCollapsed(false) }
    }

    /// Mientras se busca, todos los grupos se ven abiertos.
    private func isExpanded(_ groupID: String) -> Bool {
        searching || !model.isGroupCollapsed(groupID)
    }

    private func toggleGroup(_ groupID: String) {
        guard !searching else { return }
        model.setGroupCollapsed(groupID, !model.isGroupCollapsed(groupID))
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
        if searching && model.filteredGroups.isEmpty && model.filteredFavorites.isEmpty
            && !(model.groups.isEmpty && model.favorites.isEmpty) {
            ContentUnavailableView.search(text: model.searchText)
        } else if model.groups.isEmpty && !searching {
            ContentUnavailableView {
                Label("Sin proyectos", systemImage: "cloud")
            } description: {
                Text("Elige los proyectos de tus organizaciones que quieres tener a mano (⌘N).")
            } actions: {
                Button("Añadir proyectos…") { model.showAddProject = true }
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
                .lineLimit(4)
                .help(error)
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
                VMRow(instance: inst, busy: model.busyInstances.contains(inst.key),
                      favorite: model.isFavorite(inst.key))
                    .tag(inst.key)
            }
        }
    }

    @ViewBuilder
    private func projectMenu(_ project: CloudProject, in group: ProjectGroup) -> some View {
        Button("Actualizar") { Task { await model.reload(project: project.id) } }
        Divider()
        Button("Quitar de la barra lateral") { model.removeProject(project.id) }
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
            Divider()
            if insts.allSatisfy({ model.isFavorite($0.key) }) {
                Button("Quitar de favoritos") { model.setFavorite(insts, false) }
            } else {
                Button("Añadir a favoritos") { model.setFavorite(insts, true) }
            }
            if insts.count == 1, let inst = insts.first, inst.isWindows {
                Divider()
                Button("Cambiar credenciales…") {
                    model.pendingCredentials = CredentialsRequest(instance: inst, connectAfter: false)
                }
            }
        }
    }

    private func instances(_ keys: Set<String>) -> [Instance] {
        // Las filas de Favoritos llevan otra etiqueta para no chocar con la misma VM en su proyecto.
        let plain = Set(keys.map { $0.hasPrefix(Self.favoriteTagPrefix) ? String($0.dropFirst(Self.favoriteTagPrefix.count)) : $0 })
        return plain.compactMap(model.instance(forKey:)).sorted { $0.name < $1.name }
    }

    private func connect(_ insts: [Instance]) {
        Task { for inst in insts { await model.connect(inst) } }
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

/// Favorita que no se puede mostrar como VM: su nombre, proyecto y el motivo.
private struct MissingFavoriteRow: View {
    let entry: FavoriteEntry

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: entry.note == "Cargando…" ? "hourglass" : "exclamationmark.triangle")
                .foregroundStyle(.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name).lineLimit(1)
                Text([entry.project, entry.note].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .opacity(0.6)
        .help(entry.note.map { "\(entry.key)\n\($0)\nClic derecho para quitarla de favoritos." } ?? entry.key)
    }
}
