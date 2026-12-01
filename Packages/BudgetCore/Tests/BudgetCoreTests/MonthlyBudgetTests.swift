import Foundation
import Testing
@testable import BudgetCore

@Suite("MonthlyBudget")
struct MonthlyBudgetTests {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        return c
    }()
    var cal: Calendar { Self.cal }

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        Self.cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    func ron(_ minor: Int64) -> Money { Money(minorUnits: minor) }
    func entry(_ minor: Int64, _ d: Date, _ currency: Currency = .ron) -> SpendEntry {
        SpendEntry(amount: Money(minorUnits: minor, currency: currency), date: d)
    }
    func budget(_ limit: Int64, thresholds: [Int] = [80, 100], currency: Currency = .ron) -> BudgetLimitCandidate {
        BudgetLimitCandidate(
            id: UUID(), month: nil, limit: Money(minorUnits: limit, currency: currency), alertThresholds: thresholds)
    }
    func uuid(_ n: Int) -> UUID {
        UUID(uuidString: "00000000-0000-0000-0000-" + String(format: "%012d", n))!
    }

    // MARK: BudgetResolver

    @Test func resolverPrefersSpecificOverRecurring() {
        let recurring = BudgetLimitCandidate(id: uuid(1), month: nil, limit: ron(100))
        let specific = BudgetLimitCandidate(id: uuid(2), month: "2026-03", limit: ron(200))
        let other = BudgetLimitCandidate(id: uuid(0), month: "2026-04", limit: ron(300))
        #expect(BudgetResolver.effective([recurring, specific, other], monthKey: "2026-03") == specific)
        #expect(BudgetResolver.effective([recurring, specific, other], monthKey: "2026-05") == recurring)
        #expect(BudgetResolver.effective([recurring, specific, other], monthKey: "2026-04") == other)
    }

    @Test func resolverIsDeterministic() {
        let a = BudgetLimitCandidate(id: uuid(5), month: "2026-03", limit: ron(1))
        let b = BudgetLimitCandidate(id: uuid(3), month: "2026-03", limit: ron(2))
        let c = BudgetLimitCandidate(id: uuid(9), month: nil, limit: ron(3))
        let d = BudgetLimitCandidate(id: uuid(4), month: nil, limit: ron(4))
        #expect(BudgetResolver.effective([a, b], monthKey: "2026-03") == b)
        #expect(BudgetResolver.effective([b, a], monthKey: "2026-03") == b)
        #expect(BudgetResolver.effective([c, d], monthKey: "2026-01") == d)
        #expect(BudgetResolver.effective([d, c], monthKey: "2026-01") == d)
    }

    @Test func resolverMissing() {
        #expect(BudgetResolver.effective([], monthKey: "2026-03") == nil)
        let other = BudgetLimitCandidate(id: uuid(1), month: "2026-04", limit: ron(100))
        #expect(BudgetResolver.effective([other], monthKey: "2026-03") == nil)
    }

    // MARK: summarize

    @Test func emptyMonthWithBudget() {
        let s = MonthlyBudgetCalculator.summarize(
            entries: [], budget: budget(300_000), today: date(2026, 6, 10), calendar: cal)
        #expect(s.monthKey == "2026-06")
        #expect(s.spent == ron(0))
        #expect(s.limit == ron(300_000))
        #expect(s.progress == 0)
        #expect(s.remaining == ron(300_000))
        #expect(s.projectedMonthEnd == ron(0))
        #expect(s.projectedOverrun == nil)
        #expect(s.crossedThresholds == [])
        #expect(s.daysInMonth == 30)
        #expect(s.daysRemaining == 21)
        #expect(s.safeToSpendToday == ron(300_000 / 21))
    }

    @Test func noBudgetMeansNoLimitFields() {
        let s = MonthlyBudgetCalculator.summarize(
            entries: [entry(10_000, date(2026, 6, 10))], budget: nil, today: date(2026, 6, 10), calendar: cal)
        #expect(s.spent == ron(10_000))
        #expect(s.limit == nil)
        #expect(s.progress == nil)
        #expect(s.remaining == nil)
        #expect(s.safeToSpendToday == nil)
        #expect(s.projectedOverrun == nil)
        #expect(s.crossedThresholds == [])
        #expect(s.projectedMonthEnd == ron(30_000))
    }

    @Test func refundsReduceSpent() {
        let entries = [entry(4599, date(2026, 6, 3)), entry(-1599, date(2026, 6, 5)), entry(1000, date(2026, 6, 8))]
        let s = MonthlyBudgetCalculator.summarize(
            entries: entries, budget: budget(10_000), today: date(2026, 6, 10), calendar: cal)
        #expect(s.spent == ron(4000))
        #expect(s.remaining == ron(6000))
        #expect(s.progress == Decimal(string: "0.4")!)
    }

    @Test func netNegativeSpentProjectsZero() {
        let s = MonthlyBudgetCalculator.summarize(
            entries: [entry(-5000, date(2026, 6, 2))], budget: budget(10_000), today: date(2026, 6, 10), calendar: cal)
        #expect(s.spent == ron(-5000))
        #expect(s.projectedMonthEnd == ron(0))
        #expect(s.projectedOverrun == nil)
        #expect(s.remaining == ron(15_000))
    }

    @Test func periodBoundariesExact() {
        let entries = [
            entry(100, date(2026, 5, 31, 23, 59)),  // înainte: exclus
            entry(1000, date(2026, 6, 1, 0, 0)),    // 00:00 prima zi: inclus
            entry(2000, date(2026, 6, 30, 23, 59)), // ultimul minut: inclus
            entry(5000, date(2026, 7, 1, 0, 0)),    // 00:00 luna următoare: exclus
        ]
        let s = MonthlyBudgetCalculator.summarize(
            entries: entries, budget: nil, today: date(2026, 6, 15), calendar: cal)
        #expect(s.spent == ron(3000))
    }

    @Test func injectedTimeZoneChangesBoundaries() {
        // 2026-05-31 21:30 UTC = 2026-06-01 00:30 la București, dar tot mai în UTC.
        let instant = Date(timeIntervalSince1970: 1_780_263_000)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let today = date(2026, 6, 15)
        let bucharest = MonthlyBudgetCalculator.summarize(
            entries: [SpendEntry(amount: ron(700), date: instant)], budget: nil, today: today, calendar: cal)
        #expect(bucharest.spent == ron(700))
        let inUTC = MonthlyBudgetCalculator.summarize(
            entries: [SpendEntry(amount: ron(700), date: instant)], budget: nil, today: today, calendar: utc)
        #expect(inUTC.spent == ron(0))
    }

    @Test func leapFebruary() {
        let s = MonthlyBudgetCalculator.summarize(
            entries: [entry(1000, date(2028, 2, 1))], budget: budget(29_000), today: date(2028, 2, 1), calendar: cal)
        #expect(s.monthKey == "2028-02")
        #expect(s.daysInMonth == 29)
        #expect(s.daysRemaining == 29)
        #expect(s.projectedMonthEnd == nil)
        #expect(s.projectedOverrun == nil)
        #expect(s.safeToSpendToday == ron(28_000 / 29))
    }

    @Test func lastDayOfMonthSafeIsRemaining() {
        let s = MonthlyBudgetCalculator.summarize(
            entries: [entry(40_000, date(2026, 1, 10))], budget: budget(100_000),
            today: date(2026, 1, 31, 20), calendar: cal)
        #expect(s.daysRemaining == 1)
        #expect(s.remaining == ron(60_000))
        #expect(s.safeToSpendToday == ron(60_000))
    }

    @Test func overrunGivesZeroSafeAndPositiveOverrun() {
        let s = MonthlyBudgetCalculator.summarize(
            entries: [entry(120_000, date(2026, 6, 5))], budget: budget(100_000),
            today: date(2026, 6, 10), calendar: cal)
        #expect(s.remaining == ron(-20_000))
        #expect(s.safeToSpendToday == ron(0))
        #expect(s.crossedThresholds == [80, 100])
        #expect(s.progress == Decimal(string: "1.2")!)
        // 120000 / 10 * 30 = 360000 -> depășire 260000
        #expect(s.projectedMonthEnd == ron(360_000))
        #expect(s.projectedOverrun == ron(260_000))
    }

    @Test func projectionBelowLimitHasNoOverrun() {
        let s = MonthlyBudgetCalculator.summarize(
            entries: [entry(10_000, date(2026, 6, 5))], budget: budget(100_000),
            today: date(2026, 6, 10), calendar: cal)
        #expect(s.projectedMonthEnd == ron(30_000))
        #expect(s.projectedOverrun == nil)
    }

    @Test func zeroOrNegativeLimitDoesNotCrash() {
        for limit: Int64 in [0, -500] {
            let s = MonthlyBudgetCalculator.summarize(
                entries: [entry(1000, date(2026, 6, 5))], budget: budget(limit),
                today: date(2026, 6, 10), calendar: cal)
            #expect(s.progress == 0)
            #expect(s.crossedThresholds == [])
            #expect(s.safeToSpendToday == ron(0))
            #expect(s.projectedOverrun == nil)
        }
    }

    @Test func otherCurrencyEntriesIgnored() {
        let entries = [entry(1000, date(2026, 6, 5)), entry(999_999, date(2026, 6, 5), .eur)]
        let s = MonthlyBudgetCalculator.summarize(
            entries: entries, budget: budget(10_000), today: date(2026, 6, 10), calendar: cal)
        #expect(s.spent == ron(1000))
        let eurSummary = MonthlyBudgetCalculator.summarize(
            entries: entries, budget: nil, today: date(2026, 6, 10), calendar: cal, currency: .eur)
        #expect(eurSummary.spent == Money(minorUnits: 999_999, currency: .eur))
    }

    @Test func budgetInOtherCurrencyTreatedAsNoLimit() {
        let s = MonthlyBudgetCalculator.summarize(
            entries: [entry(1000, date(2026, 6, 5))], budget: budget(10_000, currency: .eur),
            today: date(2026, 6, 10), calendar: cal)
        #expect(s.limit == nil)
        #expect(s.progress == nil)
        #expect(s.remaining == nil)
        #expect(s.safeToSpendToday == nil)
        #expect(s.projectedOverrun == nil)
        #expect(s.crossedThresholds == [])
        #expect(s.spent == ron(1000))
    }

    @Test func overflowSaturates() {
        let entries = [entry(Int64.max, date(2026, 6, 2)), entry(Int64.max, date(2026, 6, 3)), entry(5, date(2026, 6, 4))]
        let s = MonthlyBudgetCalculator.summarize(
            entries: entries, budget: budget(100_000), today: date(2026, 6, 10), calendar: cal)
        #expect(s.spent == ron(Int64.max))
        #expect(s.projectedMonthEnd == ron(Int64.max))
        #expect(s.projectedOverrun != nil)
        #expect(s.safeToSpendToday == ron(0))

        let neg = MonthlyBudgetCalculator.summarize(
            entries: [entry(Int64.min, date(2026, 6, 2)), entry(Int64.min, date(2026, 6, 3))],
            budget: budget(100_000), today: date(2026, 6, 10), calendar: cal)
        #expect(neg.spent == ron(Int64.min))
        #expect(neg.projectedMonthEnd == ron(0))
    }

    @Test func customThresholds() {
        let s = MonthlyBudgetCalculator.summarize(
            entries: [entry(5000, date(2026, 6, 5))], budget: budget(10_000, thresholds: [50, 90]),
            today: date(2026, 6, 10), calendar: cal)
        #expect(s.crossedThresholds == [50])
    }

    @Test func recurringEntriesAreNotExtrapolated() {
        let entries = [
            SpendEntry(amount: ron(100_000), date: date(2026, 12, 1), isRecurring: true),
            entry(10_000, date(2026, 12, 5)),
        ]
        let early = MonthlyBudgetCalculator.summarize(
            entries: entries, budget: budget(50_000), today: date(2026, 12, 6), calendar: cal)
        #expect(early.projectedMonthEnd == nil)
        #expect(early.projectedOverrun == nil)
        let s = MonthlyBudgetCalculator.summarize(
            entries: entries, budget: budget(50_000), today: date(2026, 12, 10), calendar: cal)
        #expect(s.projectedMonthEnd == ron(131_000))  // 100000 + 10000/10*31
        #expect(s.projectedOverrun == ron(81_000))
    }

    @Test func pastMonthProjectionEqualsSpent() {
        let s = MonthlyBudgetCalculator.summarize(
            entries: [entry(4_200, date(2026, 11, 3))], budget: nil, today: date(2026, 11, 30), calendar: cal)
        #expect(s.projectedMonthEnd == ron(4_200))
    }
}
