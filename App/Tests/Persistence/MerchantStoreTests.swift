import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("MerchantStore")
struct MerchantStoreTests {
    private func makeStack() throws -> (container: ModelContainer, context: ModelContext, store: MerchantStore) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        return (container, context, MerchantStore(context: context))
    }

    private func makeMerchant(_ ctx: ModelContext, _ name: String, aliases: [String] = []) -> BudgetMerchant {
        let m = BudgetMerchant(canonicalName: name, aliases: aliases)
        ctx.insert(m)
        return m
    }

    private func makeTransaction(_ ctx: ModelContext, merchant: BudgetMerchant?, raw: String? = nil) -> BudgetTransaction {
        let tx = BudgetTransaction(amountMinor: 1_500, source: .applePay, rawMerchant: raw)
        ctx.insert(tx)
        tx.merchant = merchant
        return tx
    }

    @Test func allIsSortedByName() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        _ = makeMerchant(ctx, "Zeta Test")
        _ = makeMerchant(ctx, "Alfa Test")
        _ = makeMerchant(ctx, "Magazin 10 Test")
        _ = makeMerchant(ctx, "Magazin 2 Test")
        try ctx.save()
        #expect(try store.all().map(\.canonicalName) == ["Alfa Test", "Magazin 2 Test", "Magazin 10 Test", "Zeta Test"])
    }

    @Test func updateSetsNameAliasesAndDefaultCategory() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let m = makeMerchant(ctx, "Vechi Test")
        let cat = BudgetCategory(name: "Categorie Test")
        ctx.insert(cat)
        try ctx.save()
        try store.update(m, name: "  Nou Test  ", aliases: ["NOU TEST SRL", "Alias Test"], defaultCategoryID: cat.id)
        #expect(m.canonicalName == "Nou Test")
        #expect(m.aliases.contains("Alias Test"))
        #expect(m.defaultCategory?.id == cat.id)
        try store.update(m, name: "Nou Test", aliases: [], defaultCategoryID: nil)
        #expect(m.aliases.isEmpty)
        #expect(m.defaultCategory == nil)
    }

    @Test func updateRejectsDuplicateNormalizedName() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        _ = makeMerchant(ctx, "Cofetăria Test")
        let other = makeMerchant(ctx, "Altceva Test")
        try ctx.save()
        #expect(throws: MerchantStoreError.duplicateName) {
            try store.update(other, name: "COFETARIA TEST", aliases: [], defaultCategoryID: nil)
        }
        #expect(other.canonicalName == "Altceva Test")
    }

    @Test func updateRejectsEmptyNameAndUnknownCategory() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let m = makeMerchant(ctx, "Unu Test")
        try ctx.save()
        #expect(throws: MerchantStoreError.invalidName) {
            try store.update(m, name: "   ", aliases: [], defaultCategoryID: nil)
        }
        #expect(throws: MerchantStoreError.categoryNotFound) {
            try store.update(m, name: "Unu Test", aliases: [], defaultCategoryID: UUID())
        }
        #expect(m.canonicalName == "Unu Test")
    }

    @Test func mergeMovesRelationsAndAliasesThenDeletesSource() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let target = makeMerchant(ctx, "Țintă Test", aliases: ["Alias Țintă"])
        let source = makeMerchant(ctx, "Sursă Test", aliases: ["Alias Sursă"])
        let cat = BudgetCategory(name: "Categorie Test")
        ctx.insert(cat)
        source.defaultCategory = cat
        let tx = makeTransaction(ctx, merchant: source, raw: "SURSA TEST 1")
        let rule = BudgetRecurringRule(expectedAmountMinor: 2_000)
        ctx.insert(rule); rule.merchant = source
        let price = BudgetPricePoint(unitPriceMinor: 300)
        ctx.insert(price); price.merchant = source
        let budget = BudgetLimit(scope: .merchant, limitMinor: 10_000)
        ctx.insert(budget); budget.merchant = source
        try ctx.save()

        try store.merge(source, into: target)

        #expect(tx.merchant?.id == target.id)
        #expect(tx.rawMerchant == "SURSA TEST 1")
        #expect(rule.merchant?.id == target.id)
        #expect(price.merchant?.id == target.id)
        #expect(budget.merchant?.id == target.id)
        #expect(target.aliases.contains("Alias Țintă"))
        #expect(target.aliases.contains("Sursă Test"))
        #expect(target.aliases.contains("Alias Sursă"))
        #expect(target.defaultCategory?.id == cat.id)
        #expect(try ctx.fetch(FetchDescriptor<BudgetMerchant>()).count == 1)
        #expect(try ctx.fetch(FetchDescriptor<BudgetLimit>()).count == 1)
        #expect(store.transactionCount(of: target) == 1)
    }

    @Test func mergeKeepsTargetDefaultCategory() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let target = makeMerchant(ctx, "Țintă Test")
        let source = makeMerchant(ctx, "Sursă Test")
        let catT = BudgetCategory(name: "Cat Țintă")
        let catS = BudgetCategory(name: "Cat Sursă")
        ctx.insert(catT); ctx.insert(catS)
        target.defaultCategory = catT
        source.defaultCategory = catS
        try ctx.save()
        try store.merge(source, into: target)
        #expect(target.defaultCategory?.id == catT.id)
    }

    @Test func mergeIntoSelfThrows() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let m = makeMerchant(ctx, "Unu Test")
        try ctx.save()
        #expect(throws: MerchantStoreError.cannotMergeIntoSelf) {
            try store.merge(m, into: m)
        }
        #expect(try ctx.fetch(FetchDescriptor<BudgetMerchant>()).count == 1)
    }

    @Test func deleteKeepsTransactionsAndCascadesBudgets() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let m = makeMerchant(ctx, "Șters Test")
        let tx = makeTransaction(ctx, merchant: m, raw: "Sters Test POS")
        let budget = BudgetLimit(scope: .merchant, limitMinor: 10_000)
        ctx.insert(budget); budget.merchant = m
        try ctx.save()
        #expect(store.transactionCount(of: m) == 1)

        try store.delete(m)

        #expect(tx.merchant == nil)
        #expect(tx.rawMerchant == "Sters Test POS")
        #expect(try ctx.fetch(FetchDescriptor<BudgetTransaction>()).count == 1)
        #expect(try ctx.fetch(FetchDescriptor<BudgetLimit>()).isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<BudgetMerchant>()).isEmpty)
    }
}
