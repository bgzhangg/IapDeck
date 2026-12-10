import Foundation

/// Mensajes legibles a partir del stderr de gcloud (espejo de `iapdeck/errors.py`).
public enum GcloudErrors {
    private static let prefix = try! NSRegularExpression(pattern: #"^ERROR:\s*(\([\w.-]+\)\s*)?"#)

    private static let authMarkers = [
        "reauthentication failed",
        "gcloud auth login",
        "refreshing your current auth tokens",
        "invalid_grant",
        "you do not currently have an active account",
        "reauthentication required",
    ]

    public static func message(fromStderr stderr: String) -> String {
        let lines = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { $0.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression) }
        guard let last = lines.last else { return "" }
        guard let start = lines.firstIndex(where: { $0.hasPrefix("ERROR") }) else { return last }
        let first = lines[start]
        let stripped = prefix.stringByReplacingMatches(
            in: first, range: NSRange(first.startIndex..., in: first), withTemplate: "")
        let rest = lines[(start + 1)...].map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -")) }
        return ([stripped] + rest)
            .filter { !$0.isEmpty && $0 != "Some requests did not succeed:" }
            .joined(separator: " ")
    }

    /// True si el error se arregla volviendo a iniciar sesión en gcloud.
    public static func isAuthError(_ message: String) -> Bool {
        let text = message.lowercased()
        return authMarkers.contains { text.contains($0) }
    }
}
