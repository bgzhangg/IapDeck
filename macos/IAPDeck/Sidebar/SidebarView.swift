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
    @ViewState private var groupToDelete: VMGroup?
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
                ForEach(model.filteredVMGroups) { vmGroupSection($0) }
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
                vmMenu(instances(keys), keys: keys)
            } primaryAction: { keys in
                connect(instances(keys))
            }
            .overlay { emptyState }
        }
        .confirmationDialog("¿Eliminar el grupo «\(groupToDelete?.name ?? "")»?", isPresented: deleteGroupBinding,
                            presenting: groupToDelete) { group in
            Button("Eliminar grupo", role: .destructive) { model.deleteGroup(group) }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Las VMs no se tocan; solo se quita la agrupación.")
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

    /// Las filas de Favoritos y de los grupos llevan «sección␟clave», para no chocar con la
    /// misma VM en su proyecto ni en otro grupo.
    private static let tagSeparator: Character = "\u{1F}"
    private static func tag(_ section: String, _ key: String) -> String { section + String(tagSeparator) + key }
    private static func key(ofTag tag: String) -> String {
        tag.split(separator: tagSeparator).last.map(String.init) ?? tag
    }

    @ViewBuilder
    private var favoritesSection: some View {
        let id = AppModel.favoritesGroupID
        let shown = model.filteredFavorites
        if !model.favorites.isEmpty && (!searching || !shown.isEmpty) {
            Section {
                if isExpanded(id) {
                    ForEach(shown) { entry in
                        entryRow(entry, section: id, showStar: false, removeTitle: "Quitar de favoritos") {
                            model.removeFavorites(keys: [entry.key])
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

    /// Fila de una VM de Favoritos o de un grupo; si no se puede mostrar, su motivo y cómo quitarla.
    @ViewBuilder
    private func entryRow(_ entry: FavoriteEntry, section: String, showStar: Bool, removeTitle: String,
                          remove: @escaping () -> Void) -> some View {
        if let inst = entry.instance {
            VMRow(instance: inst, busy: model.busyInstances.contains(inst.key),
                  favorite: showStar && model.isFavorite(inst.key), showProject: true)
                .tag(Self.tag(section, inst.key))
        } else {
            MissingFavoriteRow(entry: entry)
                .selectionDisabled()
                .contextMenu { Button(removeTitle, action: remove) }
        }
    }

    private func vmGroupSection(_ shown: FilteredVMGroup) -> some View {
        let group = shown.group
        return Section {
            if isExpanded(group.id) {
                ForEach(shown.entries) { entry in
                    entryRow(entry, section: group.id, showStar: true, removeTitle: "Quitar del grupo «\(group.name)»") {
                        model.removeFromGroup(group.name, keys: [entry.key])
                    }
                }
            }
        } header: {
            GroupHeader(title: group.name, systemImage: "folder.fill", count: group.keys.count,
                        collapsed: !isExpanded(group.id), toggle: { toggleGroup(group.id) }) {
                Button { Task { await model.connectGroup(group) } } label: { Image(systemName: "play.fill") }
                    .help("Conectar a todas las VMs encendidas")
                    .accessibilityLabel("Conectar a todas las de \(group.name)")
                Button { model.openMosaic(group) } label: { Image(systemName: "square.grid.2x2") }
                    .help("Abrir las VMs Linux en mosaico")
                    .accessibilityLabel("Abrir \(group.name) en mosaico")
            }
            .buttonStyle(.plain)
            // La lista une la cabecera en un solo elemento: VoiceOver llega a los botones por aquí.
            .accessibilityAction(named: "Conectar a todas") { Task { await model.connectGroup(group) } }
            .accessibilityAction(named: "Abrir en mosaico") { model.openMosaic(group) }
            .contextMenu {
                Button("Conectar a todas") { Task { await model.connectGroup(group) } }
                Button("Abrir en mosaico") { model.openMosaic(group) }
                Divider()
                Button("Eliminar grupo…") { groupToDelete = group }
            }
        }
        .collapsible(false)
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
        if searching && model.filteredGroups.isEmpty && model.filteredFavorites.isEmpty && model.filteredVMGroups.isEmpty
            && !(model.groups.isEmpty && model.favorites.isEmpty && model.vmGroups.isEmpty) {
            ContentUnavailableView.search(text: model.searchText)
        } else if model.groups.isEmpty && model.favorites.isEmpty && model.vmGroups.isEmpty && !searching {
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
    private func vmMenu(_ insts: [Instance], keys: Set<String>) -> some View {
        if !insts.isEmpty {
            Button("Conectar") { connect(insts) }
            if insts.filter({ !$0.isWindows }).count > 1 {
                Button("Abrir en mosaico") { model.openMosaic(title: "\(insts.count) VMs", insts) }
            }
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
            Menu("Añadir a un grupo") {
                ForEach(model.vmGroups) { group in
                    Button(group.name) { model.addToGroup(group.name, insts) }
                        .disabled(insts.allSatisfy { group.keys.contains($0.key) })
                }
                if !model.vmGroups.isEmpty { Divider() }
                Button("Grupo nuevo…") { model.toolSheet = .newGroup(insts) }
            }
            if let group = groupOfRows(keys) {
                Button("Quitar del grupo «\(group.name)»") { model.removeFromGroup(group.name, keys: insts.map(\.key)) }
            }
            if insts.count == 1, let inst = insts.first {
                Divider()
                toolMenu(inst)
            }
        }
    }

    @ViewBuilder
    private func toolMenu(_ inst: Instance) -> some View {
        if inst.isWindows {
            Button("Opciones de RDP…") { model.toolSheet = .rdpOptions(inst) }
            Button("Cambiar credenciales…") {
                model.pendingCredentials = CredentialsRequest(instance: inst, connectAfter: false)
            }
            Button("Restablecer contraseña…") { model.toolSheet = .resetPassword(inst) }
                .disabled(!inst.isRunning)
        } else {
            Button("Opciones de SSH…") { model.toolSheet = .sshOptions(inst) }
            Button("Subir archivos…") {
                FilePanels.chooseItems(prompt: "Subir") { model.toolSheet = .upload(inst, $0) }
            }
            .disabled(!inst.isRunning)
            Button("Descargar…") { model.toolSheet = .download(inst) }
                .disabled(!inst.isRunning)
        }
        Button("Abrir túnel a un puerto…") { model.toolSheet = .tunnel(inst) }
            .disabled(!inst.isRunning)
        Button("Ver puerto serie") { model.openSerial(inst) }
    }

    /// El grupo al que pertenecen todas las filas seleccionadas, si se eligieron dentro de uno.
    private func groupOfRows(_ tags: Set<String>) -> VMGroup? {
        model.vmGroups.first { group in
            !tags.isEmpty && tags.allSatisfy { $0.hasPrefix(group.id + String(Self.tagSeparator)) }
        }
    }

    private var deleteGroupBinding: Binding<Bool> {
        Binding(get: { groupToDelete != nil }, set: { if !$0 { groupToDelete = nil } })
    }

    private func instances(_ keys: Set<String>) -> [Instance] {
        Set(keys.map(Self.key(ofTag:))).compactMap(model.instance(forKey:)).sorted { $0.name < $1.name }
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
        .help(entry.note.map { "\(entry.key)\n\($0)\nClic derecho para quitarla de aquí." } ?? entry.key)
    }
}
