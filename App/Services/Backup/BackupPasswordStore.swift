import Foundation
import Security

/// Locul unde stă parola backup-ului automat. Parola nu ajunge niciodată în UserDefaults sau în fișiere.
protocol BackupPasswordStoring: Sendable {
    func read() throws -> String?
    func save(_ password: String) throws
    func delete() throws
}

struct BackupPasswordStoreError: Error, Equatable {
    /// `OSStatus` întors de Security framework.
    let status: OSStatus
}

/// Keychain local al aplicației: `kSecClassGenericPassword`, fără access group (deci fără entitlement nou) și
/// fără sincronizare iCloud (`ThisDeviceOnly`). Accesibil după prima deblocare, ca backup-ul să poată rula
/// și cu telefonul blocat.
struct KeychainBackupPasswordStore: BackupPasswordStoring {
    static let defaultService = "backup-password"
    static let defaultAccount = "default"

    let service: String
    let account: String

    init(service: String = defaultService, account: String = defaultAccount) {
        self.service = service
        self.account = account
    }

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func read() throws -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw BackupPasswordStoreError(status: status) }
        guard let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func save(_ password: String) throws {
        guard !password.isEmpty else { throw BackupPasswordStoreError(status: errSecParam) }
        let data = Data(password.utf8)
        let update = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw BackupPasswordStoreError(status: update) }
        var add = baseQuery
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw BackupPasswordStoreError(status: status) }
    }

    func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw BackupPasswordStoreError(status: status)
        }
    }
}

/// Pentru teste și preview-uri: nu atinge Keychain-ul.
final class InMemoryBackupPasswordStore: BackupPasswordStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var password: String?

    init(password: String? = nil) { self.password = password }

    func read() throws -> String? { lock.withLock { password } }
    func save(_ password: String) throws {
        guard !password.isEmpty else { throw BackupPasswordStoreError(status: errSecParam) }
        lock.withLock { self.password = password }
    }
    func delete() throws { lock.withLock { password = nil } }
}
