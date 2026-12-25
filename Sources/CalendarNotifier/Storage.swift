import Foundation
import NotifierCore
import Security

struct KeychainError: Error, LocalizedError {
    var errorDescription: String? { "Could not use the Keychain. Allow access if your Mac asks." }
}

enum Storage {
    private static let folder = URL.applicationSupportDirectory.appending(path: "Calendar Notifier")
    private static let accountsFolder = folder.appending(path: "Accounts")
    private static let tokensFolder = folder.appending(path: "Tokens")
    private static let gitHubTokenFile = tokensFolder.appending(path: "github")

    /// Earlier versions let macOS save answers from Google and GitHub here.
    static func removeCache() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        try? FileManager.default.removeItem(at: .cachesDirectory.appending(path: id))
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
        try? FileManager.default.removeItem(at: tokenFile(for: email))
        SecItemDelete(keychainQuery(email) as CFDictionary)
    }

    static func refreshToken(for email: String) throws -> String? {
        let file = tokenFile(for: email)
        if FileManager.default.fileExists(atPath: file.path) { return try String(contentsOf: file, encoding: .utf8) }
        guard let token = try keychainToken(for: email) else { return nil }
        try saveRefreshToken(token, for: email)
        return token
    }

    /// The Keychain asks for the Mac password after every update because the app has no Apple developer certificate.
    static func saveRefreshToken(_ token: String, for email: String) throws {
        try write(token, to: tokenFile(for: email))
        SecItemDelete(keychainQuery(email) as CFDictionary)
    }

    static func gitHubToken() -> String? { try? String(contentsOf: gitHubTokenFile, encoding: .utf8) }

    static func saveGitHubToken(_ token: String) throws { try write(token, to: gitHubTokenFile) }

    static func removeGitHubToken() { try? FileManager.default.removeItem(at: gitHubTokenFile) }

    private static func write(_ token: String, to file: URL) throws {
        try FileManager.default.createDirectory(
            at: tokensFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(token.utf8).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// Earlier versions kept the token in the Keychain.
    private static func keychainToken(for email: String) throws -> String? {
        var query = keychainQuery(email)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError() }
        return String(decoding: data, as: UTF8.self)
    }

    private static func file(for email: String) -> URL { accountsFolder.appending(path: "\(email).json") }

    private static func tokenFile(for email: String) -> URL { tokensFolder.appending(path: email) }

    private static func keychainQuery(_ email: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "local.calendar-notifier", kSecAttrAccount: email]
    }
}
