import Foundation
import Security

public struct KeychainError: Error, Equatable, LocalizedError {
    public let status: OSStatus
    public var errorDescription: String? {
        (SecCopyErrorMessageString(status, nil) as String?) ?? "Error del Llavero (\(status))"
    }
}

/// Contraseñas RDP en el Llavero de macOS (genérica, cuenta = clave de la VM).
public struct Keychain: Sendable {
    public let service: String

    public init(service: String = "io.github.bgzhangg.IapDeck.rdp") {
        self.service = service
    }

    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
    }

    /// Guarda la contraseña; si ya existe, la sustituye.
    public func store(key: String, password: String) throws {
        let data = Data(password.utf8)
        let status = SecItemUpdate(query(key) as CFDictionary,
                                   [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw KeychainError(status: status) }
        var add = query(key)
        add[kSecValueData as String] = data
        add[kSecAttrLabel as String] = "IAP Deck RDP (\(key))"
        let rc = SecItemAdd(add as CFDictionary, nil)
        guard rc == errSecSuccess else { throw KeychainError(status: rc) }
    }

    public func lookup(key: String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Borra la contraseña; que no exista no es un error.
    public func delete(key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
    }
}
