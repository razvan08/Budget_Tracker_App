import BudgetCore
import Foundation
import SwiftData

enum AutoBackupOutcome: Equatable, Sendable {
    case disabled
    case notDue(next: Date)
    case missingPassword
    case missingFolder
    case succeeded(fileName: String)
    /// Mesaj localizat, fără date financiare.
    case failed(String)
}

/// Folderul nu poate fi folosit (bookmark invalid / ștearsă / fără permisiune).
struct BackupFolderUnavailableError: Error, Equatable {}

/// Dă acces temporar la folderul de backup. Sendable: `withFolder` rulează în afara MainActor (I/O pe fișiere).
/// `nil` = nicio destinație aleasă; `BackupFolderUnavailableError` = destinația există, dar nu mai poate fi deschisă.
/// Erorile lui `body` se propagă neschimbate.
protocol BackupFolderProviding: Sendable {
    /// Verificare ieftină, făcută înainte de PBKDF2: există o destinație configurată?
    var hasFolder: Bool { get }
    func withFolder<T: Sendable>(_ body: (URL) throws -> T) throws -> T?
}

/// Folder dat direct (teste, preview-uri). Nu verifică existența: scrierea eșuează în `body`.
struct DirectoryBackupFolderProvider: BackupFolderProviding {
    let url: URL
    var hasFolder: Bool { true }
    func withFolder<T: Sendable>(_ body: (URL) throws -> T) throws -> T? { try body(url) }
}

/// Folder ales de utilizator, păstrat ca bookmark în `AutoBackupSettings`. La bookmark stale, noul bookmark se
/// salvează în settings (UserDefaults e thread-safe).
struct BookmarkBackupFolderProvider: BackupFolderProviding {
    let settings: AutoBackupSettings

    var hasFolder: Bool { settings.folderBookmark != nil }

    func withFolder<T: Sendable>(_ body: (URL) throws -> T) throws -> T? {
        guard let bookmark = settings.folderBookmark else { return nil }
        var isStale = false
        let url: URL
        do {
            url = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
        } catch {
            throw BackupFolderUnavailableError()
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if isStale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            settings.folderBookmark = fresh
        }
        return try body(url)
    }
}

/// Backup automat în folderul ales: payload pe MainActor, criptare (PBKDF2) în afara lui, scriere atomică, rotație.
@MainActor
final class AutoBackupService {
    private let passwordStore: any BackupPasswordStoring
    private let settings: AutoBackupSettings
    private let folderProvider: any BackupFolderProviding
    private let iterations: UInt32
    /// Static: garda de reintrare e comună tuturor instanțelor (RootView și ecranul de setări). Clasa e @MainActor.
    private static var isRunning = false

    init(passwordStore: any BackupPasswordStoring = KeychainBackupPasswordStore(),
         settings: AutoBackupSettings = AutoBackupSettings(),
         folderProvider: (any BackupFolderProviding)? = nil,
         iterations: UInt32 = BackupEnvelope.defaultIterations) {
        self.passwordStore = passwordStore
        self.settings = settings
        self.folderProvider = folderProvider ?? BookmarkBackupFolderProvider(settings: settings)
        self.iterations = iterations
    }

    /// Rulează doar dacă backup-ul automat e activ și scadența (`BackupSchedule`) a venit.
    func runIfDue(context: ModelContext, now: Date = .now) async -> AutoBackupOutcome {
        guard settings.isEnabled else { return .disabled }
        let last = settings.lastBackupAt
        guard BackupSchedule.isDue(lastBackup: last, now: now) else {
            return .notDue(next: BackupSchedule.nextDue(lastBackup: last, now: now))
        }
        return await perform(context: context, now: now)
    }

    /// Backup imediat, pentru butonul „Fă backup acum”. Ignoră scadența și NU cere `isEnabled` (utilizatorul îl
    /// poate declanșa și cu backup-ul automat oprit); cere în continuare parolă și folder.
    func runNow(context: ModelContext, now: Date = .now) async -> AutoBackupOutcome {
        await perform(context: context, now: now)
    }

    private func perform(context: ModelContext, now: Date) async -> AutoBackupOutcome {
        guard !Self.isRunning else { return .failed(String(localized: "Un backup este deja în curs.")) }
        Self.isRunning = true
        defer { Self.isRunning = false }

        let password: String
        do {
            guard let stored = try passwordStore.read(), !stored.isEmpty else { return record(.missingPassword) }
            password = stored
        } catch {
            return record(.failed(String(localized: "Parola backup-ului nu poate fi citită din Keychain.")))
        }

        // Fără folder, nu irosim PBKDF2.
        guard folderProvider.hasFolder else { return record(.missingFolder) }

        do {
            let json = try BackupService.makePayloadJSON(context: context, now: now) // modele: doar pe MainActor
            let iterations = self.iterations
            let provider = folderProvider
            let fileName = BackupService.suggestedFileName(now: now)
            // Criptare + I/O pe fișiere în afara MainActor; în task intră doar valori Sendable.
            let written: Bool = try await Task.detached(priority: .utility) {
                let sealed = try BackupCrypto.seal(json, password: password, iterations: iterations)
                return try provider.withFolder { folder in try Self.store(sealed, named: fileName, in: folder) } != nil
            }.value
            guard written else { return record(.missingFolder) }
            settings.lastBackupAt = now
            settings.lastErrorDescription = nil
            return .succeeded(fileName: fileName)
        } catch is BackupFolderUnavailableError {
            return record(.missingFolder)
        } catch let error as BackupError {
            return record(.failed(error.errorDescription ?? Self.genericFailure))
        } catch {
            // Mesajele sistemului pot conține căi de fișiere: nu le păstrăm.
            return record(.failed(Self.genericFailure))
        }
    }

    private static var genericFailure: String { String(localized: "Backup-ul automat a eșuat. Încearcă din nou.") }

    /// Scrie atomic, apoi aplică rotația. Eșecul ștergerii fișierelor vechi nu invalidează backup-ul deja scris.
    private nonisolated static func store(_ data: Data, named fileName: String, in folder: URL) throws {
        try data.write(to: folder.appending(path: fileName, directoryHint: .notDirectory), options: .atomic)
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        // Fișierul abia scris nu se șterge niciodată (ex. ceasul telefonului a fost dat înapoi).
        for old in BackupSchedule.filesToPrune(urls.map(\.lastPathComponent)) where old != fileName {
            try? FileManager.default.removeItem(at: folder.appending(path: old, directoryHint: .notDirectory))
        }
    }

    /// Reține motivul eșecului (pentru UI) fără a atinge `lastBackupAt`.
    private func record(_ outcome: AutoBackupOutcome) -> AutoBackupOutcome {
        switch outcome {
        case .missingPassword:
            settings.lastErrorDescription = String(localized: "Backup-ul automat nu are o parolă salvată.")
        case .missingFolder:
            settings.lastErrorDescription = String(localized: "Folderul de backup nu este disponibil. Alege-l din nou.")
        case .failed(let message):
            settings.lastErrorDescription = message
        default:
            break
        }
        return outcome
    }
}
