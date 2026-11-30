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

/// Dă acces temporar la folderul de backup. `nil` = nicio destinație aleasă; `BackupFolderUnavailableError` =
/// destinația există, dar nu mai poate fi deschisă. Erorile lui `body` se propagă neschimbate.
protocol BackupFolderProviding {
    func withFolder<T>(_ body: (URL) throws -> T) throws -> T?
}

/// Folder dat direct (teste, preview-uri). Nu verifică existența: scrierea eșuează în `body`.
struct DirectoryBackupFolderProvider: BackupFolderProviding {
    let url: URL
    func withFolder<T>(_ body: (URL) throws -> T) throws -> T? { try body(url) }
}

/// Folder ales de utilizator, păstrat ca bookmark în `AutoBackupSettings`.
struct BookmarkBackupFolderProvider: BackupFolderProviding {
    let settings: AutoBackupSettings

    func withFolder<T>(_ body: (URL) throws -> T) throws -> T? {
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
    private var isRunning = false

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
        guard !isRunning else { return .failed(String(localized: "Un backup este deja în curs.")) }
        isRunning = true
        defer { isRunning = false }

        let password: String
        do {
            guard let stored = try passwordStore.read(), !stored.isEmpty else { return record(.missingPassword) }
            password = stored
        } catch {
            return record(.failed(String(localized: "Parola backup-ului nu poate fi citită din Keychain.")))
        }

        do {
            let json = try BackupService.makePayloadJSON(context: context, now: now)
            let iterations = self.iterations
            let sealed = try await Task.detached(priority: .utility) {
                try BackupCrypto.seal(json, password: password, iterations: iterations)
            }.value

            let fileName = BackupService.suggestedFileName(now: now)
            guard try folderProvider.withFolder({ folder in try Self.store(sealed, named: fileName, in: folder) }) != nil else {
                return record(.missingFolder)
            }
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
        for old in BackupSchedule.filesToPrune(urls.map(\.lastPathComponent)) {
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
