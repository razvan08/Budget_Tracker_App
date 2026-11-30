import Foundation

/// Preferințe și metadate ale backup-ului automat (UserDefaults, implicit App Group).
/// Doar stare operațională: fără parolă (Keychain), fără sume sau alte date financiare.
/// `@unchecked Sendable`: singurul câmp e `UserDefaults`, documentat ca thread-safe.
struct AutoBackupSettings: @unchecked Sendable {
    private enum Key {
        static let isEnabled = "autoBackup.isEnabled"
        static let lastBackupAt = "autoBackup.lastBackupAt"
        static let folderBookmark = "autoBackup.folderBookmark"
        static let lastError = "autoBackup.lastErrorDescription"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? UserDefaults(suiteName: AppGroup.identifier) ?? .standard
    }

    var isEnabled: Bool {
        get { defaults.bool(forKey: Key.isEnabled) }
        nonmutating set { defaults.set(newValue, forKey: Key.isEnabled) }
    }

    var lastBackupAt: Date? {
        get { defaults.object(forKey: Key.lastBackupAt) as? Date }
        nonmutating set { set(newValue, forKey: Key.lastBackupAt) }
    }

    /// Bookmark către folderul ales de utilizator (Fișiere).
    var folderBookmark: Data? {
        get { defaults.data(forKey: Key.folderBookmark) }
        nonmutating set { set(newValue, forKey: Key.folderBookmark) }
    }

    /// Ultimul mesaj de eroare, deja localizat și fără date financiare. `nil` după un succes.
    var lastErrorDescription: String? {
        get { defaults.string(forKey: Key.lastError) }
        nonmutating set { set(newValue, forKey: Key.lastError) }
    }

    private func set(_ value: Any?, forKey key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}
