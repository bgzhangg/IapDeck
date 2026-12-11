import Foundation

/// Organización o carpeta de Google Cloud («organizations/123», «folders/456»).
public struct ResourceRef: Equatable, Hashable, Sendable {
    public enum Kind: Sendable { case organization, folder }
    public let kind: Kind
    public let id: String

    public init(kind: Kind, id: String) {
        self.kind = kind
        self.id = id
    }

    public static func parse(_ s: String) -> ResourceRef? {
        let parts = s.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[1].isEmpty else { return nil }
        switch parts[0] {
        case "organizations": return ResourceRef(kind: .organization, id: String(parts[1]))
        case "folders": return ResourceRef(kind: .folder, id: String(parts[1]))
        default: return nil
        }
    }
}

/// Proyecto de `gcloud projects list`.
public struct CloudProject: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let parent: ResourceRef?

    public init(id: String, name: String, parent: ResourceRef?) {
        self.id = id
        self.name = name
        self.parent = parent
    }
}

public struct Organization: Equatable, Sendable {
    public let id: String
    public let displayName: String

    public init(id: String, displayName: String) {
        self.id = id
        self.displayName = displayName
    }
}

public enum CloudParseError: Error {
    case unexpectedFormat
}

private func jsonList(_ json: Data) throws -> [[String: Any]] {
    guard let items = try JSONSerialization.jsonObject(with: json) as? [[String: Any]] else {
        throw CloudParseError.unexpectedFormat
    }
    return items
}

/// Convierte `gcloud projects list --format json`. Solo proyectos activos.
public func parseProjects(json: Data) throws -> [CloudProject] {
    try jsonList(json).compactMap { item in
        guard let id = item["projectId"] as? String, !id.isEmpty else { return nil }
        let state = item["lifecycleState"] as? String ?? "ACTIVE"
        guard state == "ACTIVE" else { return nil }
        var parent: ResourceRef?
        if let p = item["parent"] as? [String: Any], let pid = p["id"] as? String, !pid.isEmpty {
            switch p["type"] as? String {
            case "organization": parent = ResourceRef(kind: .organization, id: pid)
            case "folder": parent = ResourceRef(kind: .folder, id: pid)
            default: parent = nil
            }
        }
        let name = (item["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
        return CloudProject(id: id, name: name, parent: parent)
    }
}

/// Convierte `gcloud organizations list --format json`.
public func parseOrganizations(json: Data) throws -> [Organization] {
    try jsonList(json).compactMap { item in
        guard let ref = (item["name"] as? String).flatMap(ResourceRef.parse),
              ref.kind == .organization else { return nil }
        let display = (item["displayName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? ref.id
        return Organization(id: ref.id, displayName: display)
    }
}

/// Padre de una carpeta, de `gcloud resource-manager folders describe ID --format json`.
public func parseFolderParent(json: Data) throws -> ResourceRef? {
    guard let item = try JSONSerialization.jsonObject(with: json) as? [String: Any] else {
        throw CloudParseError.unexpectedFormat
    }
    return (item["parent"] as? String).flatMap(ResourceRef.parse)
}
