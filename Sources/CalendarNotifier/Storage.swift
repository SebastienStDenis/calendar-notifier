import Foundation
import NotifierCore
import Security

struct KeychainError: Error, LocalizedError {
    var errorDescription: String? { "Could not use the Keychain. Allow access if your Mac asks." }
}

enum Storage {
    static let folder = URL.applicationSupportDirectory.appending(path: "Calendar Notifier")
    private static let accountsFolder = folder.appending(path: "Accounts")

    static func client() throws -> OAuthClient {
        try JSONDecoder().decode(OAuthClient.self, from: Data(contentsOf: folder.appending(path: "google-client.json")))
    }

    static func loadAccounts() -> [AccountState] {
        let files = (try? FileManager.default.contentsOfDirectory(at: accountsFolder, includingPropertiesForKeys: nil)) ?? []
        return files
            .compactMap { try? JSONDecoder().decode(AccountState.self, from: Data(contentsOf: $0)) }
            .sorted { $0.email < $1.email }
    }

    static func save(_ account: AccountState) throws {
        try FileManager.default.createDirectory(
            at: accountsFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(account).write(to: file(for: account.email), options: .atomic)
    }

    static func remove(_ email: String) {
        try? FileManager.default.removeItem(at: file(for: email))
        SecItemDelete(keychainQuery(email) as CFDictionary)
    }

    static func refreshToken(for email: String) throws -> String? {
        var query = keychainQuery(email)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError() }
        return String(decoding: data, as: UTF8.self)
    }

    static func saveRefreshToken(_ token: String, for email: String) throws {
        SecItemDelete(keychainQuery(email) as CFDictionary)
        var item = keychainQuery(email)
        item[kSecValueData] = Data(token.utf8)
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw KeychainError() }
    }

    static var enabledTypes: Set<NotificationType> {
        get {
            guard let saved = UserDefaults.standard.stringArray(forKey: "enabledTypes")
            else { return NotificationType.defaults }
            return Set(saved.compactMap(NotificationType.init))
        }
        set { UserDefaults.standard.set(newValue.map(\.rawValue).sorted(), forKey: "enabledTypes") }
    }

    private static func file(for email: String) -> URL { accountsFolder.appending(path: "\(email).json") }

    private static func keychainQuery(_ email: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "local.calendar-notifier", kSecAttrAccount: email]
    }
}
