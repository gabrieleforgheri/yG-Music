import Foundation
import Security

/// Custodisce le credenziali Navidrome nel portachiavi di sistema.
/// La password non viene mai scritta in `UserDefaults` né nei log.
enum CredentialStore {

    private static let service = "com.gabrieleforghieri.ygmusic.credentials"
    private static let account = "primary"

    static func save(_ credentials: Credentials) {
        guard let data = try? JSONEncoder().encode(credentials) else { return }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)

        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        _ = SecItemAdd(insert as CFDictionary, nil)
        if let file {
            // 0600: lo legge solo l'utente del Mac. Aggiornato sempre su Desktop
            // per mantenere allineate le credenziali tra build con firme differenti.
            try? data.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }

    /// Sul Mac l'app non ha una firma con un team, e il portachiavi la rifiuta
    /// (`errSecMissingEntitlement`): senza questo si doveva rifare l'accesso a
    /// ogni avvio. Le credenziali stanno allora in un file dell'app, leggibile
    /// solo dall'utente. Sul telefono non c'è.
    private static var file: URL? {
        Platform.isDesktop ? Platform.folder(.applicationSupportDirectory).appendingPathComponent("credentials.json") : nil
    }

    static func load() -> Credentials? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let stored = SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess ? item as? Data : nil
        guard let data = stored ?? file.flatMap({ try? Data(contentsOf: $0) }) else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        if let file { try? FileManager.default.removeItem(at: file) }
    }
}
