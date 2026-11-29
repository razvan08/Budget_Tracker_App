import Foundation
import Testing
@testable import BudgetCore

@Suite("StatsAggregator")
struct StatsAggregatorTests {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        return c
    }()
    static let mondayCal: Calendar = {
        var c = cal
        c.firstWeekday = 2
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        Self.cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    func uuid(_ n: Int) -> UUID {
        UUID(uuidString: "00000000-0000-0000-0000-" + String(format: "%012d", n))!
    }
    func rec(_ minor: Int64, _ d: Date, cat: Int? = nil, currency: Currency = .ron) -> SpendRecord {
        SpendRecord(
            amount: Money(minorUnits: minor, currency: currency), date: d,
            categoryID: cat.map(uuid), merchantID: nil, merchantName: "COMERCIANT TEST 0000 ORAS")
    }

    // MARK: monthlyTrend

    @Test func trendFillsEmptyMonthsAndIsChronological() {
        let records = [rec(4599, date(2026, 3, 5)), rec(1000, date(2026, 5, 2))]
        let trend = StatsAggregator.monthlyTrend(records, months: 3, asOf: date(2026, 5, 20), calendar: Self.cal)
        #expect(trend.map(\.monthKey) == ["2026-03", "2026-04", "2026-05"])
        #expect(trend.map(\.total.minorUnits) == [4599, 0, 1000])
    }

    @Test func trendCrossesYearBoundary() {
        let records = [rec(100, date(2025, 12, 31, 23, 30)), rec(200, date(2026, 1, 1, 0, 30))]
        let trend = StatsAggregator.monthlyTrend(records, months: 3, asOf: date(2026, 2, 10), calendar: Self.cal)
        #expect(trend.map(\.monthKey) == ["2025-12", "2026-01", "2026-02"])
        #expect(trend.map(\.total.minorUnits) == [100, 200, 0])
    }

    @Test(arguments: [1, 12])
    func trendCount(_ n: Int) {
        let trend = StatsAggregator.monthlyTrend([], months: n, asOf: date(2026, 3, 15), calendar: Self.cal)
        #expect(trend.count == n)
        #expect(trend.last?.monthKey == "2026-03")
        #expect(trend.allSatisfy { $0.total.minorUnits == 0 })
        if n == 12 { #expect(trend.first?.monthKey == "2025-04") }
    }

    @Test(arguments: [0, -3])
    func trendNonPositiveCount(_ n: Int) {
        #expect(StatsAggregator.monthlyTrend([], months: n, asOf: date(2026, 3, 15), calendar: Self.cal).isEmpty)
    }

    @Test func trendIgnoresOutOfRangeAndOtherCurrency() {
        let records = [
            rec(500, date(2026, 3, 5)), rec(900, date(2026, 3, 6), currency: .eur),
            rec(700, date(2025, 1, 6)), rec(800, date(2026, 4, 1)),
        ]
        let trend = StatsAggregator.monthlyTrend(records, months: 2, asOf: date(2026, 3, 15), calendar: Self.cal)
        #expect(trend.map(\.total.minorUnits) == [0, 500])
    }

    // MARK: monthOverMonth

    @Test func momMarch31VsNormalFebruary() {
        let records = [
            rec(1000, date(2025, 2, 28, 23, 0)),  // ultima zi feb: inclusă
            rec(500, date(2025, 3, 1, 8)), rec(300, date(2025, 3, 31, 22)),
            rec(9999, date(2025, 4, 1, 1)),  // lună următoare: exclus
        ]
        let mom = StatsAggregator.monthOverMonth(records, asOf: date(2025, 3, 31, 10), calendar: Self.cal)
        #expect(mom.previous.minorUnits == 1000)
        #expect(mom.current.minorUnits == 800)
        #expect(mom.delta.minorUnits == -200)
        #expect(mom.ratio == Decimal(string: "-0.2"))
    }

    @Test func momMarch31VsLeapFebruary() {
        let records = [rec(700, date(2024, 2, 29, 20)), rec(100, date(2024, 2, 10)), rec(50, date(2024, 3, 1))]
        let mom = StatsAggregator.monthOverMonth(records, asOf: date(2024, 3, 31), calendar: Self.cal)
        #expect(mom.previous.minorUnits == 800)
        #expect(mom.current.minorUnits == 50)
    }

    @Test func momDay15IsInclusiveToEndOfDay() {
        let records = [
            rec(100, date(2026, 2, 15, 23, 59)), rec(200, date(2026, 2, 16, 0, 1)),
            rec(300, date(2026, 3, 15, 23, 59)), rec(400, date(2026, 3, 16, 0, 1)),
        ]
        let mom = StatsAggregator.monthOverMonth(records, asOf: date(2026, 3, 15, 9), calendar: Self.cal)
        #expect(mom.previous.minorUnits == 100)
        #expect(mom.current.minorUnits == 300)
        #expect(mom.delta.minorUnits == 200)
        #expect(mom.ratio == 2)
    }

    @Test func momPreviousZeroGivesNilRatio() {
        let mom = StatsAggregator.monthOverMonth(
            [rec(300, date(2026, 3, 2))], asOf: date(2026, 3, 15), calendar: Self.cal)
        #expect(mom.previous.minorUnits == 0)
        #expect(mom.ratio == nil)
        #expect(mom.delta.minorUnits == 300)
    }

    @Test func momPreviousNegativeGivesNilRatio() {
        let mom = StatsAggregator.monthOverMonth(
            [rec(-300, date(2026, 2, 2)), rec(100, date(2026, 3, 2))], asOf: date(2026, 3, 15), calendar: Self.cal)
        #expect(mom.ratio == nil)
    }

    @Test func momByCategoryOrderAndFiltering() {
        let records = [
            rec(1000, date(2026, 3, 3), cat: 1), rec(400, date(2026, 2, 3), cat: 1),   // +600
            rec(100, date(2026, 3, 3), cat: 2), rec(800, date(2026, 2, 3), cat: 2),    // -700
            rec(600, date(2026, 3, 4), cat: 3),                                        // +600
            rec(600, date(2026, 3, 4)),                                                // nil +600
            rec(250, date(2026, 3, 4), cat: 4), rec(250, date(2026, 2, 4), cat: 4),    // delta 0 dar nenul → rămâne
            rec(0, date(2026, 3, 4), cat: 5),                                          // 0/0 → ieșit
        ]
        let mom = StatsAggregator.monthOverMonth(records, asOf: date(2026, 3, 15), calendar: Self.cal)
        #expect(mom.byCategory.map(\.categoryID) == [uuid(2), uuid(1), uuid(3), nil, uuid(4)])
        #expect(mom.byCategory.map(\.delta.minorUnits) == [-700, 600, 600, 600, 0])
        let first = mom.byCategory[0]
        #expect(first.current.minorUnits == 100 && first.previous.minorUnits == 800)
    }

    @Test func momSaturatesDelta() {
        let records = [rec(Int64.max, date(2026, 3, 2)), rec(-5, date(2026, 2, 2))]
        let mom = StatsAggregator.monthOverMonth(records, asOf: date(2026, 3, 15), calendar: Self.cal)
        #expect(mom.delta.minorUnits == Int64.max)
        #expect(mom.byCategory.first?.delta.minorUnits == Int64.max)
    }

    // MARK: dailyTotals

    @Test(arguments: [(2026, 2, 28), (2024, 2, 29), (2026, 3, 31), (2026, 4, 30), (2026, 10, 31)])
    func dailyLength(_ ymd: (Int, Int, Int)) {
        let days = StatsAggregator.dailyTotals([], month: date(ymd.0, ymd.1, 10), calendar: Self.cal)
        #expect(days.count == ymd.2)
        #expect(days.first.map { Self.cal.component(.day, from: $0.day) } == 1)
        #expect(days.allSatisfy { $0.total.minorUnits == 0 })
        #expect(zip(days, days.dropFirst()).allSatisfy { $0.day < $1.day })
    }

    @Test func dailyGroupsAndLeavesEmptyDays() {
        let records = [
            rec(100, date(2026, 3, 5, 8)), rec(250, date(2026, 3, 5, 20)), rec(-50, date(2026, 3, 5, 21)),
            rec(999, date(2026, 4, 1)),
        ]
        let days = StatsAggregator.dailyTotals(records, month: date(2026, 3, 1), calendar: Self.cal)
        #expect(days.count == 31)
        #expect(days[4].total.minorUnits == 300)
        #expect(days.filter { $0.total.minorUnits != 0 }.count == 1)
        #expect(days[4].day == Self.cal.startOfDay(for: date(2026, 3, 5)))
        #expect(days[4].id == days[4].day)
    }

    @Test func dailyTimeZoneBoundary() {
        // 31 mart 23:30 UTC = 1 aprilie 02:30 în București (EEST).
        var comps = DateComponents(year: 2025, month: 3, day: 31, hour: 23, minute: 30)
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(identifier: "UTC")!
        let instant = utcCal.date(from: comps)!
        comps = Self.cal.dateComponents([.day, .month], from: instant)
        #expect(comps.month == 4 && comps.day == 1)

        let records = [rec(1000, instant)]
        let april = StatsAggregator.dailyTotals(records, month: date(2025, 4, 10), calendar: Self.cal)
        #expect(april[0].total.minorUnits == 1000)
        let march = StatsAggregator.dailyTotals(records, month: date(2025, 3, 10), calendar: Self.cal)
        #expect(march.allSatisfy { $0.total.minorUnits == 0 })
        let marchUTC = StatsAggregator.dailyTotals(records, month: instant, calendar: utcCal)
        #expect(marchUTC.last?.total.minorUnits == 1000)
    }

    // MARK: heatmap

    @Test func heatmapShapeAndCells() {
        // 2025-04-01 = marți (weekday 3), 14:30 București.
        let records = [
            rec(4599, date(2025, 4, 1, 14, 30)), rec(1000, date(2025, 4, 8, 14, 5)),
            rec(-200, date(2025, 4, 8, 14, 50)),
            rec(300, date(2025, 4, 6, 0, 10)),  // duminică 00
        ]
        let cells = StatsAggregator.hourWeekdayHeatmap(records, calendar: Self.cal)
        #expect(cells.count == 168)
        #expect(cells.first.map { $0.weekday == 1 && $0.hour == 0 } == true)
        #expect(cells.last.map { $0.weekday == 7 && $0.hour == 23 } == true)
        #expect(zip(cells, cells.dropFirst()).allSatisfy { ($0.weekday, $0.hour) < ($1.weekday, $1.hour) })
        let tue = cells.first { $0.weekday == 3 && $0.hour == 14 }!
        #expect(tue.total.minorUnits == 5399)
        #expect(tue.count == 3)
        let sun = cells.first { $0.weekday == 1 && $0.hour == 0 }!
        #expect(sun.total.minorUnits == 300 && sun.count == 1)
        #expect(cells.filter { $0.count > 0 }.count == 2)
    }

    @Test func heatmapUsesInjectedTimeZone() {
        // 22:30 UTC marți = 01:30 miercuri în București.
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(identifier: "UTC")!
        let instant = utcCal.date(from: DateComponents(year: 2025, month: 4, day: 1, hour: 22, minute: 30))!
        let cells = StatsAggregator.hourWeekdayHeatmap([rec(100, instant)], calendar: Self.cal)
        #expect(cells.first { $0.count == 1 }.map { $0.weekday == 4 && $0.hour == 1 } == true)
    }

    // MARK: weekdayTotals

    @Test func weekdayTotalsStartMonday() {
        let records = [
            rec(100, date(2025, 3, 31)),  // luni
            rec(200, date(2025, 4, 6)),   // duminică
            rec(50, date(2025, 4, 2)),    // miercuri
        ]
        let result = StatsAggregator.weekdayTotals(records, calendar: Self.mondayCal)
        #expect(result.map(\.weekday) == [2, 3, 4, 5, 6, 7, 1])
        #expect(result.map(\.total.minorUnits) == [100, 0, 50, 0, 0, 0, 200])
        let sunFirst = StatsAggregator.weekdayTotals(records, calendar: Self.cal)
        #expect(sunFirst.map(\.weekday) == [1, 2, 3, 4, 5, 6, 7])
        #expect(sunFirst[0].total.minorUnits == 200)
    }

    // MARK: rambursări, monedă, overflow

    @Test func refundsReduceAndCurrencyFilters() {
        let records = [
            rec(1000, date(2026, 3, 5)), rec(-400, date(2026, 3, 6)),
            rec(5000, date(2026, 3, 7), currency: .eur),
        ]
        let trend = StatsAggregator.monthlyTrend(records, months: 1, asOf: date(2026, 3, 15), calendar: Self.cal)
        #expect(trend[0].total.minorUnits == 600)
        let eur = StatsAggregator.monthlyTrend(
            records, months: 1, asOf: date(2026, 3, 15), calendar: Self.cal, currency: .eur)
        #expect(eur[0].total == Money(minorUnits: 5000, currency: .eur))
        let cells = StatsAggregator.hourWeekdayHeatmap(records, calendar: Self.cal, currency: .eur)
        #expect(cells.reduce(0) { $0 + $1.count } == 1)
        let wd = StatsAggregator.weekdayTotals(records, calendar: Self.cal, currency: .usd)
        #expect(wd.allSatisfy { $0.total.minorUnits == 0 && $0.total.currency == .usd })
    }

    @Test func overflowSaturates() {
        let records = [rec(Int64.max, date(2026, 3, 5)), rec(Int64.max, date(2026, 3, 5, 13))]
        #expect(StatsAggregator.monthlyTrend(records, months: 1, asOf: date(2026, 3, 9), calendar: Self.cal)[0]
            .total.minorUnits == Int64.max)
        #expect(StatsAggregator.dailyTotals(records, month: date(2026, 3, 9), calendar: Self.cal)[4]
            .total.minorUnits == Int64.max)
        #expect(StatsAggregator.hourWeekdayHeatmap(records, calendar: Self.cal).contains {
            $0.total.minorUnits == Int64.max })
        let neg = [rec(Int64.min, date(2026, 3, 5)), rec(-1, date(2026, 3, 6))]
        #expect(StatsAggregator.monthlyTrend(neg, months: 1, asOf: date(2026, 3, 9), calendar: Self.cal)[0]
            .total.minorUnits == Int64.min)
    }
}
