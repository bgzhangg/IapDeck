import Foundation

/// Sistema operativo invitado de una VM.
public enum GuestOS: String, Sendable {
    case windows, linux
}

/// Tipo de estado, para el punto de color de la barra lateral.
public enum StateKind: Sendable {
    case running, transition, stopped
}

private let transitionStates: Set<String> = ["PROVISIONING", "STAGING", "STOPPING", "SUSPENDING", "REPAIRING"]

/// Instancia de Compute Engine (espejo de `iapdeck/model.py`).
public struct Instance: Hashable, Identifiable, Sendable {
    public let project: String
    public let zone: String
    public let name: String
    public let status: String
    public let os: GuestOS
    public let internalIP: String?

    public init(project: String, zone: String, name: String, status: String,
                os: GuestOS, internalIP: String? = nil) {
        self.project = project
        self.zone = zone
        self.name = name
        self.status = status
        self.os = os
        self.internalIP = internalIP
    }

    public var key: String { "\(project)/\(zone)/\(name)" }
    public var id: String { key }
    public var isRunning: Bool { status == "RUNNING" }
    public var isWindows: Bool { os == .windows }

    public var stateKind: StateKind {
        if status == "RUNNING" { return .running }
        return transitionStates.contains(status) ? .transition : .stopped
    }
}

public enum InstanceParseError: Error {
    case notAList
}

private func detectOS(_ item: [String: Any]) -> GuestOS {
    for disk in item["disks"] as? [[String: Any]] ?? [] {
        for lic in disk["licenses"] as? [String] ?? [] where lic.lowercased().contains("windows") {
            return .windows
        }
        for feature in disk["guestOsFeatures"] as? [[String: Any]] ?? [] {
            if String(describing: feature["type"] ?? "").uppercased() == "WINDOWS" {
                return .windows
            }
        }
    }
    return .linux
}

private func internalIP(_ item: [String: Any]) -> String? {
    for nic in item["networkInterfaces"] as? [[String: Any]] ?? [] {
        if let ip = nic["networkIP"] as? String, !ip.isEmpty { return ip }
    }
    return nil
}

/// Convierte la salida de `gcloud compute instances list --format json`.
public func parseInstances(project: String, json: Data) throws -> [Instance] {
    guard let items = try JSONSerialization.jsonObject(with: json) as? [[String: Any]] else {
        throw InstanceParseError.notAList
    }
    let result = items.compactMap { item -> Instance? in
        guard let name = item["name"] as? String else { return nil }
        let zoneURL = item["zone"] as? String ?? ""
        let zone = zoneURL.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        return Instance(project: project, zone: zone, name: name,
                        status: item["status"] as? String ?? "UNKNOWN",
                        os: detectOS(item), internalIP: internalIP(item))
    }
    return result.sorted { $0.name < $1.name }
}

extension Instance {
    /// La misma VM con otro estado.
    public func withStatus(_ status: String) -> Instance {
        Instance(project: project, zone: zone, name: name, status: status, os: os, internalIP: internalIP)
    }
}
