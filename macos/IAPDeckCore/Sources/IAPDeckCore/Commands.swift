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

    public static func ssh(_ inst: Instance, _ settings: SshSettings = SshSettings()) -> [String] {
        ["gcloud", "compute", "ssh", target(inst, settings)] + iap(inst, settings)
    }

    private static func target(_ inst: Instance, _ settings: SshSettings) -> String {
        settings.user.isEmpty ? inst.name : "\(settings.user)@\(inst.name)"
    }

    private static func iap(_ inst: Instance, _ settings: SshSettings) -> [String] {
        location(inst) + ["--tunnel-through-iap"]
            + (settings.keyFile.isEmpty ? [] : ["--ssh-key-file", settings.keyFile])
    }

    public static func scpUpload(_ inst: Instance, localPaths: [String], remoteDir: String,
                                 _ settings: SshSettings = SshSettings()) -> [String] {
        ["gcloud", "compute", "scp", "--recurse"] + localPaths + ["\(target(inst, settings)):\(remoteDir)"]
            + iap(inst, settings)
    }

    public static func scpDownload(_ inst: Instance, remotePath: String, localDir: String,
                                   _ settings: SshSettings = SshSettings()) -> [String] {
        ["gcloud", "compute", "scp", "--recurse", "\(target(inst, settings)):\(remotePath)", localDir]
            + iap(inst, settings)
    }

    public static func serialOutput(_ inst: Instance, start: Int) -> [String] {
        ["gcloud", "compute", "instances", "get-serial-port-output", inst.name] + location(inst)
            + ["--start", String(start)]
    }

    public static func resetWindowsPassword(_ inst: Instance, username: String) -> [String] {
        ["gcloud", "compute", "reset-windows-password", inst.name, "--user", username] + location(inst)
            + ["--quiet", "--format", "json"]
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

/// Posición desde la que seguir leyendo el puerto serie (gcloud la da por stderr).
public func parseSerialNextStart(_ stderr: String) -> Int? {
    guard let r = stderr.range(of: #"--start=\d+"#, options: .regularExpression) else { return nil }
    return Int(stderr[r].dropFirst("--start=".count))
}

/// Usuario y contraseña de `gcloud compute reset-windows-password --format json`.
public func parseResetWindowsPassword(json: Data) throws -> (username: String, password: String) {
    guard let item = try JSONSerialization.jsonObject(with: json) as? [String: Any],
          let user = item["username"] as? String, let password = item["password"] as? String else {
        throw CloudParseError.unexpectedFormat
    }
    return (user, password)
}
