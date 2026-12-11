import Foundation

/// Cuentas de `gcloud auth list --format json`.
public struct GcloudAccounts: Equatable, Sendable {
    public let accounts: [String]
    public let active: String?

    public init(accounts: [String], active: String?) {
        self.accounts = accounts
        self.active = active
    }
}

public func parseAccounts(json: Data) throws -> GcloudAccounts {
    guard let items = try JSONSerialization.jsonObject(with: json) as? [[String: Any]] else {
        throw CloudParseError.unexpectedFormat
    }
    let accounts = items.compactMap { $0["account"] as? String }.filter { !$0.isEmpty }
    let active = items.first { $0["status"] as? String == "ACTIVE" }?["account"] as? String
    return GcloudAccounts(accounts: accounts, active: active)
}
