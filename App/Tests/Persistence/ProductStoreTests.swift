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

    @Test func renameTrimsAndPersists() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let product = addProduct(ctx, name: "Lapte", variant: "1L")
        try ctx.save()

        try store.rename(productID: product.id, canonicalName: "  Lapte Zuzu ", variant: "  1.5%  ")
        #expect(product.canonicalName == "Lapte Zuzu")
        #expect(product.variant == "1.5%")
        try store.rename(productID: product.id, canonicalName: "Lapte", variant: "   ")
        #expect(product.variant == nil)
        let title = try #require(store.products().first?.title)
        #expect(title == "Lapte")
    }

    @Test func renameRejectsEmptyNameAndUnknownProduct() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let product = addProduct(ctx, name: "Lapte")
        try ctx.save()

        #expect(throws: ProductStoreError.emptyName) {
            try store.rename(productID: product.id, canonicalName: "   ", variant: nil)
        }
        #expect(product.canonicalName == "Lapte")
        #expect(throws: ProductStoreError.productNotFound) {
            try store.rename(productID: UUID(), canonicalName: "X", variant: nil)
        }
    }
}
