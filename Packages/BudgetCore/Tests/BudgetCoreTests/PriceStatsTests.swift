import Foundation
import Testing
@testable import BudgetCore

@Suite("PriceStats")
struct PriceStatsTests {
    let product = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    let other = UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!
    let merchA = UUID(uuidString: "00000000-0000-0000-0000-00000000B001")!
    let merchB = UUID(uuidString: "00000000-0000-0000-0000-00000000B002")!

    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    func day(_ d: Int, month: Int = 3) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: d, hour: 12))!
    }

    func obs(_ minor: Int64, _ d: Int, merchant: UUID? = nil, name: String? = nil,
             product: UUID? = nil, currency: Currency = .ron) -> PriceObservation {
        PriceObservation(
            productID: product ?? self.product, date: day(d),
            unitPrice: Money(minorUnits: minor, currency: currency), merchantID: merchant, merchantName: name)
    }

    // MARK: summary

    @Test func summarySingle() throws {
        let s = try #require(PriceStats.summary(for: product, [obs(459, 1)]))
        #expect(s.count == 1)
        #expect(s.minimum.minorUnits == 459 && s.maximum.minorUnits == 459 && s.average.minorUnits == 459)
        #expect(s.changeFromPrevious == nil)
        #expect(s.changeRatio == nil)
    }

    @Test func summaryNoneIsNil() {
        #expect(PriceStats.summary(for: product, []) == nil)
        #expect(PriceStats.summary(for: product, [obs(100, 1, product: other)]) == nil)
        #expect(PriceStats.summary(for: product, [obs(100, 1, currency: .eur)]) == nil)
    }

    @Test func summaryIncrease() throws {
        let s = try #require(PriceStats.summary(for: product, [obs(500, 5), obs(400, 1), obs(450, 3)]))
        #expect(s.last.unitPrice.minorUnits == 500)
        #expect(s.changeFromPrevious?.minorUnits == 50)
        #expect(s.changeRatio == Decimal(string: "50")! / Decimal(450))
        #expect(s.minimum.minorUnits == 400 && s.maximum.minorUnits == 500)
        #expect(s.count == 3)
    }

    @Test func summaryDecrease() throws {
        let s = try #require(PriceStats.summary(for: product, [obs(1000, 1), obs(750, 2)]))
        #expect(s.changeFromPrevious?.minorUnits == -250)
        #expect(s.changeRatio == Decimal(string: "-0.25"))
    }

    @Test func summaryPreviousZeroHasNoRatio() throws {
        let s = try #require(PriceStats.summary(for: product, [obs(0, 1), obs(300, 2)]))
        #expect(s.changeFromPrevious?.minorUnits == 300)
        #expect(s.changeRatio == nil)
    }

    @Test(arguments: [
        (Int64(100), Int64(101), Int64(100)),  // 100,5 -> 100 (par)
        (Int64(101), Int64(102), Int64(102)),  // 101,5 -> 102 (par)
        (Int64(100), Int64(103), Int64(102)),  // 101,5 -> 102
    ])
    func summaryBankersAverage(a: Int64, b: Int64, expected: Int64) throws {
        let s = try #require(PriceStats.summary(for: product, [obs(a, 1), obs(b, 2)]))
        #expect(s.average.minorUnits == expected)
    }

    @Test func summaryAverageOfThree() throws {
        let s = try #require(PriceStats.summary(for: product, [obs(100, 1), obs(100, 2), obs(101, 3)]))
        #expect(s.average.minorUnits == 100)
        let t = try #require(PriceStats.summary(for: product, [obs(1, 1), obs(2, 2), obs(2, 3)]))
        #expect(t.average.minorUnits == 2)
    }

    @Test func summaryAverageDoesNotOverflow() throws {
        let s = try #require(PriceStats.summary(for: product, [obs(.max, 1), obs(.max, 2)]))
        #expect(s.average.minorUnits == .max)
    }

    @Test func summaryTieSameDateUsesMerchantID() throws {
        let a = obs(300, 4, merchant: merchA, name: "MAGAZIN ALFA")
        let b = obs(350, 4, merchant: merchB, name: "MAGAZIN BETA")
        let s1 = try #require(PriceStats.summary(for: product, [a, b, obs(200, 1)]))
        let s2 = try #require(PriceStats.summary(for: product, [b, obs(200, 1), a]))
        #expect(s1 == s2)
        #expect(s1.last.merchantID == merchB)  // uuid mai mare câștigă ultimul loc
        #expect(s1.changeFromPrevious?.minorUnits == 50)  // 350 - 300
    }

    @Test func summaryIgnoresOtherCurrency() throws {
        let s = try #require(PriceStats.summary(for: product, [obs(100, 1), obs(9999, 2, currency: .eur)]))
        #expect(s.count == 1)
    }

    // MARK: history

    @Test func historyIsDeterministic() {
        let items = [
            obs(300, 3, merchant: merchA), obs(100, 1), obs(200, 3, merchant: merchB),
            obs(250, 3, merchant: merchB), obs(999, 2, product: other),
        ]
        let h1 = PriceStats.history(for: product, items)
        let h2 = PriceStats.history(for: product, items.reversed())
        #expect(h1 == h2)
        #expect(h1.map(\.unitPrice.minorUnits) == [100, 300, 200, 250])
    }

    // MARK: storeComparison

    @Test func storeComparisonCheapestAndLatestName() {
        let items = [
            obs(500, 1, merchant: merchA, name: "MAGAZIN ALFA"),
            obs(450, 5, merchant: merchA, name: "MAGAZIN ALFA SRL 0123 TEST"),
            obs(480, 2, merchant: merchB, name: "MAGAZIN BETA 2341"),
            obs(470, 6, merchant: merchA, name: nil),
        ]
        let r = PriceStats.storeComparison(for: product, items)
        #expect(r.count == 2)
        #expect(r[0].merchantID == merchA)
        #expect(r[0].lastPrice.minorUnits == 470)
        #expect(r[0].merchantName == "MAGAZIN ALFA SRL 0123 TEST")
        #expect(r[0].averagePrice.minorUnits == 473)  // 1420 / 3 = 473,33
        #expect(r[0].count == 3)
        #expect(r[0].isCheapest)
        #expect(r[1].merchantID == merchB && !r[1].isCheapest)
        #expect(r[0].id == merchA.uuidString)
    }

    @Test func storeComparisonTieAllCheapest() {
        let items = [
            obs(300, 1, merchant: merchB, name: "MAGAZIN BETA"),
            obs(300, 2, merchant: merchA, name: "MAGAZIN ALFA"),
            obs(400, 3, merchant: nil),
        ]
        let r = PriceStats.storeComparison(for: product, items)
        #expect(r.map(\.isCheapest) == [true, true, false])
        #expect(r.map(\.merchantName) == ["MAGAZIN ALFA", "MAGAZIN BETA", nil])
    }

    @Test func storeComparisonUnknownMerchant() {
        let r = PriceStats.storeComparison(for: product, [obs(300, 1), obs(280, 2, name: "  ")])
        #expect(r.count == 1)
        #expect(r[0].id == "unknown")
        #expect(r[0].merchantID == nil && r[0].merchantName == nil)
        #expect(r[0].lastPrice.minorUnits == 280)
    }

    @Test func storeComparisonEmpty() {
        #expect(PriceStats.storeComparison(for: product, []).isEmpty)
    }

    // MARK: productsBought

    func line(_ pid: UUID?, _ title: String?, _ total: Int64, _ d: Date,
              qty: Decimal = 1, merchant: UUID? = nil, currency: Currency = .ron) -> ProductLineRecord {
        ProductLineRecord(productID: pid, title: title, lineTotal: Money(minorUnits: total, currency: currency),
                          quantity: qty, date: d, merchantID: merchant)
    }

    var march: MonthPeriod { MonthPeriod(containing: day(10), calendar: calendar) }

    @Test func productsBoughtPeriodBoundaries() {
        let p = march
        let lines = [
            line(product, "Lapte 1L", 100, p.start, merchant: merchA),
            line(product, "Lapte 1L", 200, p.end, qty: 2, merchant: merchA),  // exclus
            line(product, "Lapte 1L", 400, p.start.addingTimeInterval(-1), merchant: merchA),  // exclus
            line(product, "Lapte 1L", 50, p.end.addingTimeInterval(-1), qty: Decimal(string: "0.5")!, merchant: merchA),
        ]
        let r = PriceStats.productsBought(at: merchA, lines, in: p)
        #expect(r.count == 1)
        #expect(r[0].total.minorUnits == 150)
        #expect(r[0].quantity == Decimal(string: "1.5"))
        #expect(r[0].count == 2)
    }

    @Test func productsBoughtFiltersMerchantAndNilMerchant() {
        let lines = [
            line(product, "Pâine", 300, day(2), merchant: merchA),
            line(product, "Pâine", 700, day(3), merchant: nil),
            line(other, "Ouă", 900, day(3), merchant: merchB),
        ]
        let none = PriceStats.productsBought(at: nil, lines, in: march)
        #expect(none.map(\.total.minorUnits) == [700])
        let atAlfa = PriceStats.productsBought(at: merchA, lines, in: march)
        #expect(atAlfa.map(\.total.minorUnits) == [300])
    }

    @Test func productsBoughtLinesWithoutProductAndOrdering() {
        let lines = [
            line(nil, "Reducere", 500, day(1), merchant: merchA),
            line(nil, nil, 100, day(2), merchant: merchA),
            line(product, "Zahăr", 500, day(3), merchant: merchA),
            line(other, "Apă", 900, day(4), merchant: merchA),
            line(other, "Apă", -100, day(5), merchant: merchA),
        ]
        let r = PriceStats.productsBought(at: merchA, lines, in: march)
        #expect(r[0].productID == other && r[0].total.minorUnits == 800)
        // 600 (fără produs) > 500 (Zahăr)
        #expect(r[1].productID == nil && r[1].total.minorUnits == 600 && r[1].title == "Reducere")
        #expect(r[1].id == "none")
        #expect(r[2].productID == product)
    }

    @Test func productsBoughtTieBreaksByTitleThenID() {
        let lines = [
            line(product, "Zahăr", 500, day(1)),
            line(other, "Apă", 500, day(1)),
        ]
        let r = PriceStats.productsBought(at: nil, lines, in: march)
        #expect(r.map(\.title) == ["Apă", "Zahăr"])
    }

    @Test func productsBoughtOmitsZeroTotal() {
        let lines = [
            line(product, "Lapte", 300, day(1)),
            line(product, "Lapte", -300, day(2)),
            line(other, "Pâine", 100, day(2)),
        ]
        let r = PriceStats.productsBought(at: nil, lines, in: march)
        #expect(r.map(\.productID) == [other])
    }

    @Test func productsBoughtIgnoresOtherCurrency() {
        let lines = [
            line(product, "Lapte", 300, day(1)),
            line(product, "Lapte", 9999, day(1), currency: .eur),
        ]
        let r = PriceStats.productsBought(at: nil, lines, in: march)
        #expect(r.count == 1 && r[0].total.minorUnits == 300 && r[0].total.currency == .ron)
    }

    @Test func productsBoughtSaturatesOnOverflow() {
        let lines = [
            line(product, "Lapte", .max, day(1)),
            line(product, "Lapte", 10, day(2)),
            line(other, "Pâine", .min, day(1)),
            line(other, "Pâine", -10, day(2)),
        ]
        let r = PriceStats.productsBought(at: nil, lines, in: march)
        #expect(r.first { $0.productID == product }?.total.minorUnits == .max)
        #expect(r.first { $0.productID == other }?.total.minorUnits == .min)
    }
}
