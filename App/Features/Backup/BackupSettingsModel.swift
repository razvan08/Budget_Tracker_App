import BudgetCore
import Foundation
import Observation
import SwiftData

/// Starea și acțiunile ecranului „Backup și restaurare”. Logica de programare e în `BackupSchedule` (BudgetCore),
/// iar criptarea/scrierea în `AutoBackupService` / `BackupService`; aici doar le orchestrăm.
@Observable
@MainActor
final class BackupSettingsModel {
    static let minimumPasswordLength = 8

    enum PasswordError: Error, Equatable {
        case tooShort, mismatch, storeFailed

        var message: String {
            switch self {
            case .tooShort: String(localized: "Parola trebuie să aibă cel puțin 8 caractere.")
            case .mismatch: String(localized: "Parolele nu coincid.")
            case .storeFailed: String(localized: "Parola nu a putut fi salvată în Keychain.")
            }
        }
    }

    // Stare afișată
    private(set) var isEnabled = false
    private(set) var hasPassword = false
    private(set) var hasFolder = false
    private(set) var folderName: String?
    private(set) var lastBackupAt: Date?
    private(set) var nextDue: Date?
    private(set) var lastError: String?
    private(set) var statusText: String?
    private(set) var isWorking = false
    private(set) var actionError: String?
    private(set) var passwordSavedTick = 0

    // Câmpuri de formular
    var password = ""
    var confirmation = ""
    var restorePassword = ""

    // Restaurare
    private(set) var restoreFileName: String?
    private(set) var restoreSummary: BackupSummary?
    private var restoreData: Data?

    private let settings: AutoBackupSettings
    private let passwordStore: any BackupPasswordStoring
    private let service: AutoBackupService
    private let storeURL: URL
    private let now: () -> Date

    init(settings: AutoBackupSettings = AutoBackupSettings(),
         passwordStore: any BackupPasswordStoring = KeychainBackupPasswordStore(),
         service: AutoBackupService? = nil,
         storeURL: URL = StoreLocator.storeURL,
         now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.passwordStore = passwordStore
        self.service = service ?? AutoBackupService(passwordStore: passwordStore, settings: settings)
        self.storeURL = storeURL
        self.now = now
        refresh()
    }

    var canRestore: Bool { restoreData != nil && !restorePassword.isEmpty && !isWorking }

    /// Reîncarcă starea din settings și Keychain.
    func refresh() {
        isEnabled = settings.isEnabled
        let stored = try? passwordStore.read()
        hasPassword = !(stored ?? "").isEmpty
        let bookmark = settings.folderBookmark
        hasFolder = bookmark != nil
        folderName = Self.folderName(from: bookmark)
        lastBackupAt = settings.lastBackupAt
        nextDue = isEnabled ? BackupSchedule.nextDue(lastBackup: lastBackupAt, now: now()) : nil
        lastError = settings.lastErrorDescription
        let missing = Self.text(for: .missingPassword)
        if isEnabled, !hasPassword { statusText = missing } else if statusText == missing { statusText = nil }
    }

    // MARK: - Acțiuni

    func setEnabled(_ value: Bool) {
        settings.isEnabled = value
        statusText = nil
        refresh()
    }

    /// Validează și salvează parola în Keychain. `true` doar dacă s-a salvat.
    @discardableResult
    func setPassword() -> Bool {
        actionError = nil
        guard password.count >= Self.minimumPasswordLength else { actionError = PasswordError.tooShort.message; return false }
        guard password == confirmation else { actionError = PasswordError.mismatch.message; return false }
        do { try passwordStore.save(password) } catch { actionError = PasswordError.storeFailed.message; return false }
        password = ""
        confirmation = ""
        passwordSavedTick += 1
        refresh()
        return true
    }

    /// Salvează bookmark-ul folderului ales în `fileImporter` (URL-ul vine cu acces security-scoped).
    func chooseFolder(_ result: Result<URL, any Error>) {
        actionError = nil
        guard case .success(let url) = result else {
            if case .failure = result { actionError = String(localized: "Folderul nu a putut fi ales.") }
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            settings.folderBookmark = try url.bookmarkData()
            settings.lastErrorDescription = nil
        } catch {
            actionError = String(localized: "Folderul nu a putut fi ales.")
        }
        refresh()
    }

    func runNow(context: ModelContext) async {
        guard !isWorking else { return }
        actionError = nil
        isWorking = true
        defer { isWorking = false }
        let outcome = await service.runNow(context: context, now: now())
        statusText = Self.text(for: outcome)
        refresh()
    }

    /// Citește fișierul ales pentru restaurare (mic, în memorie); decriptarea se face abia la `restore`.
    func chooseRestoreFile(_ result: Result<URL, any Error>) {
        actionError = nil
        restoreSummary = nil
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            restoreData = try Data(contentsOf: url)
            restoreFileName = url.lastPathComponent
        } catch {
            restoreData = nil
            restoreFileName = nil
            actionError = String(localized: "Fișierul nu a putut fi citit.")
        }
    }

    /// Restaurare completă. PBKDF2 din `importBackup` rulează pe MainActor (ModelContext nu e Sendable):
    /// `Task.yield` lasă UI-ul să afișeze mai întâi `ProgressView`.
    func restore(context: ModelContext) async {
        guard let data = restoreData, !restorePassword.isEmpty, !isWorking else { return }
        actionError = nil
        restoreSummary = nil
        isWorking = true
        defer { isWorking = false }
        await Task.yield()
        do {
            restoreSummary = try BackupService.importBackup(
                data, password: restorePassword, context: context, snapshot: StoreSnapshot(storeURL: storeURL))
            WidgetSnapshotService.shared.refreshNow(context: context)
            restorePassword = ""
            restoreData = nil
            restoreFileName = nil
        } catch let error as BackupError {
            actionError = error.errorDescription
        } catch {
            actionError = String(localized: "Restaurarea a eșuat. Datele actuale nu au fost modificate.")
        }
    }

    // MARK: - Text

    /// Mesaj localizat pentru rezultatul unui backup (fără date financiare).
    static func text(for outcome: AutoBackupOutcome) -> String {
        switch outcome {
        case .disabled: String(localized: "Backup-ul automat este oprit.")
        case .notDue: String(localized: "Următorul backup nu este încă scadent.")
        case .missingPassword: String(localized: "Reintrodu parola de backup")
        case .missingFolder: String(localized: "Alege din nou folderul de backup")
        case .succeeded(let fileName): String(localized: "Backup creat: \(fileName)")
        case .failed(let message): message
        }
    }

    private static func folderName(from bookmark: Data?) -> String? {
        guard let bookmark else { return nil }
        var stale = false
        let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        return url?.lastPathComponent
    }
}
