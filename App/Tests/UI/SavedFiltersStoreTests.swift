import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("SavedFiltersStore și export pe filtru")
struct SavedFiltersStoreTests {
    private func tempFile() -> (URL, cleanUp: () -> Void) {
        let dir = FileManager.default.temporaryDirectory.appending(path: "savedfilters-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        return (dir.appending(path: "SavedFilters/saved-filters.json"), { try? FileManager.default.removeItem(at: dir) })
    }

    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func saveAndReload() throws {
        let (url, cleanUp) = tempFile()
        defer { cleanUp() }
        let store = SavedFiltersStore(fileURL: url)
        #expect(store.items.isEmpty && !store.isReadOnly)
        let id = UUID()
        try store.save(name: "  Mâncare   luna asta ", filter: TransactionFilter(period: .thisMonth), id: id, now: t0)
        #expect(store.items.map(\.name) == ["Mâncare luna asta"])

        let reloaded = SavedFiltersStore(fileURL: url)
        #expect(reloaded.items.count == 1)
        #expect(reloaded.items.first?.id == id)
        #expect(reloaded.items.first?.filter.period == .thisMonth)
        #expect(reloaded.match(for: TransactionFilter(period: .thisMonth))?.id == id)
        #expect(reloaded.match(for: TransactionFilter()) == nil)
    }

    @Test func renameDeleteAndErrors() throws {
        let (url, cleanUp) = tempFile()
        defer { cleanUp() }
        let store = SavedFiltersStore(fileURL: url)
        let a = try store.save(name: "Alfa", filter: TransactionFilter(query: "x"))
        try store.save(name: "Beta", filter: TransactionFilter(query: "y"))
        #expect(throws: SavedFiltersStoreError.invalid(.duplicateName)) { try store.save(name: "alfa", filter: TransactionFilter()) }
        #expect(throws: SavedFiltersStoreError.invalid(.emptyName)) { try store.save(name: "   ", filter: TransactionFilter()) }
        #expect(throws: SavedFiltersStoreError.invalid(.nameTooLong)) {
            try store.save(name: String(repeating: "a", count: 41), filter: TransactionFilter())
        }
        try store.rename(id: a.id, to: "Gamma")
        try store.delete(id: store.items[1].id)
        #expect(SavedFiltersStore(fileURL: url).items.map(\.name) == ["Gamma"])
        #expect(throws: SavedFiltersStoreError.invalid(.notFound)) { try store.delete(id: UUID()) }
    }

    @Test func limitReached() throws {
        let (url, cleanUp) = tempFile()
        defer { cleanUp() }
        let store = SavedFiltersStore(fileURL: url)
        for i in 1...SavedFilterList.maxItems { try store.save(name: "Filtru \(i)", filter: TransactionFilter()) }
        #expect(throws: SavedFiltersStoreError.invalid(.limitReached)) { try store.save(name: "Prea mult", filter: TransactionFilter()) }
    }

    @Test(arguments: ["{\"version\":2,\"items\":[]}", "nu e json"])
    func unknownDataIsReadOnlyAndNotOverwritten(_ raw: String) throws {
        let (url, cleanUp) = tempFile()
        defer { cleanUp() }
        let original = Data(raw.utf8)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try original.write(to: url)
        let store = SavedFiltersStore(fileURL: url)
        #expect(store.isReadOnly)
        #expect(store.items.isEmpty)
        #expect(throws: SavedFiltersStoreError.readOnly) { try store.save(name: "Nou", filter: TransactionFilter()) }
        #expect(throws: SavedFiltersStoreError.readOnly) { try store.rename(id: UUID(), to: "X") }
        #expect(throws: SavedFiltersStoreError.readOnly) { try store.delete(id: UUID()) }
        #expect(throws: SavedFiltersStoreError.readOnly) { try store.move(fromOffsets: IndexSet(integer: 0), toOffset: 1) }
        #expect(try Data(contentsOf: url) == original)
    }

    // MARK: export pe filtru

    @Test func exportContainsOnlyFilteredTransactions() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        defer { withExtendedLifetime(container) {} }
        let ctx = ModelContext(container)
        let food = BudgetCategory(name: "Mâncare")
        let fun = BudgetCategory(name: "Distracție")
        ctx.insert(food)
        ctx.insert(fun)
        let a = BudgetTransaction(amountMinor: 1000, date: t0, rawMerchant: "Magazin Test")
        let b = BudgetTransaction(amountMinor: 2000, date: t0.addingTimeInterval(60), rawMerchant: "Cinema Demo")
        let c = BudgetTransaction(amountMinor: 3000, date: t0.addingTimeInterval(120), rawMerchant: "Fără Categorie SRL")
        for t in [a, b, c] { ctx.insert(t) }
        a.category = food
        b.category = fun
        try ctx.save()

        var filter = TransactionFilter()
        filter.categoryIDs = [food.id]
        let rows = try CSVExportService.rows(from: ctx, matching: filter, now: t0, calendar: Calendar(identifier: .gregorian))
        #expect(rows.count == 1)
        #expect(rows.first?.merchant == "Magazin Test")

        var uncategorized = TransactionFilter()
        uncategorized.includeUncategorized = true
        let none = try CSVExportService.rows(from: ctx, matching: uncategorized, now: t0, calendar: Calendar(identifier: .gregorian))
        #expect(none.map(\.merchant) == ["Fără Categorie SRL"])

        let all = try CSVExportService.rows(from: ctx, matching: TransactionFilter(), now: t0, calendar: Calendar(identifier: .gregorian))
        #expect(all.count == 3)

        let data = try CSVExportService.export(context: ctx, matching: filter, now: t0, calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(identifier: "UTC")!)
        let text = String(decoding: data.dropFirst(3), as: UTF8.self)
        #expect(text.contains("Magazin Test"))
        #expect(!text.contains("Cinema Demo"))
    }
}
