import Foundation
import Testing
@testable import BudgetCore

@Suite("BudgetMath")
struct BudgetMathTests {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        return c
    }()
    var cal: Calendar { Self.cal }

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        Self.cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }
    func ron(_ minor: Int64) -> Money { Money(minorUnits: minor) }

    // MARK: MonthPeriod

    @Test(arguments: [(2026, 1, 31), (2026, 2, 28), (2028, 2, 29), (2026, 3, 31), (2026, 10, 31), (2026, 4, 30)])
    func numberOfDays(year: Int, month: Int, days: Int) {
        #expect(MonthPeriod(containing: date(year, month, 10), calendar: cal).numberOfDays() == days)
    }

    @Test func keyAndBounds() {
        let p = MonthPeriod(containing: date(2026, 3, 15), calendar: cal)
        #expect(p.key == "2026-03")
        #expect(p.start == date(2026, 3, 1, 0))
        #expect(p.end == date(2026, 4, 1, 0))
        #expect(MonthPeriod(containing: date(2026, 12, 31, 23), calendar: cal).key == "2026-12")
    }

    @Test func daysRemainingAcrossDST() {
        let march = MonthPeriod(containing: date(2026, 3, 1), calendar: cal)
        #expect(march.daysRemaining(from: date(2026, 3, 29, 12)) == 3)  // tranziția DST: 29 martie 2026
        #expect(march.daysRemaining(from: date(2026, 3, 1, 0)) == 31)
        let oct = MonthPeriod(containing: date(2026, 10, 1), calendar: cal)
        #expect(oct.daysRemaining(from: date(2026, 10, 25, 23)) == 7)   // 25 octombrie 2026
    }

    @Test func daysRemainingLastDayAndOutOfRange() {
        let feb = MonthPeriod(containing: date(2028, 2, 1), calendar: cal)
        #expect(feb.daysRemaining(from: date(2028, 2, 29, 23)) == 1)
        #expect(feb.daysRemaining(from: date(2028, 3, 1, 0)) == 0)
        #expect(feb.daysRemaining(from: date(2028, 1, 15)) == 29)
    }

    // MARK: progress / thresholds / remaining

    @Test func progressValues() {
        #expect(BudgetMath.progress(spent: ron(5000), limit: ron(10000)) == Decimal(string: "0.5")!)
        #expect(BudgetMath.progress(spent: ron(15000), limit: ron(10000)) == Decimal(string: "1.5")!)
        #expect(BudgetMath.progress(spent: ron(5000), limit: ron(0)) == 0)
        #expect(BudgetMath.progress(spent: ron(5000), limit: ron(-1)) == 0)
    }

    @Test(arguments: [
        (7999, [80, 100], [Int]()), (8000, [80, 100], [80]), (10000, [100, 80], [80, 100]),
        (12000, [80, 100, 100], [80, 100]), (0, [80], [Int]()),
    ])
    func thresholds(spent: Int, thresholds: [Int], expected: [Int]) {
        #expect(BudgetMath.crossedThresholds(spent: ron(Int64(spent)), limit: ron(10000), thresholds: thresholds) == expected)
    }

    @Test func thresholdsWithZeroLimit() {
        #expect(BudgetMath.crossedThresholds(spent: ron(100), limit: ron(0), thresholds: [80, 100]).isEmpty)
    }

    @Test func remainingCanBeNegative() {
        #expect(BudgetMath.remaining(spent: ron(3000), limit: ron(10000)) == ron(7000))
        #expect(BudgetMath.remaining(spent: ron(12000), limit: ron(10000)) == ron(-2000))
    }

    // MARK: safeToSpend / projection

    @Test func safeToSpendFloorsAndClamps() {
        let p = MonthPeriod(containing: date(2026, 1, 21), calendar: cal)
        // 60000 / 11 zile = 5454,54 -> 5454
        #expect(BudgetMath.safeToSpendToday(spent: ron(40000), limit: ron(100000), today: date(2026, 1, 21), period: p, calendar: cal) == ron(5454))
        #expect(BudgetMath.safeToSpendToday(spent: ron(150000), limit: ron(100000), today: date(2026, 1, 21), period: p, calendar: cal) == ron(0))
        #expect(BudgetMath.safeToSpendToday(spent: ron(0), limit: ron(0), today: date(2026, 1, 21), period: p, calendar: cal) == ron(0))
        // ultima zi: tot restul
        #expect(BudgetMath.safeToSpendToday(spent: ron(40000), limit: ron(100000), today: date(2026, 1, 31), period: p, calendar: cal) == ron(60000))
    }

    @Test func projectionLinearAndBankersRounding() {
        let june = MonthPeriod(containing: date(2026, 6, 10), calendar: cal)
        #expect(BudgetMath.projectedMonthEnd(spent: ron(10000), asOf: date(2026, 6, 10), period: june, calendar: cal) == ron(30000))
        let jan = MonthPeriod(containing: date(2026, 1, 2), calendar: cal)  // 31 zile, 2 scurse
        #expect(BudgetMath.projectedMonthEnd(spent: ron(5), asOf: date(2026, 1, 2), period: jan, calendar: cal) == ron(78))  // 77,5 -> 78
        #expect(BudgetMath.projectedMonthEnd(spent: ron(3), asOf: date(2026, 1, 2), period: jan, calendar: cal) == ron(46))  // 46,5 -> 46
    }

    @Test func projectionEdgeDays() {
        let feb = MonthPeriod(containing: date(2028, 2, 1), calendar: cal)
        #expect(BudgetMath.projectedMonthEnd(spent: ron(1000), asOf: date(2028, 2, 1, 0), period: feb, calendar: cal) == ron(29000))
        #expect(BudgetMath.projectedMonthEnd(spent: ron(29000), asOf: date(2028, 2, 29, 23), period: feb, calendar: cal) == ron(29000))
        #expect(BudgetMath.projectedMonthEnd(spent: ron(0), asOf: date(2028, 2, 10), period: feb, calendar: cal) == ron(0))
        let march = MonthPeriod(containing: date(2026, 3, 1), calendar: cal)  // DST: 29 martie = ziua 29
        #expect(BudgetMath.projectedMonthEnd(spent: ron(2900), asOf: date(2026, 3, 29), period: march, calendar: cal) == ron(3100))
    }
}
