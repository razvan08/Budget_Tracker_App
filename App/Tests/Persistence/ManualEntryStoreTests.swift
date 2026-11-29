import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("ManualEntryStore")
struct ManualEntryStoreTests {
    private func makeStack() throws -> (container: ModelContainer, context: ModelContext, store: ManualEntryStore) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        return (container, context, ManualEntryStore(context: context))
    }

    private func draft(_ minor: Int64 = 2_550, merchant: String = "Magazin Test", category: UUID? = nil,
                       date: Date = Date(timeIntervalSince1970: 1_700_000_000), note: String? = nil) -> ManualExpenseDraft {
        ManualExpenseDraft(amount: Money(minorUnits: minor), merchantName: merchant,
                           categoryID: category, date: date, note: note)
    }

    private func makeCategory(_ ctx: ModelContext, name: String = "Test", sortOrder: Int = 0,
                              parent: BudgetCategory? = nil) -> BudgetCategory {
        let c = BudgetCategory(name: name, sortOrder: sortOrder)
        ctx.insert(c)
        c.parent = parent
        return c
    }

    @Test func createsExpenseWithNewMerchant() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let cat = makeCategory(ctx)
        let tx = try store.createExpense(draft(category: cat.id, note: "  test  "))
        #expect(tx.amountMinor == 2_550)
        #expect(tx.amountBaseMinor == 2_550)
        #expect(tx.currency == "RON")
        #expect(tx.source == TransactionSource.manual)
        #expect(tx.status == TransactionStatus.confirmed)
        #expect(tx.rawMerchant == "Magazin Test")
        #expect(tx.note == "test")
        #expect(tx.category?.id == cat.id)
        #expect(tx.merchant?.canonicalName == "Magazin Test")
        #expect(try ctx.fetch(FetchDescriptor<BudgetMerchant>()).count == 1)
    }

    @Test func matchesExistingMerchantByAliasIgnoringCaseAndDiacritics() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let existing = BudgetMerchant(canonicalName: "Cofetăria Test", aliases: ["Dulcele Exemplu"])
        ctx.insert(existing)
        try ctx.save()
        let a = try store.createExpense(draft(merchant: "COFETARIA TEST"))
        let b = try store.createExpense(draft(merchant: "dulcele exemplu"))
        #expect(a.merchant?.id == existing.id)
        #expect(b.merchant?.id == existing.id)
        #expect(try ctx.fetch(FetchDescriptor<BudgetMerchant>()).count == 1)
    }

    @Test func emptyMerchantNameMeansNoMerchant() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let tx = try store.createExpense(draft(merchant: "   \n "))
        #expect(tx.merchant == nil)
        #expect(tx.rawMerchant == nil)
        #expect(try ctx.fetch(FetchDescriptor<BudgetMerchant>()).isEmpty)
    }

    @Test func learnsDefaultCategoryOnlyWhenMissing() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let first = makeCategory(ctx, name: "Prima")
        let second = makeCategory(ctx, name: "A doua", sortOrder: 1)
        let tx1 = try store.createExpense(draft(category: first.id))
        #expect(tx1.merchant?.defaultCategory?.id == first.id)
        let tx2 = try store.createExpense(draft(category: second.id))
        #expect(tx2.merchant?.id == tx1.merchant?.id)
        #expect(tx2.merchant?.defaultCategory?.id == first.id)
    }

    @Test func updateChangesFieldsAndUpdatedAt() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let cat = makeCategory(ctx)
        let tx = try store.createExpense(draft())
        let before = tx.updatedAt
        tx.updatedAt = Date(timeIntervalSince1970: 0)
        let newDate = Date(timeIntervalSince1970: 1_710_000_000)
        try store.updateExpense(tx, with: draft(9_900, merchant: "Alt Magazin", category: cat.id, date: newDate, note: ""))
        #expect(tx.amountMinor == 9_900)
        #expect(tx.amountBaseMinor == 9_900)
        #expect(tx.date == newDate)
        #expect(tx.note == nil)
        #expect(tx.category?.id == cat.id)
        #expect(tx.merchant?.canonicalName == "Alt Magazin")
        #expect(tx.updatedAt > Date(timeIntervalSince1970: 0))
        #expect(before <= tx.updatedAt)
    }

    @Test func updateKeepsBaseAmountWhenAmountAndCurrencyUnchanged() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let usd = Currency(rawValue: "USD")
        let tx = BudgetTransaction(amountMinor: 1_000, currency: "USD", amountBaseMinor: 4_650,
                                   date: Date(timeIntervalSince1970: 1_700_000_000),
                                   source: .manual, status: .confirmed)
        ctx.insert(tx)
        try ctx.save()
        let d = ManualExpenseDraft(amount: Money(minorUnits: 1_000, currency: usd), merchantName: "",
                                   categoryID: nil, date: tx.date, note: "doar nota")
        try store.updateExpense(tx, with: d)
        #expect(tx.note == "doar nota")
        #expect(tx.amountBaseMinor == 4_650)
        // Schimbarea sumei recalculează baza (placeholder până la M6: baza = suma).
        let d2 = ManualExpenseDraft(amount: Money(minorUnits: 2_000, currency: usd), merchantName: "",
                                    categoryID: nil, date: tx.date, note: nil)
        try store.updateExpense(tx, with: d2)
        #expect(tx.amountBaseMinor == 2_000)
    }

    @Test func updateKeepsOriginalRawMerchantWhenNameIsEquivalent() throws {
        let (container, _, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let tx = try store.createExpense(draft(merchant: "Magazin Test"))
        tx.rawMerchant = "MAGAZIN TEST SRL 0123"  // sursă import
        let merchant = try #require(tx.merchant)
        // Același comerciant, scris diferit (case/diacritice) -> rawMerchant rămâne.
        try store.updateExpense(tx, with: draft(merchant: "magazin  TEST"))
        #expect(tx.merchant?.id == merchant.id)
        #expect(tx.rawMerchant == "MAGAZIN TEST SRL 0123")
        // Nume diferit -> rawMerchant înlocuit.
        try store.updateExpense(tx, with: draft(merchant: "Alt Magazin"))
        #expect(tx.rawMerchant == "Alt Magazin")
        #expect(tx.merchant?.id != merchant.id)
    }

    @Test func punctuationOnlyMerchantMeansNoMerchant() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let tx = try store.createExpense(draft(merchant: " ... -- "))
        #expect(tx.merchant == nil)
        #expect(tx.rawMerchant == nil)
        #expect(try ctx.fetch(FetchDescriptor<BudgetMerchant>()).isEmpty)
    }

    /// Nu putem forța `save()` să pice în mod sigur într-un store in-memory, deci ramura de `rollback`
    /// nu e exercitată direct; verificăm măcar că o operație reușită nu lasă modificări nesalvate.
    @Test func successfulOperationsLeaveNoPendingChanges() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let tx = try store.createExpense(draft())
        #expect(!ctx.hasChanges)
        try store.updateExpense(tx, with: draft(100, merchant: "Altul"))
        #expect(!ctx.hasChanges)
        try store.delete(tx)
        #expect(!ctx.hasChanges)
    }

    @Test func deleteRemovesTransactionButKeepsMerchant() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let tx = try store.createExpense(draft())
        try store.delete(tx)
        #expect(try ctx.fetch(FetchDescriptor<BudgetTransaction>()).isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<BudgetMerchant>()).count == 1)
    }

    @Test func candidatesReportUseCountAndLastUsed() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let cat = makeCategory(ctx)
        let d1 = Date(timeIntervalSince1970: 1_700_000_000)
        let d2 = Date(timeIntervalSince1970: 1_705_000_000)
        _ = try store.createExpense(draft(merchant: "Alfa Test", category: cat.id, date: d2))
        _ = try store.createExpense(draft(merchant: "alfa test", date: d1))
        _ = try store.createExpense(draft(merchant: "Beta Test", date: d1))
        let candidates = try store.merchantCandidates()
        #expect(candidates.count == 2)
        let alfa = try #require(candidates.first { $0.name == "Alfa Test" })
        #expect(alfa.useCount == 2)
        #expect(alfa.lastUsed == d2)
        #expect(alfa.defaultCategoryID == cat.id)
        let beta = try #require(candidates.first { $0.name == "Beta Test" })
        #expect(beta.useCount == 1)
        #expect(beta.defaultCategoryID == nil)
    }

    @Test func categoriesForPickerIsHierarchical() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let p2 = makeCategory(ctx, name: "P2", sortOrder: 2)
        let p1 = makeCategory(ctx, name: "P1", sortOrder: 1)
        _ = makeCategory(ctx, name: "P1-b", sortOrder: 2, parent: p1)
        _ = makeCategory(ctx, name: "P1-a", sortOrder: 1, parent: p1)
        _ = makeCategory(ctx, name: "P2-a", sortOrder: 1, parent: p2)
        try ctx.save()
        #expect(try store.categoriesForPicker().map(\.name) == ["P1", "P1-a", "P1-b", "P2", "P2-a"])
    }

    @Test func rulesEngineBuiltFromStoredRules() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let cat = makeCategory(ctx)
        let rule = StoredCategorizationRule(pattern: "zzz test", kindRaw: "contains")
        ctx.insert(rule)
        rule.category = cat
        ctx.insert(StoredCategorizationRule(pattern: "fără categorie")) // ignorată de toCore()
        try ctx.save()
        let engine = try store.rulesEngine()
        #expect(engine.categorize(merchant: "Zzz Test Shop", amount: nil)?.categoryID == cat.id)
    }
}
