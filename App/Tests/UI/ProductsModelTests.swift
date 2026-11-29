import BudgetCore
import Foundation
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
        let up = Money(minorUnits: 50)
        #expect(ProductDetailModel.changeColor(up) == Neon.red)
        #expect(ProductDetailModel.changeColor(Money(minorUnits: -50)) == Neon.cyan)
    }
}
