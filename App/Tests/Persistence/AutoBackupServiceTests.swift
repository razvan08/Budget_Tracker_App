import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("AutoBackupService", .serialized)
struct AutoBackupServiceTests {
    nonisolated private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    nonisolated private static let password = "parola de test ăîșț"

    /// Totul izolat: store in-memory, folder temporar, parolă în memorie, UserDefaults cu suită unică.
    @MainActor
    private struct Fixture {
        let container: ModelContainer
        let context: ModelContext
        let folder: URL
        let passwords: InMemoryBackupPasswordStore
        let settings: AutoBackupSettings
        let suite: String
        let service: AutoBackupService

        init(password: String? = AutoBackupServiceTests.password, folderURL: URL? = nil, enabled: Bool = true) throws {
            container = try PersistenceController.makeContainer(inMemory: true)
            context = ModelContext(container)
            context.insert(BudgetCategory(name: "Categorie de test"))
            try context.save()

            if let folderURL {
                folder = folderURL
            } else {
                folder = FileManager.default.temporaryDirectory
                    .appending(path: "AutoBackupTests-\(UUID().uuidString)", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            suite = "AutoBackupServiceTests.\(UUID().uuidString)"
            settings = AutoBackupSettings(defaults: try #require(UserDefaults(suiteName: suite)))
            settings.isEnabled = enabled
            passwords = InMemoryBackupPasswordStore(password: password)
            service = AutoBackupService(passwordStore: passwords, settings: settings,
                                        folderProvider: DirectoryBackupFolderProvider(url: folder),
                                        iterations: BackupEnvelope.minimumIterations)
        }

        func files() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted()
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: folder)
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
    }

    @Test func disabledDoesNothing() async throws {
        let f = try Fixture(enabled: false)
        defer { f.cleanUp() }
        #expect(await f.service.runIfDue(context: f.context, now: Self.now) == .disabled)
        #expect(try f.files().isEmpty)
        #expect(f.settings.lastBackupAt == nil)
    }

    @Test func notDueReturnsNextDate() async throws {
        let f = try Fixture()
        defer { f.cleanUp() }
        let last = Self.now.addingTimeInterval(-86_400)
        f.settings.lastBackupAt = last
        let outcome = await f.service.runIfDue(context: f.context, now: Self.now)
        #expect(outcome == .notDue(next: BackupSchedule.nextDue(lastBackup: last, now: Self.now)))
        #expect(try f.files().isEmpty)
        #expect(f.settings.lastBackupAt == last)
    }

    @Test func missingPassword() async throws {
        let f = try Fixture(password: nil)
        defer { f.cleanUp() }
        #expect(await f.service.runIfDue(context: f.context, now: Self.now) == .missingPassword)
        #expect(try f.files().isEmpty)
        #expect(f.settings.lastBackupAt == nil)
        #expect(f.settings.lastErrorDescription != nil)
    }

    @Test func missingFolder() async throws {
        let f = try Fixture()
        defer { f.cleanUp() }
        let service = AutoBackupService(passwordStore: f.passwords, settings: f.settings,
                                        folderProvider: BookmarkBackupFolderProvider(settings: f.settings),
                                        iterations: BackupEnvelope.minimumIterations)
        #expect(f.settings.folderBookmark == nil)
        #expect(await service.runIfDue(context: f.context, now: Self.now) == .missingFolder)
        #expect(try f.files().isEmpty)
        #expect(f.settings.lastBackupAt == nil)
        #expect(f.settings.lastErrorDescription != nil)
    }

    @Test func succeedsAndWritesDecryptableFile() async throws {
        let f = try Fixture()
        defer { f.cleanUp() }
        f.settings.lastErrorDescription = "eroare veche"
        let expectedName = BackupService.suggestedFileName(now: Self.now)

        #expect(await f.service.runIfDue(context: f.context, now: Self.now) == .succeeded(fileName: expectedName))
        #expect(try f.files() == [expectedName])
        #expect(f.settings.lastBackupAt == Self.now)
        #expect(f.settings.lastErrorDescription == nil)

        let data = try Data(contentsOf: f.folder.appending(path: expectedName, directoryHint: .notDirectory))
        let json = try BackupCrypto.open(data, password: Self.password)
        let payload = try BackupPayload.makeDecoder().decode(BackupPayload.self, from: json)
        #expect(payload.categories.count == 1)
    }

    @Test func runNowIgnoresScheduleAndEnabledFlag() async throws {
        let f = try Fixture(enabled: false)
        defer { f.cleanUp() }
        f.settings.lastBackupAt = Self.now.addingTimeInterval(-60)
        let outcome = await f.service.runNow(context: f.context, now: Self.now)
        #expect(outcome == .succeeded(fileName: BackupService.suggestedFileName(now: Self.now)))
        #expect(f.settings.lastBackupAt == Self.now)
    }

    @Test func prunesOldBackupsKeepingFour() async throws {
        let f = try Fixture()
        defer { f.cleanUp() }
        let old = (1...5).map { "Buget-2026-01-0\($0)-0900.\(BackupService.fileExtension)" }
        for name in old { try Data("x".utf8).write(to: f.folder.appending(path: name, directoryHint: .notDirectory)) }
        let unrelated = "poze.txt"
        try Data("x".utf8).write(to: f.folder.appending(path: unrelated, directoryHint: .notDirectory))

        let outcome = await f.service.runIfDue(context: f.context, now: Self.now)
        guard case .succeeded(let newName) = outcome else { Issue.record("așteptat succes, primit \(outcome)"); return }

        let remaining = try f.files()
        let backups = remaining.filter { $0.hasSuffix(".\(BackupService.fileExtension)") }
        #expect(backups.count == BackupSchedule.defaultKeep)
        #expect(backups.contains(newName))
        #expect(remaining.contains(unrelated))
    }

    @Test func neverPrunesTheFileJustWritten() async throws {
        let f = try Fixture()
        defer { f.cleanUp() }
        let future = (1...4).map { "Buget-2099-01-0\($0)-1200.\(BackupService.fileExtension)" }
        for name in future { try Data("x".utf8).write(to: f.folder.appending(path: name, directoryHint: .notDirectory)) }

        let outcome = await f.service.runNow(context: f.context, now: Self.now)
        guard case .succeeded(let newName) = outcome else { Issue.record("așteptat succes, primit \(outcome)"); return }
        #expect(try f.files().contains(newName))
    }

    @Test func reentrantRunIsRejected() async throws {
        let f = try Fixture()
        defer { f.cleanUp() }
        // Task-uri nestructurate moștenesc MainActor (ModelContext nu e Sendable, deci fără `async let`).
        let first = Task { await f.service.runNow(context: f.context, now: Self.now) }
        let second = Task { await f.service.runNow(context: f.context, now: Self.now) }
        let outcomes = [await first.value, await second.value]
        let succeeded = outcomes.filter { if case .succeeded = $0 { true } else { false } }
        let failed = outcomes.filter { if case .failed = $0 { true } else { false } }
        #expect(succeeded.count == 1)
        #expect(failed.count == 1)
    }

    @Test func writeFailureReportsFailedAndKeepsLastBackup() async throws {
        let missing = FileManager.default.temporaryDirectory
            .appending(path: "inexistent-\(UUID().uuidString)", directoryHint: .isDirectory)
        let f = try Fixture(folderURL: missing)
        let last = Self.now.addingTimeInterval(-30 * 86_400)
        f.settings.lastBackupAt = last

        let outcome = await f.service.runIfDue(context: f.context, now: Self.now)
        guard case .failed(let message) = outcome else { Issue.record("așteptat .failed, primit \(outcome)"); return }
        #expect(!message.isEmpty)
        #expect(f.settings.lastBackupAt == last)
        #expect(f.settings.lastErrorDescription == message)
    }

    @Test func inMemoryPasswordStoreRoundTrip() throws {
        let store = InMemoryBackupPasswordStore()
        #expect(try store.read() == nil)
        try store.save("abc")
        #expect(try store.read() == "abc")
        try store.delete()
        #expect(try store.read() == nil)
        #expect(throws: BackupPasswordStoreError.self) { try store.save("") }
    }
}
