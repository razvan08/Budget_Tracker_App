import Foundation
import Testing
@testable import BudgetCore

@Suite("WidgetBudgetPresenter")
struct WidgetBudgetStateTests {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        return c
    }()

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    @Test func staleWhenMonthDiffers() {
        let s = WidgetBudgetPresenter.state(
            monthKey: "2026-02", currency: "RON", spentMinor: 4_599, limitMinor: 100_000,
            at: Self.date(2026, 3, 10), calendar: Self.calendar)
        #expect(s == .stale)
    }

    @Test func staleWhenCurrencyInvalid() {
        let s = WidgetBudgetPresenter.state(
            monthKey: "2026-03", currency: "??", spentMinor: 100, limitMinor: 1_000,
            at: Self.date(2026, 3, 10), calendar: Self.calendar)
        #expect(s == .stale)
    }

    @Test func noBudget() {
        let s = WidgetBudgetPresenter.state(
            monthKey: "2026-03", currency: "RON", spentMinor: 4_599, limitMinor: nil,
            at: Self.date(2026, 3, 10), calendar: Self.calendar)
        #expect(s == .noBudget(spent: Money(minorUnits: 4_599, currency: .ron)))
    }

    @Test func budgetOk() {
        // 10 martie: 22 zile rămase (10..31). Rămas 75000 -> 75000/22 = 3409.
        let s = WidgetBudgetPresenter.state(
            monthKey: "2026-03", currency: "RON", spentMinor: 25_000, limitMinor: 100_000,
            at: Self.date(2026, 3, 10), calendar: Self.calendar)
        #expect(s == .budget(
            spent: Money(minorUnits: 25_000), limit: Money(minorUnits: 100_000),
            remaining: Money(minorUnits: 75_000), safeToday: Money(minorUnits: 3_409),
            progress: Decimal(string: "0.25")!, level: .ok))
    }

    @Test func budgetWarningAtExactly80Percent() {
        let s = WidgetBudgetPresenter.state(
            monthKey: "2026-03", currency: "RON", spentMinor: 80_000, limitMinor: 100_000,
            at: Self.date(2026, 3, 10), calendar: Self.calendar)
        guard case let .budget(_, _, remaining, _, progress, level) = s else {
            Issue.record("așteptat .budget"); return
        }
        #expect(level == .warning)
        #expect(progress == Decimal(string: "0.8")!)
        #expect(remaining.minorUnits == 20_000)
    }

    @Test func budgetOverHasNegativeRemainingAndZeroSafe() {
        let s = WidgetBudgetPresenter.state(
            monthKey: "2026-03", currency: "RON", spentMinor: 120_000, limitMinor: 100_000,
            at: Self.date(2026, 3, 10), calendar: Self.calendar)
        guard case let .budget(_, _, remaining, safe, progress, level) = s else {
            Issue.record("așteptat .budget"); return
        }
        #expect(level == .over)
        #expect(remaining.minorUnits == -20_000)
        #expect(safe.minorUnits == 0)
        #expect(progress == Decimal(string: "1.2")!)
    }

    @Test func zeroLimitGivesZeroProgress() {
        let s = WidgetBudgetPresenter.state(
            monthKey: "2026-03", currency: "RON", spentMinor: 500, limitMinor: 0,
            at: Self.date(2026, 3, 10), calendar: Self.calendar)
        guard case let .budget(_, _, _, safe, progress, level) = s else {
            Issue.record("așteptat .budget"); return
        }
        #expect(progress == 0)
        #expect(level == .ok)
        #expect(safe.minorUnits == 0)
    }

    @Test func safeTodayOnLastDayOfMonth() {
        // 31 martie: o singură zi rămasă -> tot restul.
        let s = WidgetBudgetPresenter.state(
            monthKey: "2026-03", currency: "RON", spentMinor: 40_000, limitMinor: 100_000,
            at: Self.date(2026, 3, 31, 23, 30), calendar: Self.calendar)
        guard case let .budget(_, _, _, safe, _, _) = s else {
            Issue.record("așteptat .budget"); return
        }
        #expect(safe.minorUnits == 60_000)
    }

    @Test(arguments: [
        ("0", BudgetLevel.ok), ("0.79", .ok), ("0.8", .warning),
        ("0.99", .warning), ("1", .over), ("2.5", .over),
    ])
    func levelThresholds(text: String, expected: BudgetLevel) {
        #expect(WidgetBudgetPresenter.level(progress: Decimal(string: text)!) == expected)
    }

    @Test func timelineAt2359() {
        let d = Self.date(2026, 5, 10, 23, 59)
        let dates = WidgetBudgetPresenter.timelineDates(from: d, calendar: Self.calendar)
        #expect(dates == [d, Self.date(2026, 5, 11, 0, 0)])
    }

    @Test func timelineOnDSTChangeDay() {
        // 29 martie 2026: ora 03:00 -> 04:00 în București; ziua are 23h.
        let d = Self.date(2026, 3, 29, 1, 0)
        let dates = WidgetBudgetPresenter.timelineDates(from: d, calendar: Self.calendar)
        #expect(dates.count == 2)
        #expect(dates[0] == d)
        #expect(dates[1] == Self.date(2026, 3, 30, 0, 0))
        #expect(dates[1].timeIntervalSince(Self.calendar.startOfDay(for: d)) == 23 * 3_600)
    }
}
