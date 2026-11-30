import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

/// Infrastructura testelor de migrare.
///
/// CUM ADAUGI UN TEST DE MIGRARE (V1→V2 există mai jos; același tipar pentru V2→V3):
/// 1. `MigrationHarness.createStore(schema: SchemaV1.self, at: url, populate: MigrationHarness.populateV1)` —
///    schema se dă EXPLICIT (niciodată prin typealias-uri) ca store-ul să fie scris la forma veche.
/// 2. `PersistenceController.openStore(at: url, …)` — trece prin plan.
/// 3. Verifici cu `MigrationHarness.verifyV1Data` (câmpurile vechi) + asserturi pentru câmpul nou și valoarea lui implicită.
/// 4. Verifici snapshot-ul (marker lipsă/1.0.0 → există snapshot înainte de migrare) și, pentru etape custom, datele transformate.
/// Păstrează testul V1→current de mai jos: el prinde regresii și când `currentSchema` avansează.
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
        let merchant = SchemaV1.Merchant(canonicalName: "Magazin Test", aliases: ["MAGAZIN TEST 123"])
        merchant.defaultCategory = category
        let tag = SchemaV1.Tag(name: "vacanță")
        let tx = SchemaV1.Transaction(amountMinor: smallAmount, rawMerchant: "MAGAZIN TEST 123")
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

    static let productDate = Date(timeIntervalSince1970: 1_790_000_000)

    /// Date sintetice V1 pentru produse (se apelează DUPĂ `populateV1`, în același context): 2 produse (unul cu
    /// `variant`, altul fără), 3 `PricePoint` legate de comerciantul din `populateV1`, 1 `Receipt` legat de prima
    /// tranzacție cu 2 `ReceiptItem` legate de produse. Nume inventate.
    static func populateV1Products(_ context: ModelContext) throws {
        try context.save()
        let merchant = try #require(try context.fetch(FetchDescriptor<SchemaV1.Merchant>()).first)
        let tx = try #require(try context.fetch(FetchDescriptor<SchemaV1.Transaction>(
            predicate: #Predicate { $0.amountMinor == 12_345 })).first)
        let milk = SchemaV1.Product(canonicalName: "Lapte Marca Test", variant: "1L")
        let bread = SchemaV1.Product(canonicalName: "Pâine Test")
        let prices = [(milk, Int64(789)), (milk, Int64(819)), (bread, Int64(450))].enumerated().map { (index, pair) -> SchemaV1.PricePoint in
            let price = SchemaV1.PricePoint(date: productDate.addingTimeInterval(Double(index) * 86_400), unitPriceMinor: pair.1)
            price.product = pair.0; price.merchant = merchant
            return price
        }
        let receipt = SchemaV1.Receipt(ocrText: "lapte marca test 7,89\npaine test 4,50", scannedAt: productDate)
        receipt.transaction = tx
        let itemA = SchemaV1.ReceiptItem(rawText: "LAPTE MARCA TEST 1L", unitPriceMinor: 789, totalMinor: 789)
        let itemB = SchemaV1.ReceiptItem(rawText: "PAINE TEST", unitPriceMinor: 450, totalMinor: 450)
        itemA.receipt = receipt; itemA.product = milk
        itemB.receipt = receipt; itemB.product = bread
        for model in [milk, bread] { context.insert(model) }
        context.insert(receipt)
        for item in [itemA, itemB] { context.insert(item) }
        for price in prices { context.insert(price) }
    }

    /// `populateV1` + `populateV1Products` într-un singur pas (pentru `createStore`).
    static func populateV1WithProducts(_ context: ModelContext) throws {
        try populateV1(context)
        try populateV1Products(context)
    }

    /// Produsele, prețurile, bonul și liniile din `populateV1Products`, citite prin schema CURENTĂ (typealias-uri).
    /// Nu verifică `aliases` (câmp nou); asta o face testul V1→V2.
    static func verifyV1Products(in context: ModelContext) throws {
        #expect(try context.fetchCount(FetchDescriptor<BudgetProduct>()) == 2)
        #expect(try context.fetchCount(FetchDescriptor<BudgetPricePoint>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<BudgetReceipt>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<BudgetReceiptItem>()) == 2)

        let products = try context.fetch(FetchDescriptor<BudgetProduct>(sortBy: [SortDescriptor(\.canonicalName)]))
        #expect(products.map { $0.canonicalName } == ["Lapte Marca Test", "Pâine Test"])
        #expect(products.map { $0.variant } == ["1L", nil])
        let milk = try #require(products.first)
        let bread = try #require(products.last)
        #expect(milk.pricePoints.map { $0.unitPriceMinor }.sorted() == [789, 819])
        #expect(bread.pricePoints.map { $0.unitPriceMinor } == [450])
        #expect(milk.pricePoints.allSatisfy { $0.merchant?.canonicalName == "Magazin Test" && $0.currency == "RON" })
        #expect(bread.pricePoints.allSatisfy { $0.merchant?.canonicalName == "Magazin Test" })
        #expect(milk.receiptItems.map { $0.rawText } == ["LAPTE MARCA TEST 1L"])
        #expect(bread.receiptItems.map { $0.rawText } == ["PAINE TEST"])

        let receipt = try #require(try context.fetch(FetchDescriptor<BudgetReceipt>()).first)
        #expect(receipt.transaction?.amountMinor == smallAmount)
        #expect(receipt.items.map { $0.totalMinor }.sorted() == [450, 789])
        #expect(receipt.items.allSatisfy { $0.receipt?.id == receipt.id && $0.product != nil })
    }

    /// Verifică store-ul direct pe SchemaV1 (fără plan): dovedește că fișierul e încă la forma V1, citibil.
    static func verifyStillReadableAsV1(at url: URL, expectedProducts: Int = 0) throws {
        try autoreleasepool {
            let schema = Schema(versionedSchema: SchemaV1.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            defer { withExtendedLifetime(container) {} }
            let context = ModelContext(container)
            let amounts = try context.fetch(FetchDescriptor<SchemaV1.Transaction>(sortBy: [SortDescriptor(\.amountMinor)]))
                .map { $0.amountMinor }
            #expect(amounts == [smallAmount, bigAmount])
            // Dacă store-ul nu are produse (populate fără produse), numerele sunt 0; testele V1→V2 folosesc `populateV1WithProducts`.
            #expect(try context.fetchCount(FetchDescriptor<SchemaV1.Product>()) == expectedProducts)
            #expect(try context.fetchCount(FetchDescriptor<SchemaV1.PricePoint>()) == (expectedProducts > 0 ? 3 : 0))
            #expect(try context.fetchCount(FetchDescriptor<SchemaV1.ReceiptItem>()) == (expectedProducts > 0 ? 2 : 0))
        }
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
        #expect(tx.merchant?.canonicalName == "Magazin Test")
        #expect(tx.merchant?.aliases == ["MAGAZIN TEST 123"])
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
        #expect(BudgetMigrationPlan.currentSchemaVersion == SchemaV2.versionIdentifier)
        #expect(StoreVersion(BudgetMigrationPlan.currentSchemaVersion).description == "2.0.0")
        #expect(BudgetMigrationPlan.schemas.map { StoreVersion($0.versionIdentifier).description } == ["1.0.0", "2.0.0"])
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
            #expect(snapshot.isPinned)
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

    @Test func v1ToV2KeepsAllDataAddsEmptyAliasesPinsSnapshotAndPersistsAliases() throws {
        try withTempDirectory { (dir: URL) throws in
            let url = StoreLocator.storeURL(in: dir)
            try MigrationHarness.createStore(schema: SchemaV1.self, at: url, populate: MigrationHarness.populateV1WithProducts)
            // Store V1 ca cel din v0.9: marker 1.0.0 scris de app.
            let store = StoreSnapshot(storeURL: url)
            try store.writeMarker(version: SchemaV1.versionIdentifier)
            let defaults = makeDefaults()
            #expect(current == SchemaV2.versionIdentifier)

            do {
                let container = try PersistenceController.openStore(at: url, currentVersion: current,
                                                                    seeder: CategorySeeder(defaults: defaults))
                defer { withExtendedLifetime(container) {} }
                let context = ModelContext(container)
                try MigrationHarness.verifyV1Data(in: context, categories: 1)
                try MigrationHarness.verifyV1Products(in: context)
                let products = try context.fetch(FetchDescriptor<BudgetProduct>())
                #expect(products.count == 2)
                #expect(products.allSatisfy { $0.aliases == [] })
            }

            let snapshot = try #require(store.latestSnapshot())
            #expect(store.snapshots().count == 1)
            #expect(snapshot.version == "1.0.0")
            #expect(snapshot.isPinned)
            #expect(snapshot.category == .pinned)
            #expect(store.readMarker()?.schemaVersion == "2.0.0")

            // Rollback: snapshot-ul fixat restaurat e un store V1 citibil cu SchemaV1 (fără plan).
            let rollbackDir = dir.appending(path: "rollback", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: rollbackDir, withIntermediateDirectories: true)
            let rollbackURL = StoreLocator.storeURL(in: rollbackDir)
            for name in try FileManager.default.contentsOfDirectory(atPath: snapshot.url.path) where name != StoreSnapshot.pinnedMarkerName {
                try FileManager.default.copyItem(at: snapshot.url.appending(path: name), to: rollbackDir.appending(path: name))
            }
            try MigrationHarness.verifyStillReadableAsV1(at: rollbackURL, expectedProducts: 2)

            // A doua deschidere: idempotentă, fără snapshot nou, datele și aliasurile goale rămân.
            do {
                let container = try PersistenceController.openStore(at: url, currentVersion: current,
                                                                    seeder: CategorySeeder(defaults: defaults))
                defer { withExtendedLifetime(container) {} }
                let context = ModelContext(container)
                try MigrationHarness.verifyV1Data(in: context, categories: 1)
                try MigrationHarness.verifyV1Products(in: context)
                #expect(try context.fetch(FetchDescriptor<BudgetProduct>()).allSatisfy { $0.aliases == [] })

                // Aliasuri scrise după migrare.
                let milk = try #require(try context.fetch(FetchDescriptor<BudgetProduct>(
                    predicate: #Predicate { $0.canonicalName == "Lapte Marca Test" })).first)
                milk.aliases = ["Lapte Brand Test 1L", "Lapte Test 2L"]
                try context.save()
            }
            #expect(store.snapshots().count == 1)

            // Redeschidere: aliasurile persistă, restul neschimbat.
            do {
                let container = try PersistenceController.openStore(at: url, currentVersion: current,
                                                                    seeder: CategorySeeder(defaults: defaults))
                defer { withExtendedLifetime(container) {} }
                let context = ModelContext(container)
                let products = try context.fetch(FetchDescriptor<BudgetProduct>(sortBy: [SortDescriptor(\.canonicalName)]))
                #expect(products.map { $0.aliases } == [["Lapte Brand Test 1L", "Lapte Test 2L"], []])
                try MigrationHarness.verifyV1Products(in: context)
            }
            #expect(store.snapshots().count == 1)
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
            try MigrationHarness.createStore(schema: SchemaV1.self, at: url, populate: MigrationHarness.populateV1WithProducts)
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
            // Store-ul nu a fost migrat/modificat: se citește încă direct cu schema V1 (fără plan), datele intacte.
            try MigrationHarness.verifyStillReadableAsV1(at: url, expectedProducts: 2)
        }
    }
}
