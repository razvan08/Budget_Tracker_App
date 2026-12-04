import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("ProductStore")
struct ProductStoreTests {
    private static let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func day(_ offset: Int) -> Date {
        Self.base.addingTimeInterval(TimeInterval(offset) * 86_400)
    }

    private func makeStack() throws -> (container: ModelContainer, context: ModelContext, store: ProductStore) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        return (container, context, ProductStore(context: context))
    }

    private func addProduct(
        _ ctx: ModelContext, name: String, variant: String? = nil
    ) -> BudgetProduct {
        let product = BudgetProduct(canonicalName: name, variant: variant)
        ctx.insert(product)
        return product
    }

    private func addPrice(
        _ ctx: ModelContext, product: BudgetProduct, merchant: BudgetMerchant?, minor: Int64, date: Date
    ) {
        let point = BudgetPricePoint(date: date, unitPriceMinor: minor)
        ctx.insert(point)
        point.product = product
        point.merchant = merchant
    }

    @Test func productsSortedByLastDateThenTitleWithVariantInTitle() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let milk = addProduct(ctx, name: "Lapte", variant: "1.5% 1L")
        let bread = addProduct(ctx, name: "Paine")
        _ = addProduct(ctx, name: "Zahar")
        _ = addProduct(ctx, name: "Ouă")
        addPrice(ctx, product: milk, merchant: nil, minor: 800, date: day(1))
        addPrice(ctx, product: milk, merchant: nil, minor: 899, date: day(5))
        addPrice(ctx, product: bread, merchant: nil, minor: 350, date: day(9))
        try ctx.save()

        let items = try store.products()
        let titles = items.map(\.title)
        #expect(titles == ["Paine", "Lapte 1.5% 1L", "Ouă", "Zahar"])
        let milkItem = try #require(items.first { $0.title == "Lapte 1.5% 1L" })
        #expect(milkItem.priceCount == 2)
        #expect(milkItem.lastPrice?.minorUnits == 899)
        #expect(milkItem.lastDate == day(5))
        let sugar = try #require(items.last)
        #expect(sugar.priceCount == 0)
        #expect(sugar.lastPrice == nil)
        #expect(sugar.lastDate == nil)
    }

    @Test func observationsCarryBothMerchants() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let shopA = BudgetMerchant(canonicalName: "Magazin A")
        let shopB = BudgetMerchant(canonicalName: "Magazin B")
        ctx.insert(shopA)
        ctx.insert(shopB)
        let milk = addProduct(ctx, name: "Lapte")
        let other = addProduct(ctx, name: "Paine")
        addPrice(ctx, product: milk, merchant: shopB, minor: 920, date: day(4))
        addPrice(ctx, product: milk, merchant: shopA, minor: 850, date: day(1))
        addPrice(ctx, product: other, merchant: shopA, minor: 300, date: day(2))
        try ctx.save()

        let found = try store.observations(productID: milk.id)
        #expect(found.count == 2)
        #expect(found.map(\.merchantName) == ["Magazin A", "Magazin B"])
        #expect(found.map(\.unitPrice.minorUnits) == [850, 920])
        #expect(found.first?.merchantID == shopA.id)
        #expect(found.allSatisfy { $0.productID == milk.id })
        #expect(try store.observations(productID: UUID()).isEmpty)
    }

    @Test func productLinesRespectPeriodBoundsAndKeepUnmatchedLines() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let shop = BudgetMerchant(canonicalName: "Magazin A")
        ctx.insert(shop)
        let milk = addProduct(ctx, name: "Lapte", variant: "1L")

        func addReceipt(txDate: Date?, scannedAt: Date, product: BudgetProduct?, total: Int64) {
            let receipt = BudgetReceipt(scannedAt: scannedAt)
            ctx.insert(receipt)
            if let txDate {
                let tx = BudgetTransaction(
                    amountMinor: total, currency: "RON", amountBaseMinor: total,
                    date: txDate, source: .receipt, status: .confirmed)
                ctx.insert(tx)
                tx.merchant = shop
                receipt.transaction = tx
            }
            let item = BudgetReceiptItem(
                rawText: "linie", quantity: 2, unitPriceMinor: total / 2, totalMinor: total, currency: "RON")
            ctx.insert(item)
            item.receipt = receipt
            item.product = product
        }

        let start = day(10)
        let end = day(20)
        addReceipt(txDate: start, scannedAt: day(0), product: milk, total: 1_000)
        addReceipt(txDate: end, scannedAt: day(0), product: milk, total: 2_000)
        addReceipt(txDate: day(15), scannedAt: day(0), product: nil, total: 500)
        addReceipt(txDate: nil, scannedAt: day(12), product: milk, total: 700)
        addReceipt(txDate: nil, scannedAt: day(25), product: milk, total: 900)
        try ctx.save()

        let lines = try store.productLines(from: start, to: end)
        #expect(lines.map(\.lineTotal.minorUnits) == [1_000, 700, 500])
        let first = try #require(lines.first)
        #expect(first.title == "Lapte 1L")
        #expect(first.productID == milk.id)
        #expect(first.quantity == 2)
        #expect(first.merchantID == shop.id)
        let scanned = try #require(lines.dropFirst().first)
        #expect(scanned.date == day(12))
        #expect(scanned.merchantID == nil)
        let unmatched = try #require(lines.last)
        #expect(unmatched.title == nil)
        #expect(unmatched.productID == nil)
    }

    // MARK: - Redenumire și unire (ADR-0004)

    private struct SnapshotBoom: Error {}

    private final class Counter { var value = 0 }

    private func makeStack(snapshot: @escaping @MainActor () throws -> Void)
        throws -> (container: ModelContainer, context: ModelContext, store: ProductStore) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        return (container, context, ProductStore(context: context, premergeSnapshot: snapshot))
    }

    private func addLine(_ ctx: ModelContext, product: BudgetProduct, minor: Int64) {
        let item = BudgetReceiptItem(rawText: "linie sintetica", unitPriceMinor: minor, totalMinor: minor)
        ctx.insert(item)
        item.product = product
    }

    @Test func renameAddsOldTitleAsAlias() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let product = addProduct(ctx, name: "Lapte Demo")
        try ctx.save()

        let result = try store.rename(product.id, canonicalName: "Lapte Alfa", variant: nil)
        #expect(result == .renamed)
        #expect(product.canonicalName == "Lapte Alfa")
        #expect(product.aliases == ["Lapte Demo"])
    }

    @Test func renameToSameKeyIsUnchangedWithoutAlias() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let product = addProduct(ctx, name: "Lapte Demo")
        try ctx.save()

        let result = try store.rename(product.id, canonicalName: "Lapte Demo", variant: nil)
        #expect(result == .unchanged)
        #expect(product.aliases.isEmpty)
    }

    @Test func renameToSameKeyWithDifferentTextAppliesTextWithoutAlias() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let product = addProduct(ctx, name: "LAPTE DEMO")
        try ctx.save()

        let result = try store.rename(product.id, canonicalName: "Lapte Demo", variant: nil)
        #expect(result == .renamed)
        #expect(product.canonicalName == "Lapte Demo")
        #expect(product.aliases.isEmpty)
    }

    @Test func renameConflictWritesNothing() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let product = addProduct(ctx, name: "Lapte Demo")
        let other = addProduct(ctx, name: "Iaurt Alfa")
        try ctx.save()

        let result = try store.rename(product.id, canonicalName: "Iaurt Alfa", variant: nil)
        #expect(result == .conflict(existingID: other.id))
        #expect(product.canonicalName == "Lapte Demo")
        #expect(product.aliases.isEmpty)
        #expect(other.aliases.isEmpty)
    }

    @Test func renameRejectsEmptyNameAndUnknownProduct() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let product = addProduct(ctx, name: "Lapte Demo")
        try ctx.save()
        #expect(throws: ProductStoreError.invalidName) {
            try store.rename(product.id, canonicalName: "  ", variant: nil)
        }
        #expect(throws: ProductStoreError.notFound) {
            try store.rename(UUID(), canonicalName: "Pateu Test", variant: nil)
        }
    }

    @Test func mergeMovesPricesAndLinesKeepsAliasesAndDeletesSources() throws {
        let calls = Counter()
        let (container, ctx, store) = try makeStack(snapshot: { calls.value += 1 })
        defer { withExtendedLifetime(container) {} }
        let target = addProduct(ctx, name: "Lapte Demo")
        let sourceA = addProduct(ctx, name: "Lapte Alfa")
        let sourceB = addProduct(ctx, name: "Lapte Beta")
        sourceB.aliases = ["Lapte Vechi"]
        let cat = BudgetCategory(name: "Alimente")
        ctx.insert(cat)
        sourceA.category = cat
        addPrice(ctx, product: target, merchant: nil, minor: 800, date: day(1))
        addPrice(ctx, product: sourceA, merchant: nil, minor: 850, date: day(2))
        addPrice(ctx, product: sourceA, merchant: nil, minor: 860, date: day(3))
        addPrice(ctx, product: sourceB, merchant: nil, minor: 900, date: day(4))
        addLine(ctx, product: sourceA, minor: 850)
        addLine(ctx, product: sourceB, minor: 900)
        try ctx.save()
        let pointsBefore = try ctx.fetch(FetchDescriptor<BudgetPricePoint>()).count
        let itemsBefore = try ctx.fetch(FetchDescriptor<BudgetReceiptItem>()).count

        let impact = try store.mergeImpact(sources: [sourceA.id, sourceB.id])
        #expect(impact.pricePoints == 3)
        #expect(impact.receiptLines == 2)

        try store.merge(sources: [sourceA.id, sourceB.id], into: target.id)
        #expect(calls.value == 1)
        #expect(try ctx.fetch(FetchDescriptor<BudgetPricePoint>()).count == pointsBefore)
        #expect(try ctx.fetch(FetchDescriptor<BudgetReceiptItem>()).count == itemsBefore)
        let products = try ctx.fetch(FetchDescriptor<BudgetProduct>())
        #expect(products.map(\.id) == [target.id])
        #expect(target.pricePoints.count == 4)
        #expect(target.receiptItems.count == 2)
        #expect(target.category?.id == cat.id)
        #expect(Set(target.aliases) == ["Lapte Alfa", "Lapte Beta", "Lapte Vechi"])
    }

    @Test func mergeKeepsTargetCategory() throws {
        let (container, ctx, store) = try makeStack(snapshot: {})
        defer { withExtendedLifetime(container) {} }
        let target = addProduct(ctx, name: "Lapte Demo")
        let source = addProduct(ctx, name: "Lapte Alfa")
        let targetCat = BudgetCategory(name: "Alimente")
        let sourceCat = BudgetCategory(name: "Altele")
        ctx.insert(targetCat)
        ctx.insert(sourceCat)
        target.category = targetCat
        source.category = sourceCat
        try ctx.save()

        try store.merge(sources: [source.id], into: target.id)
        #expect(target.category?.id == targetCat.id)
    }

    @Test func mergeWithFailedSnapshotWritesNothing() throws {
        let (container, ctx, store) = try makeStack(snapshot: { throw SnapshotBoom() })
        defer { withExtendedLifetime(container) {} }
        let target = addProduct(ctx, name: "Lapte Demo")
        let source = addProduct(ctx, name: "Lapte Alfa")
        addPrice(ctx, product: source, merchant: nil, minor: 850, date: day(2))
        try ctx.save()

        #expect(throws: ProductStoreError.snapshotFailed) {
            try store.merge(sources: [source.id], into: target.id)
        }
        #expect(try ctx.fetch(FetchDescriptor<BudgetProduct>()).count == 2)
        #expect(source.pricePoints.count == 1)
        #expect(target.pricePoints.isEmpty)
        #expect(target.aliases.isEmpty)
    }

    @Test func deleteRemovesProductAndPricesKeepsReceiptLines() throws {
        let calls = Counter()
        let (container, ctx, store) = try makeStack(snapshot: { calls.value += 1 })
        defer { withExtendedLifetime(container) {} }
        let doomed = addProduct(ctx, name: "Lapte Demo")
        let other = addProduct(ctx, name: "Iaurt Alfa")
        addPrice(ctx, product: doomed, merchant: nil, minor: 800, date: day(1))
        addPrice(ctx, product: doomed, merchant: nil, minor: 850, date: day(2))
        addPrice(ctx, product: other, merchant: nil, minor: 500, date: day(3))
        addLine(ctx, product: doomed, minor: 800)
        addLine(ctx, product: other, minor: 500)
        try ctx.save()
        let doomedID = doomed.id
        let itemsBefore = try ctx.fetch(FetchDescriptor<BudgetReceiptItem>()).count

        let impact = try store.deleteImpact(doomedID)
        #expect(impact.pricePoints == 2)
        #expect(impact.receiptLines == 1)

        try store.delete(doomedID)
        #expect(calls.value == 1)
        let products = try ctx.fetch(FetchDescriptor<BudgetProduct>())
        #expect(products.map(\.id) == [other.id])
        let points = try ctx.fetch(FetchDescriptor<BudgetPricePoint>())
        #expect(points.count == 1)
        #expect(points.allSatisfy { $0.product?.id == other.id })
        let items = try ctx.fetch(FetchDescriptor<BudgetReceiptItem>())
        #expect(items.count == itemsBefore)
        #expect(items.filter { $0.product == nil }.count == 1)
        #expect(other.pricePoints.count == 1)
        #expect(other.receiptItems.count == 1)
    }

    @Test func deleteWithFailedSnapshotWritesNothing() throws {
        let (container, ctx, store) = try makeStack(snapshot: { throw SnapshotBoom() })
        defer { withExtendedLifetime(container) {} }
        let product = addProduct(ctx, name: "Lapte Demo")
        addPrice(ctx, product: product, merchant: nil, minor: 850, date: day(2))
        addLine(ctx, product: product, minor: 850)
        try ctx.save()

        #expect(throws: ProductStoreError.snapshotFailed) {
            try store.delete(product.id)
        }
        #expect(try ctx.fetch(FetchDescriptor<BudgetProduct>()).count == 1)
        #expect(try ctx.fetch(FetchDescriptor<BudgetPricePoint>()).count == 1)
        #expect(product.receiptItems.count == 1)
    }

    @Test func deleteUnknownProductThrowsNotFoundBeforeSnapshot() throws {
        let calls = Counter()
        let (container, _, store) = try makeStack(snapshot: { calls.value += 1 })
        defer { withExtendedLifetime(container) {} }
        #expect(throws: ProductStoreError.notFound) { try store.delete(UUID()) }
        #expect(throws: ProductStoreError.notFound) { _ = try store.deleteImpact(UUID()) }
        #expect(calls.value == 0)
    }

    @Test func mergeIntoSelfIsRefusedBeforeSnapshot() throws {
        let calls = Counter()
        let (container, ctx, store) = try makeStack(snapshot: { calls.value += 1 })
        defer { withExtendedLifetime(container) {} }
        let product = addProduct(ctx, name: "Lapte Demo")
        try ctx.save()

        #expect(throws: ProductStoreError.mergeIntoSelf) {
            try store.merge(sources: [product.id], into: product.id)
        }
        #expect(calls.value == 0)
        #expect(try ctx.fetch(FetchDescriptor<BudgetProduct>()).count == 1)
    }
}
