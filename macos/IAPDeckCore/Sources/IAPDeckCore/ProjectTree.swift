import Foundation

/// Sube por las carpetas hasta su organización. `parentOf` devuelve nil si no se puede describir.
/// Cada carpeta se describe una sola vez; las que no llegan a una organización (sin acceso,
/// ciclo o más de 20 niveles) no aparecen en el resultado.
public func resolveFolderOrganizations(_ folders: Set<String>,
                                       parentOf: (String) async -> ResourceRef?) async -> [String: String] {
    var parents: [String: ResourceRef?] = [:]
    var result: [String: String] = [:]
    for start in folders.sorted() {
        var current = start
        var seen: Set<String> = []
        while seen.count <= 20, !seen.contains(current) {
            seen.insert(current)
            let parent: ResourceRef?
            if let cached = parents[current] {
                parent = cached
            } else {
                parent = await parentOf(current)
                parents[current] = .some(parent)
            }
            guard let parent else { break }
            if parent.kind == .organization {
                result[start] = parent.id
                break
            }
            current = parent.id
        }
    }
    return result
}

/// Un grupo de la barra lateral: una organización, los proyectos añadidos a mano, etc.
public struct ProjectGroup: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable { case manual, organization, noAccessFolders, noOrganization }
    public let id: String
    public let title: String
    public let kind: Kind
    public let projects: [CloudProject]

    public init(id: String, title: String, kind: Kind, projects: [CloudProject]) {
        self.id = id
        self.title = title
        self.kind = kind
        self.projects = projects
    }
}

private func sortedProjects(_ projects: [CloudProject]) -> [CloudProject] {
    projects.sorted {
        let c = $0.name.localizedStandardCompare($1.name)
        return c == .orderedSame ? $0.id < $1.id : c == .orderedAscending
    }
}

/// Agrupa los proyectos por organización (las carpetas se resuelven con `folderOrganizations`).
public func buildProjectGroups(projects: [CloudProject], organizations: [Organization],
                               folderOrganizations: [String: String], manual: [String]) -> [ProjectGroup] {
    let names = Dictionary(organizations.map { ($0.id, $0.displayName) }, uniquingKeysWith: { a, _ in a })
    var byOrg: [String: [CloudProject]] = [:]
    var noOrg: [CloudProject] = []
    var noAccess: [CloudProject] = []
    for p in projects {
        switch p.parent?.kind {
        case .organization?: byOrg[p.parent!.id, default: []].append(p)
        case .folder?:
            if let o = folderOrganizations[p.parent!.id] { byOrg[o, default: []].append(p) } else { noAccess.append(p) }
        case nil: noOrg.append(p)
        }
    }
    var groups: [ProjectGroup] = []
    let orgGroups = byOrg.map { id, ps in
        ProjectGroup(id: "org:\(id)", title: names[id] ?? "Organización \(id)", kind: .organization,
                     projects: sortedProjects(ps))
    }.sorted {
        let c = $0.title.localizedStandardCompare($1.title)
        return c == .orderedSame ? $0.id < $1.id : c == .orderedAscending
    }
    groups += orgGroups
    if !noOrg.isEmpty {
        groups.append(ProjectGroup(id: "no-org", title: "Sin organización", kind: .noOrganization,
                                   projects: sortedProjects(noOrg)))
    }
    if !noAccess.isEmpty {
        groups.append(ProjectGroup(id: "no-access", title: "Carpetas sin acceso", kind: .noAccessFolders,
                                   projects: sortedProjects(noAccess)))
    }
    // Proyectos añadidos que la cuenta no lista (p. ej. solo con permisos de Compute).
    let listed = Set(projects.map(\.id))
    var seenManual: Set<String> = []
    let manualOnly = manual.filter { !listed.contains($0) && seenManual.insert($0).inserted }
    if !manualOnly.isEmpty {
        groups.append(ProjectGroup(id: "manual", title: "Otros proyectos", kind: .manual,
                                   projects: manualOnly.map { CloudProject(id: $0, name: $0, parent: nil) }))
    }
    return groups
}

/// Grupos de la barra lateral: solo los proyectos añadidos, cada uno en su organización.
public func buildSidebarGroups(projects: [CloudProject], organizations: [Organization],
                               folderOrganizations: [String: String], added: [String]) -> [ProjectGroup] {
    let wanted = Set(added)
    return buildProjectGroups(projects: projects.filter { wanted.contains($0.id) },
                              organizations: organizations, folderOrganizations: folderOrganizations,
                              manual: added)
}

public struct FilteredProject: Equatable, Sendable {
    public let project: CloudProject
    /// VMs a mostrar; nil si el proyecto no se ha cargado.
    public let instances: [Instance]?
    /// Se muestra solo porque coinciden algunas de sus VMs.
    public let vmMatch: Bool
}

public struct FilteredGroup: Equatable, Sendable {
    public let group: ProjectGroup
    public let projects: [FilteredProject]
}

private func matches(_ text: String, _ query: String) -> Bool {
    text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
}

/// VMs que coinciden con el buscador (nombre, IP, zona o proyecto).
public func filterInstances(_ instances: [Instance], query: String) -> [Instance] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return instances }
    return instances.filter {
        matches($0.name, q) || matches($0.internalIP ?? "", q) || matches($0.zone, q) || matches($0.project, q)
    }
}

/// Filtra el árbol con el texto del buscador (organización, proyecto o VM cargada).
public func filterGroups(_ groups: [ProjectGroup], instances: [String: [Instance]],
                         query: String) -> [FilteredGroup] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    func has(_ s: String) -> Bool { matches(s, q) }
    return groups.compactMap { group in
        let all = group.projects.map { FilteredProject(project: $0, instances: instances[$0.id], vmMatch: false) }
        if q.isEmpty || has(group.title) { return FilteredGroup(group: group, projects: all) }
        let shown = all.compactMap { fp -> FilteredProject? in
            if has(fp.project.name) || has(fp.project.id) { return fp }
            guard let vms = fp.instances else { return nil }
            let matches = vms.filter { has($0.name) || has($0.internalIP ?? "") || has($0.zone) }
            return matches.isEmpty ? nil : FilteredProject(project: fp.project, instances: matches, vmMatch: true)
        }
        return shown.isEmpty ? nil : FilteredGroup(group: group, projects: shown)
    }
}
