// fixtures: mărci reale permise — fixture istoric, anterior regulii — de convertit la nume inventate (ROADMAP M7)
import Foundation
import Testing
@testable import BudgetCore

@Suite("TransactionQuery")
struct TransactionQueryTests {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        return c
    }()

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0, _ s: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: s))!
    }

    static func uuid(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))!
    }

    static func row(
        _ n: Int, _ minor: Int64, _ date: Date, merchant: String? = nil, raw: String? = nil,
        categoryID: UUID? = nil, category: String? = nil, note: String? = nil, currency: Currency = .ron
    ) -> TransactionRow {
        TransactionRow(
            id: uuid(n), amount: Money(minorUnits: minor, currency: currency), date: date,
            merchantName: merchant, rawMerchant: raw, categoryID: categoryID, categoryName: category, note: note)
    }

    static let now = date(2026, 3, 15)

    // MARK: Perioade

    @Test func thisMonthBoundaries() throws {
        let r = try #require(DatePeriod.thisMonth.range(now: Self.now, calendar: Self.calendar))
        #expect(r.lowerBound == Self.date(2026, 3, 1, 0, 0, 0))
        #expect(r.contains(Self.date(2026, 3, 31, 23, 59, 59)))
        #expect(!r.contains(Self.date(2026, 4, 1, 0, 0, 0)))
        #expect(!r.contains(Self.date(2026, 2, 28, 23, 59, 59)))
    }

    @Test func lastMonthAcrossYearAndLeap() throws {
        let jan = try #require(DatePeriod.lastMonth.range(now: Self.date(2026, 1, 10), calendar: Self.calendar))
        #expect(jan.lowerBound == Self.date(2025, 12, 1, 0, 0, 0))
        #expect(jan.contains(Self.date(2025, 12, 31, 23, 59, 59)))
        #expect(!jan.contains(Self.date(2026, 1, 1, 0, 0, 0)))
        // 31 martie -> luna trecută = februarie (nu martie)
        let feb = try #require(DatePeriod.lastMonth.range(now: Self.date(2026, 3, 31), calendar: Self.calendar))
        #expect(feb.lowerBound == Self.date(2026, 2, 1, 0, 0, 0))
        #expect(feb.contains(Self.date(2026, 2, 28, 23, 59, 59)))
        let leap = try #require(DatePeriod.lastMonth.range(now: Self.date(2024, 3, 5), calendar: Self.calendar))
        #expect(leap.contains(Self.date(2024, 2, 29, 12)))
    }

    @Test func last30DaysIncludesToday() throws {
        let r = try #require(DatePeriod.last30Days.range(now: Self.now, calendar: Self.calendar))
        #expect(r.lowerBound == Self.date(2026, 2, 14, 0, 0, 0))
        #expect(r.contains(Self.date(2026, 3, 15, 23, 59, 59)))
        #expect(!r.contains(Self.date(2026, 3, 16, 0, 0, 0)))
        #expect(!r.contains(Self.date(2026, 2, 13, 23, 59, 59)))
    }

    @Test func allIsNilAndCustomPassesThrough() {
        #expect(DatePeriod.all.range(now: Self.now, calendar: Self.calendar) == nil)
        let custom = Self.date(2026, 1, 1)...Self.date(2026, 1, 5)
        #expect(DatePeriod.custom(custom).range(now: Self.now, calendar: Self.calendar) == custom)
    }

    @Test func periodFilterAtMonthBoundary() {
        let filter = TransactionFilter(period: .thisMonth)
        let inside = Self.row(1, 100, Self.date(2026, 3, 1, 0, 0, 0))
        let outside = Self.row(2, 100, Self.date(2026, 2, 28, 23, 59, 59))
        #expect(filter.matches(inside, now: Self.now, calendar: Self.calendar))
        #expect(!filter.matches(outside, now: Self.now, calendar: Self.calendar))
    }

    // MARK: Query

    @Test(arguments: ["lidl", "LIDL", "discount", "bucuresti"])
    func queryMatchesRawMerchant(_ q: String) {
        let r = Self.row(1, 4599, Self.now, raw: "LIDL DISCOUNT SRL 0123 BUCURESTI")
        #expect(TransactionFilter(query: q).matches(r, now: Self.now, calendar: Self.calendar) == (q != "bucuresti"))
    }

    @Test func queryDiacriticsInsensitive() {
        let r = Self.row(1, 1000, Self.now, merchant: "Cofetăria Șerban", category: "Mâncare", note: "Prânz în oraș")
        for q in ["cofetaria", "SERBAN", "mancare", "pranz", "ORAS", "Șerban"] {
            #expect(TransactionFilter(query: q).matches(r, now: Self.now, calendar: Self.calendar), "\(q)")
        }
        #expect(!TransactionFilter(query: "kaufland").matches(r, now: Self.now, calendar: Self.calendar))
    }

    @Test func queryMatchesKauflandWithStoreNumber() {
        let r = Self.row(1, 8000, Self.now, raw: "KAUFLAND 2341")
        #expect(TransactionFilter(query: "kaufland").matches(r, now: Self.now, calendar: Self.calendar))
    }

    @Test func queryAmountMatchesExact() {
        let hit = Self.row(1, 2550, Self.now, merchant: "Altceva")
        let miss = Self.row(2, 2551, Self.now, merchant: "Altceva")
        let f = TransactionFilter(query: "25,50")
        #expect(f.matches(hit, now: Self.now, calendar: Self.calendar))
        #expect(!f.matches(miss, now: Self.now, calendar: Self.calendar))
        #expect(TransactionFilter(query: "25,50 RON").matches(hit, now: Self.now, calendar: Self.calendar))
    }

    @Test func emptyQueryMatchesAll() {
        let r = Self.row(1, 100, Self.now)
        #expect(TransactionFilter(query: "   ").matches(r, now: Self.now, calendar: Self.calendar))
        #expect(!TransactionFilter(query: "   ").isActive)
    }

    // MARK: Categorii

    @Test func categoriesAndUncategorized() {
        let a = Self.uuid(100), b = Self.uuid(101)
        let inA = Self.row(1, 100, Self.now, categoryID: a)
        let inB = Self.row(2, 100, Self.now, categoryID: b)
        let none = Self.row(3, 100, Self.now)
        func m(_ f: TransactionFilter, _ r: TransactionRow) -> Bool {
            f.matches(r, now: Self.now, calendar: Self.calendar)
        }
        let any = TransactionFilter()
        #expect(m(any, inA) && m(any, inB) && m(any, none))
        let onlyA = TransactionFilter(categoryIDs: [a])
        #expect(m(onlyA, inA) && !m(onlyA, inB) && !m(onlyA, none))
        let onlyNone = TransactionFilter(includeUncategorized: true)
        #expect(!m(onlyNone, inA) && !m(onlyNone, inB) && m(onlyNone, none))
        let aAndNone = TransactionFilter(categoryIDs: [a], includeUncategorized: true)
        #expect(m(aAndNone, inA) && !m(aAndNone, inB) && m(aAndNone, none))
    }

    // MARK: Sume

    @Test func minMaxInclusive() {
        let f = TransactionFilter(minAmount: Money(minorUnits: 1000), maxAmount: Money(minorUnits: 5000))
        func m(_ v: Int64) -> Bool { f.matches(Self.row(1, v, Self.now), now: Self.now, calendar: Self.calendar) }
        #expect(!m(999))
        #expect(m(1000))
        #expect(m(5000))
        #expect(!m(5001))
        #expect(f.isActive)
    }

    @Test func isActiveReflectsEachCondition() {
        #expect(!TransactionFilter().isActive)
        #expect(TransactionFilter(query: "x").isActive)
        #expect(TransactionFilter(categoryIDs: [Self.uuid(1)]).isActive)
        #expect(TransactionFilter(includeUncategorized: true).isActive)
        #expect(TransactionFilter(period: .thisMonth).isActive)
        #expect(TransactionFilter(minAmount: .zero).isActive)
        #expect(TransactionFilter(maxAmount: .zero).isActive)
    }

    // MARK: Grupare

    @Test func groupingOrderAndTotals() {
        let rows = [
            Self.row(1, 1000, Self.date(2026, 3, 10, 9)),
            Self.row(2, 250, Self.date(2026, 3, 12, 8)),
            Self.row(3, 4599, Self.date(2026, 3, 12, 18)),
            Self.row(4, 100, Self.date(2026, 3, 10, 23, 30)),
        ]
        let sections = TransactionGrouping.byDay(rows, calendar: Self.calendar)
        #expect(sections.map(\.id) == [Self.date(2026, 3, 12, 0), Self.date(2026, 3, 10, 0)])
        #expect(sections[0].rows.map(\.id) == [Self.uuid(3), Self.uuid(2)])
        #expect(sections[0].total == Money(minorUnits: 4849))
        #expect(sections[1].rows.map(\.id) == [Self.uuid(4), Self.uuid(1)])
        #expect(sections[1].total == Money(minorUnits: 1100))
    }

    @Test func groupingUsesCalendarTimeZoneForDayBoundary() {
        // 23:30 și 00:30 în București sunt zile diferite
        let rows = [
            Self.row(1, 100, Self.date(2026, 3, 10, 23, 30)),
            Self.row(2, 100, Self.date(2026, 3, 11, 0, 30)),
        ]
        #expect(TransactionGrouping.byDay(rows, calendar: Self.calendar).count == 2)
    }

    @Test func groupingTieBreaksByUUIDAndIsDeterministic() {
        let d = Self.date(2026, 3, 10, 12)
        let rows = (1...6).map { Self.row($0, Int64($0), d) }
        let expected = rows.map(\.id.uuidString).sorted()
        for _ in 0..<5 {
            let got = TransactionGrouping.byDay(rows.shuffled(), calendar: Self.calendar)
            #expect(got.count == 1)
            #expect(got[0].rows.map(\.id.uuidString) == expected)
            #expect(got == TransactionGrouping.byDay(rows, calendar: Self.calendar))
        }
    }

    @Test func groupingMixedCurrenciesSumsOnlyFirstCurrency() {
        let rows = [
            Self.row(1, 1000, Self.date(2026, 3, 10, 18)),
            Self.row(2, 500, Self.date(2026, 3, 10, 9), currency: .eur),
            Self.row(3, 200, Self.date(2026, 3, 10, 8)),
        ]
        let s = TransactionGrouping.byDay(rows, calendar: Self.calendar)
        #expect(s.count == 1)
        #expect(s[0].total == Money(minorUnits: 1200, currency: .ron))
    }

    @Test func groupingEmpty() {
        #expect(TransactionGrouping.byDay([], calendar: Self.calendar).isEmpty)
    }

    @Test func hasMixedCurrencies() {
        let mixed = TransactionGrouping.byDay([
            Self.row(1, 1000, Self.date(2026, 3, 10, 18)),
            Self.row(2, 500, Self.date(2026, 3, 10, 9), currency: .eur),
        ], calendar: Self.calendar)
        #expect(mixed[0].hasMixedCurrencies)
        let single = TransactionGrouping.byDay([Self.row(3, 100, Self.date(2026, 3, 10, 9))], calendar: Self.calendar)
        #expect(!single[0].hasMixedCurrencies)
    }

    @Test func amountBoundsIgnoreOtherCurrencies() {
        let ron = Self.row(1, 500, Self.date(2026, 3, 10, 9))
        let huf = Self.row(2, 500, Self.date(2026, 3, 10, 9), currency: .huf)
        let f = TransactionFilter(minAmount: Money(minorUnits: 1000, currency: .ron),
                                  maxAmount: Money(minorUnits: 2000, currency: .ron))
        #expect(!f.matches(ron, now: Self.date(2026, 3, 10, 12), calendar: Self.calendar))
        #expect(f.matches(huf, now: Self.date(2026, 3, 10, 12), calendar: Self.calendar))
    }
}
