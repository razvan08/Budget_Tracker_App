import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("Produse (model)")
struct ProductsModelTests {
    private func item(_ title: String) -> ProductListItem {
        ProductListItem(id: UUID(), title: title, categoryID: nil, priceCount: 1, lastPrice: nil, lastDate: nil)
    }

    private func observation(_ seconds: TimeInterval, _ minor: Int64) -> PriceObservation {
        PriceObservation(
            productID: UUID(), date: Date(timeIntervalSince1970: seconds),
            unitPrice: Money(minorUnits: minor), merchantID: nil, merchantName: nil)
    }

    @Test func searchIgnoresCaseAndDiacritics() {
        let items = [item("Pâine Brand B"), item("Lapte Brand A 1 L")]
        #expect(ProductsModel.filter(items, query: "paine").count == 1)
        #expect(ProductsModel.filter(items, query: "LAPTE").count == 1)
        #expect(ProductsModel.filter(items, query: "  ").count == 2)
        #expect(ProductsModel.filter(items, query: "zzz").isEmpty)
    }

    @Test func untitledLinesGetFallbackTitle() {
        let named = ProductSpend(productID: UUID(), title: "Lapte", total: Money(minorUnits: 100), quantity: 1, count: 1)
        let unnamed = ProductSpend(productID: nil, title: nil, total: Money(minorUnits: 100), quantity: 1, count: 1)
        #expect(SpendingModel.productTitle(named) == "Lapte")
        #expect(SpendingModel.productTitle(unnamed) == String(localized: "Linii fără produs"))
    }

    @Test func nearestObservationIsChosen() {
        let history = [observation(0, 100), observation(100, 200), observation(1_000, 300)]
        #expect(ProductPriceChart.nearestIndex(to: nil, in: history) == nil)
        #expect(ProductPriceChart.nearestIndex(to: Date(timeIntervalSince1970: 60), in: history) == 1)
        #expect(ProductPriceChart.nearestIndex(to: Date(timeIntervalSince1970: 900), in: history) == 2)
        #expect(ProductPriceChart.nearestIndex(to: Date(timeIntervalSince1970: 5), in: []) == nil)
    }

    @Test func changeTextAndColor() {
        #expect(ProductDetailModel.percentText(Decimal(string: "0.042") ?? 0).hasPrefix("+"))
        #expect(ProductDetailModel.percentText(Decimal(string: "-0.1") ?? 0).hasPrefix("-"))
    }

    @Test func merchantProductRowsComeFromReceipts() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let merchant = BudgetMerchant(canonicalName: "Magazin Alfa")
        let product = BudgetProduct(canonicalName: "Lapte Brand A")
        context.insert(merchant)
        context.insert(product)
        let tx = BudgetTransaction(amountMinor: 1_500, date: now)
        context.insert(tx)
        tx.merchant = merchant
        let receipt = BudgetReceipt(scannedAt: now)
        context.insert(receipt)
        receipt.transaction = tx
        let item = BudgetReceiptItem(rawText: "LAPTE", totalMinor: 1_500)
        context.insert(item)
        item.receipt = receipt
        item.product = product
        try context.save()

        let model = SpendingModel(calendar: calendar, now: { now })
        model.load(context: context)
        model.loadProducts(context: context)
        let rows = model.productRows(at: merchant.id)
        #expect(rows.count == 1)
        #expect(rows.first?.total.minorUnits == 1_500)
        #expect(model.title(for: .products(merchant.id)) == "Magazin Alfa")
        #expect(model.productRows(at: nil).isEmpty)
        #expect(model.productsError == nil)
    }
}
