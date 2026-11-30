// fixtures: mărci reale permise — fixture istoric, anterior regulii — de convertit la nume inventate (ROADMAP M7)
import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

/// Infrastructura testelor de migrare.
///
/// CUM ADAUGI TESTUL V1→V2 (când apare `SchemaV2`):
/// 1. `MigrationHarness.createStore(schema: SchemaV1.self, at: url, populate: MigrationHarness.populateV1)` —
///    schema se dă EXPLICIT (niciodată prin typealias-uri) ca store-ul să fie scris la forma veche.
/// 2. `PersistenceController.openStore(at: url, currentVersion: Schema.Version(2, 0, 0), …)` — trece prin plan.
/// 3. Verifici cu `MigrationHarness.verifyV1Data` (câmpurile vechi) + asserturi pentru câmpul nou și valoarea lui implicită.
/// 4. Verifici snapshot-ul (marker lipsă/1.0.0 → există snapshot înainte de migrare) și, pentru etape custom, datele transformate.
/// Păstrează testul V1→current de mai jos: el prinde regresii și când `currentSchema` devine V2.
enum MigrationHarness {
    static let bigAmount = Int64.max - 7
    static let smallAmount: Int64 = 12_345

    /// Creează un store pe disc la schema dată. Containerul se eliberează la ieșire (conexiunea SQLite se închide).
    static func createStore(schema versioned: any VersionedSchema.Type, at url: URL,
                            populate: (ModelContext) throws -> Void) throws {
        // `autoreleasepool`: containerul și contextul se eliberează (și SQLite se închide, cu checkpoint WAL)
        // înainte de return. Altfel închiderea vine mai târziu și poate rescrie fișierul după ce testul l-a citit.
        try autoreleasepool {
            let schema = Schema(versionedSchema: versioned)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            let context = ModelContext(container)
            try populate(context)
            try context.save()
            withExtendedLifetime(container) {}
        }
    }

    /// Date sintetice V1: 1 categorie, 1 comerciant, 1 tag, 2 tranzacții (una cu 2 split-uri), 1 buget.
    static func populateV1(_ context: ModelContext) throws {
        let category = SchemaV1.Category(name: "Mâncare")
        let merchant = SchemaV1.Merchant(canonicalName: "Kaufland", aliases: ["KAUFLAND 123"])
        merchant.defaultCategory = category
        let tag = SchemaV1.Tag(name: "vacanță")
        let tx = SchemaV1.Transaction(amountMinor: smallAmount, rawMerchant: "KAUFLAND 123")
        tx.merchant = merchant; tx.category = category; tx.tags = [tag]
        let big = SchemaV1.Transaction(amountMinor: bigAmount, currency: "EUR")
        let splitA = SchemaV1.TransactionSplit(amountMinor: 5_000, note: "a")
        let splitB = SchemaV1.TransactionSplit(amountMinor: 7_345, note: "b")
        splitA.category = category; splitA.transaction = tx
        splitB.category = category; splitB.transaction = tx
        let budget = SchemaV1.Budget(month: "2026-11", scope: .category, limitMinor: 100_000)
        budget.category = category
        let models: [any PersistentModel] = [category, merchant, tag, tx, big, splitA, splitB, budget]
        for model in models { context.insert(model) }
    }

    /// Numărul de entități, sumele `Int64` și relațiile din `populateV1`. `categories` = câte categorii se așteaptă în total.
    static func verifyV1Data(in context: ModelContext, categories: Int = 1) throws {
        #expect(try context.fetchCount(FetchDescriptor<BudgetCategory>()) == categories)
        #expect(try context.fetchCount(FetchDescriptor<BudgetMerchant>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<BudgetTag>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<BudgetTransaction>()) == 2)
        #expect(try context.fetchCount(FetchDescriptor<BudgetTransactionSplit>()) == 2)
        #expect(try context.fetchCount(FetchDescriptor<BudgetLimit>()) == 1)

        let transactions = try context.fetch(FetchDescriptor<BudgetTransaction>(sortBy: [SortDescriptor(\.amountMinor)]))
        #expect(transactions.map { $0.amountMinor } == [smallAmount, bigAmount])
        #expect(transactions.map { $0.amountBaseMinor } == [smallAmount, bigAmount])
        let tx = try #require(transactions.first)
        #expect(tx.merchant?.canonicalName == "Kaufland")
        #expect(tx.merchant?.aliases == ["KAUFLAND 123"])
        #expect(tx.merchant?.defaultCategory?.name == "Mâncare")
        #expect(tx.category?.name == "Mâncare")
        #expect(tx.tags.map { $0.name } == ["vacanță"])
        #expect(tx.splits.count == 2)
        #expect(tx.splits.map { $0.amountMinor }.reduce(0, +) == smallAmount)
        #expect(tx.splits.allSatisfy { $0.category?.name == "Mâncare" })
        let budget = try #require(try context.fetch(FetchDescriptor<BudgetLimit>()).first)
        #expect(budget.limitMinor == 100_000)
        #expect(budget.scope == .category)
        #expect(budget.category?.name == "Mâncare")
    }
}

@Suite("Migrări")
struct MigrationTests {
    private let current = BudgetMigrationPlan.currentSchemaVersion

    private func makeDefaults() -> UserDefaults {
        let suite = "migration-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func planIsConsistent() {
        #expect(BudgetMigrationPlan.schemas.count == BudgetMigrationPlan.stages.count + 1)
        #expect(BudgetMigrationPlan.currentSchemaVersion == SchemaV1.versionIdentifier)
        let versions = BudgetMigrationPlan.schemas.map { StoreVersion($0.versionIdentifier) }
        #expect(versions == versions.sorted())
    }

    @Test func v1StoreOpensThroughPlanKeepsEverythingAndSnapshots() throws {
        try withTempDirectory { (dir: URL) throws in
            let url = StoreLocator.storeURL(in: dir)
            try MigrationHarness.createStore(schema: SchemaV1.self, at: url, populate: MigrationHarness.populateV1)
            #expect(StoreSnapshot(storeURL: url).readMarker() == nil)
            let defaults = makeDefaults()

            do {
                let container = try PersistenceController.openStore(at: url, currentVersion: current,
                                                                    seeder: CategorySeeder(defaults: defaults))
                defer { withExtendedLifetime(container) {} }
                // Seed-ul nu adaugă nimic într-un store ne-gol fără stare de seed (nu duplică, nu re-adaugă).
                try MigrationHarness.verifyV1Data(in: ModelContext(container), categories: 1)
            }

            let store = StoreSnapshot(storeURL: url)
            let snapshot = try #require(store.latestSnapshot())
            #expect(snapshot.version == "unknown")
            #expect(FileManager.default.fileExists(atPath: snapshot.url.appending(path: "Budget.store").path))
            #expect(store.readMarker()?.schemaVersion == StoreVersion(current).description)

            // A doua deschidere: marker curent → fără snapshot nou, date identice, seed idempotent.
            do {
                let container = try PersistenceController.openStore(at: url, currentVersion: current,
                                                                    seeder: CategorySeeder(defaults: defaults))
                defer { withExtendedLifetime(container) {} }
                try MigrationHarness.verifyV1Data(in: ModelContext(container), categories: 1)
            }
            #expect(store.snapshots().count == 1)
        }
    }

    @Test func snapshotIsARestorableCopyOfThePreMigrationStore() throws {
        try withTempDirectory { (dir: URL) throws in
            let url = StoreLocator.storeURL(in: dir)
            try MigrationHarness.createStore(schema: SchemaV1.self, at: url, populate: MigrationHarness.populateV1)
            do {
                let container = try PersistenceController.openStore(at: url, currentVersion: current,
                                                                    seeder: CategorySeeder(defaults: makeDefaults()))
                withExtendedLifetime(container) {}
            }
            // Rollback: restaurăm snapshot-ul și datele rămân citibile.
            let store = StoreSnapshot(storeURL: url)
            try store.restore(snapshot: try #require(store.latestSnapshot()))
            let container = try PersistenceController.makeContainer(url: url)
            defer { withExtendedLifetime(container) {} }
            try MigrationHarness.verifyV1Data(in: ModelContext(container), categories: 1)
        }
    }

    @Test func freshInstallSeedsOnceAndNeverDuplicates() throws {
        try withTempDirectory { (dir: URL) throws in
            let url = StoreLocator.storeURL(in: dir)
            let defaults = makeDefaults()
            for _ in 0..<2 {
                let container = try PersistenceController.openStore(at: url, currentVersion: current,
                                                                    seeder: CategorySeeder(defaults: defaults))
                defer { withExtendedLifetime(container) {} }
                #expect(try ModelContext(container).fetchCount(FetchDescriptor<BudgetCategory>()) == CategorySeed.flattened.count)
            }
            // Store nou → nimic de salvat.
            #expect(StoreSnapshot(storeURL: url).snapshots().isEmpty)
        }
    }

    @Test func snapshotFailurePreventsOpeningAndTouchesNothing() throws {
        try withTempDirectory { (dir: URL) throws in
            let url = StoreLocator.storeURL(in: dir)
            try MigrationHarness.createStore(schema: SchemaV1.self, at: url, populate: MigrationHarness.populateV1)
            // Nu comparăm octeții fișierului: închiderea asincronă a containerului din `createStore` poate face
            // checkpoint WAL (rescrie fișierul principal) oricând, deci octeții/mtime sunt instabili. Verificăm
            // invarianții logici: setul de fișiere store (fără -wal/-shm, care pot apărea/dispărea la checkpoint),
            // lipsa markerului și datele intacte.
            func storeFileNames() throws -> Set<String> {
                Set(try FileManager.default.contentsOfDirectory(atPath: dir.path)
                    .filter { !$0.hasSuffix("-wal") && !$0.hasSuffix("-shm") })
            }
            let namesBefore = try storeFileNames()
            let blocker = dir.appending(path: StoreSnapshot.snapshotsDirectoryName)
            try Data("x".utf8).write(to: blocker)

            #expect(throws: StoreSnapshotError.self) {
                _ = try PersistenceController.openStore(at: url, currentVersion: current,
                                                        seeder: CategorySeeder(defaults: makeDefaults()))
            }
            #expect(StoreSnapshot(storeURL: url).readMarker() == nil)
            #expect(FileManager.default.fileExists(atPath: url.path))
            // Nimic mutat/șters/adăugat în afară de blocker-ul pus de test; blocker-ul rămâne neatins.
            #expect(try storeFileNames() == namesBefore.union([StoreSnapshot.snapshotsDirectoryName]))
            #expect(try Data(contentsOf: blocker) == Data("x".utf8))
            // Store-ul nu a fost migrat/modificat: se deschide la schema V1 și toate datele sunt la locul lor.
            let container = try PersistenceController.makeContainer(url: url)
            defer { withExtendedLifetime(container) {} }
            try MigrationHarness.verifyV1Data(in: ModelContext(container), categories: 1)
        }
    }
}
