import Foundation

public enum InstanceAction: String, Sendable {
    case start, stop, reset
}

/// Líneas de `gcloud` (espejo de `iapdeck/commands.py`). Todas empiezan por "gcloud";
/// `GcloudEnvironment.argv` pone la ruta real del ejecutable.
public enum Commands {
    private static func location(_ inst: Instance) -> [String] {
        ["--zone", inst.zone, "--project", inst.project]
    }

    public static func listInstances(project: String) -> [String] {
        ["gcloud", "compute", "instances", "list", "--project", project, "--format", "json"]
    }

    public static func ssh(_ inst: Instance) -> [String] {
        ["gcloud", "compute", "ssh", inst.name] + location(inst) + ["--tunnel-through-iap"]
    }

    public static func tunnel(_ inst: Instance, remotePort: Int, localPort: Int) -> [String] {
        ["gcloud", "compute", "start-iap-tunnel", inst.name, String(remotePort),
         "--local-host-port=localhost:\(localPort)"] + location(inst)
    }

    public static func instanceAction(_ inst: Instance, _ action: InstanceAction) -> [String] {
        ["gcloud", "compute", "instances", action.rawValue, inst.name] + location(inst) + ["--async"]
    }

    public static func describeStatus(_ inst: Instance) -> [String] {
        ["gcloud", "compute", "instances", "describe", inst.name] + location(inst)
            + ["--format", "value(status)"]
    }

    public static func listProjects() -> [String] {
        ["gcloud", "projects", "list", "--format", "json"]
    }

    public static func listOrganizations() -> [String] {
        ["gcloud", "organizations", "list", "--format", "json"]
    }

    public static func describeFolder(_ id: String) -> [String] {
        ["gcloud", "resource-manager", "folders", "describe", id, "--format", "json"]
    }

    public static func listAccounts() -> [String] {
        ["gcloud", "auth", "list", "--format", "json"]
    }

    public static func setAccount(_ account: String) -> [String] {
        ["gcloud", "config", "set", "account", account]
    }

    public static func login(account: String?) -> [String] {
        ["gcloud", "auth", "login"] + (account.map { [$0] } ?? [])
    }
}
