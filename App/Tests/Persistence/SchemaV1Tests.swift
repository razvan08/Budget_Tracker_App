// fixtures: mărci reale permise — fixture istoric, anterior regulii — de convertit la nume inventate (ROADMAP M7)
import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@Suite("SchemaV1")
struct SchemaV1Tests {
    private func makeStack() throws -> (container: ModelContainer, context: ModelContext) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        return (container, ModelContext(container))
    }

    @Test func insertFetchEachModel() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let cat = BudgetCategory(name: "Mâncare")
        let merchant = BudgetMerchant(canonicalName: "Kaufland", aliases: ["KAUFLAND 123"])
        merchant.defaultCategory = cat
        let tx = BudgetTransaction(amountMinor: 1250, rawMerchant: "KAUFLAND 123")
        tx.merchant = merchant; tx.category = cat
        let receipt = BudgetReceipt(ocrText: "lapte 1,25")
        tx.receipt = receipt
        let product = BudgetProduct(canonicalName: "Lapte")
        let item = BudgetReceiptItem(rawText: "LAPTE", quantity: Decimal(string: "1.5")!, unitPriceMinor: 500, totalMinor: 750)
        item.receipt = receipt; item.product = product
        let price = BudgetPricePoint(unitPriceMinor: 500)
        price.product = product; price.merchant = merchant
        let budget = BudgetLimit(month: "2026-11", scope: .category, limitMinor: 100_000)
        budget.category = cat
        let rule = BudgetRecurringRule(expectedAmountMinor: 4999, cadence: .monthly)
        rule.merchant = merchant
        let tag = BudgetTag(name: "vacanță")
        tx.tags = [tag]
        let split = BudgetTransactionSplit(amountMinor: 500, note: "parte")
        split.transaction = tx; split.category = cat
        let stored = StoredCategorizationRule(pattern: "kaufland", kindRaw: "prefix", priority: 5)
        stored.category = cat
        for m in [cat, merchant, tx, receipt, product, item, price, budget, rule, tag, split, stored] as [any PersistentModel] {
            ctx.insert(m)
        }
        try ctx.save()

        #expect(try ctx.fetchCount(FetchDescriptor<BudgetCategory>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetMerchant>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetTransaction>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetTransactionSplit>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetReceiptItem>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetPricePoint>()) == 1)
        let fetched = try #require(try ctx.fetch(FetchDescriptor<BudgetTransaction>()).first)
        #expect(fetched.merchant?.canonicalName == "Kaufland")
        #expect(fetched.merchant?.aliases == ["KAUFLAND 123"])
        #expect(fetched.tags.first?.transactions.count == 1)
        #expect(fetched.receipt?.items.first?.quantity == Decimal(string: "1.5")!)
        #expect(fetched.source == .manual && fetched.status == .confirmed)
        #expect(cat.transactions.count == 1)
    }

    @Test func defaultsAndBudgetThresholds() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let b = BudgetLimit(limitMinor: 1)
        ctx.insert(b)
        try ctx.save()
        #expect(b.month == nil)
        #expect(b.alertThresholds == [80, 100])
        #expect(b.scope == .total)
    }

    @Test func largeInt64RoundTrip() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let big = Int64.max - 7
        ctx.insert(BudgetTransaction(amountMinor: big, amountBaseMinor: Int64.min + 3))
        try ctx.save()
        let back = try #require(try ctx.fetch(FetchDescriptor<BudgetTransaction>()).first)
        #expect(back.amountMinor == big)
        #expect(back.amountBaseMinor == Int64.min + 3)
    }

    @Test func deletingParentNullifiesChildren() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let parent = BudgetCategory(name: "Transport")
        let child = BudgetCategory(name: "Benzină")
        child.parent = parent
        ctx.insert(parent); ctx.insert(child)
        try ctx.save()
        #expect(parent.children.count == 1)

        ctx.delete(parent)
        try ctx.save()
        let remaining = try ctx.fetch(FetchDescriptor<BudgetCategory>())
        #expect(remaining.count == 1)
        #expect(remaining.first?.parent == nil)
    }

    @Test func deletingTransactionCascadesSplitsButKeepsReceipt() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let tx = BudgetTransaction(amountMinor: 1000)
        let receipt = BudgetReceipt()
        tx.receipt = receipt
        for i in 0..<2 {
            let s = BudgetTransactionSplit(amountMinor: Int64(500 + i))
            s.transaction = tx
            ctx.insert(s)
        }
        ctx.insert(tx); ctx.insert(receipt)
        try ctx.save()
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetTransactionSplit>()) == 2)

        ctx.delete(tx)
        try ctx.save()
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetTransactionSplit>()) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetReceipt>()) == 1)
        #expect(receipt.transaction == nil)
    }

    @Test func deletingReceiptCascadesItemsAndProductCascadesPricePoints() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let receipt = BudgetReceipt()
        let item = BudgetReceiptItem(rawText: "pâine")
        item.receipt = receipt
        let product = BudgetProduct(canonicalName: "Pâine")
        let pp = BudgetPricePoint(unitPriceMinor: 650)
        pp.product = product
        item.product = product
        for m in [receipt, item, product, pp] as [any PersistentModel] { ctx.insert(m) }
        try ctx.save()

        ctx.delete(receipt)
        try ctx.save()
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetReceiptItem>()) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetProduct>()) == 1)

        ctx.delete(product)
        try ctx.save()
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetPricePoint>()) == 0)
    }

    @Test func deletingCategoryNullifiesTransactions() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let cat = BudgetCategory(name: "Altele")
        let tx = BudgetTransaction(amountMinor: 1)
        tx.category = cat
        ctx.insert(cat); ctx.insert(tx)
        try ctx.save()
        ctx.delete(cat)
        try ctx.save()
        #expect(tx.category == nil)
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetTransaction>()) == 1)
    }

    @Test func storedRuleConvertsToCore() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let cat = BudgetCategory(name: "Mâncare")
        let rule = StoredCategorizationRule(pattern: "lidl", kindRaw: "prefix", priority: 3,
                                            minAmountMinor: 100, maxAmountMinor: 9_999, currency: "RON")
        rule.category = cat
        ctx.insert(cat); ctx.insert(rule)
        try ctx.save()

        let core = try #require(rule.toCore())
        #expect(core.id == rule.id && core.categoryID == cat.id)
        #expect(core.kind == .prefix && core.priority == 3)
        #expect(core.minAmount == Money(minorUnits: 100, currency: .ron))
        #expect(core.maxAmount == Money(minorUnits: 9_999, currency: .ron))

        rule.kindRaw = "necunoscut"
        #expect(rule.toCore() == nil)
    }

    @Test func fileBackedStoreReopens() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "store-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = StoreLocator.storeURL(in: dir)
        do {
            let container = try PersistenceController.makeContainer(url: url)
            let ctx = ModelContext(container)
            ctx.insert(BudgetTransaction(amountMinor: 4242))
            try ctx.save()
            withExtendedLifetime(container) {}
        }
        let container2 = try PersistenceController.makeContainer(url: url)
        defer { withExtendedLifetime(container2) {} }
        let ctx2 = ModelContext(container2)
        #expect(try ctx2.fetch(FetchDescriptor<BudgetTransaction>()).first?.amountMinor == 4242)
    }

    @Test func deletingCategoryCascadesItsBudgetsOnly() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let cat = BudgetCategory(name: "Mâncare")
        let catBudget = BudgetLimit(scope: .category, limitMinor: 50_000)
        catBudget.category = cat
        let total = BudgetLimit(scope: .total, limitMinor: 200_000)
        ctx.insert(cat); ctx.insert(catBudget); ctx.insert(total)
        try ctx.save()

        ctx.delete(cat)
        try ctx.save()
        let left = try ctx.fetch(FetchDescriptor<BudgetLimit>())
        #expect(left.count == 1)
        #expect(left.first?.scope == .total)
    }

    @Test func deletingMerchantCascadesItsBudgets() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let m = BudgetMerchant(canonicalName: "Lidl")
        let b = BudgetLimit(scope: .merchant, limitMinor: 10_000)
        b.merchant = m
        ctx.insert(m); ctx.insert(b)
        try ctx.save()
        ctx.delete(m)
        try ctx.save()
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetLimit>()) == 0)
    }

    @Test func sourceRawValuesMatchBudgetCore() {
        #expect(Set(Budget.TransactionSource.allCases.map { $0.rawValue }) == Set(BudgetCore.TransactionSource.allCases.map { $0.rawValue }))
        for s in Budget.TransactionSource.allCases { #expect(Budget.TransactionSource(core: s.core) == s) }
    }
}
