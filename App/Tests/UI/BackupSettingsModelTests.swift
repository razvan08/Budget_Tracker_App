import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("Backup și restaurare (model)")
struct BackupSettingsModelTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Fixture {
        let model: BackupSettingsModel
        let settings: AutoBackupSettings
        let store: InMemoryBackupPasswordStore
        let suite: String

        func cleanUp() { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
    }

    private func makeFixture() -> Fixture {
        let suite = "BackupSettingsModelTests-\(UUID().uuidString)"
        let settings = AutoBackupSettings(defaults: UserDefaults(suiteName: suite)!)
        let store = InMemoryBackupPasswordStore()
        let model = BackupSettingsModel(
            settings: settings, passwordStore: store,
            storeURL: FileManager.default.temporaryDirectory.appending(path: "\(suite).store"),
            now: { Self.now })
        return Fixture(model: model, settings: settings, store: store, suite: suite)
    }

    @Test("Parolă prea scurtă: eroare, nimic salvat")
    func shortPassword() throws {
        let f = makeFixture(); defer { f.cleanUp() }
        f.model.password = "scurta"; f.model.confirmation = "scurta"
        #expect(!f.model.setPassword())
        #expect(f.model.actionError == BackupSettingsModel.PasswordError.tooShort.message)
        #expect(try f.store.read() == nil)
    }

    @Test("Confirmare diferită: eroare, nimic salvat")
    func mismatch() throws {
        let f = makeFixture(); defer { f.cleanUp() }
        f.model.password = "parola-lunga-1"; f.model.confirmation = "parola-lunga-2"
        #expect(!f.model.setPassword())
        #expect(f.model.actionError == BackupSettingsModel.PasswordError.mismatch.message)
        #expect(try f.store.read() == nil)
        #expect(!f.model.hasPassword)
    }

    @Test("Parolă validă: salvată în store, câmpurile se golesc")
    func validPassword() throws {
        let f = makeFixture(); defer { f.cleanUp() }
        f.model.password = "parola-lunga-1"; f.model.confirmation = "parola-lunga-1"
        #expect(f.model.setPassword())
        #expect(try f.store.read() == "parola-lunga-1")
        #expect(f.model.hasPassword)
        #expect(f.model.actionError == nil)
        #expect(f.model.password.isEmpty && f.model.confirmation.isEmpty)
    }

    @Test("Fiecare rezultat are text localizat non-gol")
    func outcomeTexts() {
        let outcomes: [AutoBackupOutcome] = [
            .disabled, .notDue(next: Self.now), .missingPassword, .missingFolder,
            .succeeded(fileName: "Buget-2027-01-15-0800.budgetbackup"), .failed("Eroare"),
        ]
        for outcome in outcomes { #expect(!BackupSettingsModel.text(for: outcome).isEmpty) }
        #expect(BackupSettingsModel.text(for: .missingPassword) == String(localized: "Reintrodu parola de backup"))
    }

    @Test("Următorul backup: ultimul + 7 zile când e activ, altfel nimic")
    func nextDue() {
        let f = makeFixture(); defer { f.cleanUp() }
        let last = Self.now.addingTimeInterval(-24 * 3600)
        f.settings.lastBackupAt = last
        f.model.refresh()
        #expect(f.model.nextDue == nil)
        f.model.setEnabled(true)
        #expect(f.model.nextDue == BackupSchedule.nextDue(lastBackup: last, now: Self.now))
        #expect(f.model.nextDue == last.addingTimeInterval(BackupSchedule.defaultInterval))
        #expect(f.model.lastBackupAt == last)
    }

    @Test("Activat fără parolă: se cere reintroducerea parolei")
    func enabledWithoutPassword() {
        let f = makeFixture(); defer { f.cleanUp() }
        f.model.setEnabled(true)
        #expect(f.model.statusText == String(localized: "Reintrodu parola de backup"))
    }

    @Test("După salvarea parolei, mesajul „Reintrodu parola” dispare")
    func missingPasswordStatusClears() {
        let f = makeFixture(); defer { f.cleanUp() }
        f.model.setEnabled(true)
        #expect(f.model.statusText != nil)
        f.model.password = "parola-lunga-1"; f.model.confirmation = "parola-lunga-1"
        #expect(f.model.setPassword())
        #expect(f.model.statusText == nil)
    }

    @Test("Restaurare cu parolă greșită: eroare, datele rămân neschimbate")
    func restoreWithWrongPassword() async throws {
        let f = makeFixture(); defer { f.cleanUp() }
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        context.insert(BudgetCategory(name: "Transport"))
        try context.save()
        let data = try BackupService.exportBackup(
            context: context, password: "parola-corecta", iterations: BackupEnvelope.minimumIterations)
        let file = FileManager.default.temporaryDirectory.appending(path: "\(f.suite).budgetbackup")
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        f.model.chooseRestoreFile(.success(file))
        f.model.restorePassword = "parola-gresita"
        await f.model.restore(context: context)

        #expect(f.model.actionError != nil)
        #expect(f.model.restoreSummary == nil)
        #expect(try context.fetchCount(FetchDescriptor<BudgetCategory>()) == 1)
    }
}
