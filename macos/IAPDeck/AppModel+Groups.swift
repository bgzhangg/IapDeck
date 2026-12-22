import Foundation
import IAPDeckCore

/// Grupo de VMs creado por el usuario («Producción», «Cliente X»…).
public struct VMGroup: Identifiable, Equatable {
    public let name: String
    public let keys: [String]
    /// Id para plegarlo en la barra lateral.
    public var id: String { Self.idPrefix + name }
    static let idPrefix = "vmgroup:"
}

/// Grupo tal como se muestra con el buscador aplicado.
public struct FilteredVMGroup: Identifiable, Equatable {
    public let group: VMGroup
    public let entries: [FavoriteEntry]
    public var id: String { group.id }
}

extension AppModel {
    func syncVMGroups() {
        let all = config.groups
        vmGroups = config.groupNames.map { VMGroup(name: $0, keys: all[$0] ?? []) }
        // Un grupo que ya no existe no debe aparecer plegado si se vuelve a crear.
        let gone = collapsedGroups.filter { id in id.hasPrefix(VMGroup.idPrefix) && !vmGroups.contains { $0.id == id } }
        guard !gone.isEmpty else { return }
        collapsedGroups.subtract(gone)
        saveCollapsedGroups()
    }

    public func addToGroup(_ name: String, _ instances: [Instance]) {
        instances.forEach { config.addToGroup(name, $0.key) }
        saveConfig()
        syncVMGroups()
    }

    public func removeFromGroup(_ name: String, keys: [String]) {
        keys.forEach { config.removeFromGroup(name, $0) }
        saveConfig()
        syncVMGroups()
    }

    public func deleteGroup(_ group: VMGroup) {
        config.deleteGroup(group.name)
        saveConfig()
        syncVMGroups()
    }

    /// Con texto en el buscador, solo los grupos cuyo nombre o alguna VM coincide.
    public var filteredVMGroups: [FilteredVMGroup] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return vmGroups.compactMap { group in
            let all = entries(forKeys: group.keys)
            if q.isEmpty || group.name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                return FilteredVMGroup(group: group, entries: all)
            }
            let shown = filtered(all)
            return shown.isEmpty ? nil : FilteredVMGroup(group: group, entries: shown)
        }
    }

    /// Conecta a todas las VMs encendidas del grupo.
    public func connectGroup(_ group: VMGroup) async {
        await connectAll(group.keys.compactMap(instance(forKey:)), total: group.keys.count,
                         context: "del grupo «\(group.name)»")
    }

    /// Abre en cuadrícula las VMs Linux encendidas del grupo.
    public func openMosaic(_ group: VMGroup) {
        openMosaic(title: group.name, group.keys.compactMap(instance(forKey:)))
    }

    public func openMosaic(title: String, _ instances: [Instance]) {
        let targets = instances.filter { $0.isRunning && !$0.isWindows }
        guard let gcloud, !targets.isEmpty else {
            addNotice("No hay VMs Linux en ejecución para el mosaico.")
            return
        }
        let mosaic = MosaicSession(panes: targets.map {
            .init(instance: $0, ssh: SshSession(instance: $0, gcloud: gcloud, fontSize: config.terminalFontSize,
                                                settings: config.sshSettings($0.key), reportsInput: true))
        })
        let session = Session(instance: nil, kind: .mosaic, title: "Mosaico · \(title)")
        mosaic.onAllEnded = { [weak self, id = session.id] in self?.sessionDropped(id) }
        session.mosaic = mosaic
        show(session)
        mosaic.start()
    }

    /// Conecta a las encendidas y avisa de cuántas de las `total` se quedan fuera.
    private func connectAll(_ instances: [Instance], total: Int, context: String) async {
        let running = instances.filter(\.isRunning)
        for inst in running { await connect(inst) }
        let skipped = total - running.count
        if skipped > 0 {
            addNotice(skipped == 1
                ? "1 VM \(context) no está en ejecución o no se ha cargado."
                : "\(skipped) VMs \(context) no están en ejecución o no se han cargado.")
        }
    }

    // MARK: Restaurar sesiones

    /// Sesiones de la última vez que se ofrecen al abrir (ninguna si se eligió «Nunca»).
    public var restorableSessions: [Instance] {
        config.restoreSessions == .never ? [] : lastSessions
    }

    /// Reabre las sesiones de la última vez que no estén ya abiertas.
    public func restoreSessions() async {
        let open = Set(sessions.compactMap { $0.kind == .ssh || $0.kind == .rdp ? $0.instance?.key : nil })
        let targets = lastSessions.filter { !open.contains($0.key) }.map { instance(forKey: $0.key) ?? $0 }
        await connectAll(targets, total: targets.count, context: "de la última vez")
    }
}
