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
        #expect(BudgetMath.crossedThresholds(spent: ron(100), limit: ron(0), thresholds: [80, 100]) == [])
    }

    @Test func remainingCanBeNegative() {
        #expect(BudgetMath.remaining(spent: ron(3000), limit: ron(10000)) == ron(7000))
        #expect(BudgetMath.remaining(spent: ron(12000), limit: ron(10000)) == ron(-2000))
    }

    // MARK: safeToSpend / projection

    @Test func safeToSpendFloorsAndClamps() {
        let p = MonthPeriod(containing: date(2026, 1, 21), calendar: cal)
        // 60000 / 11 zile = 5454,54 -> 5454
        #expect(BudgetMath.safeToSpendToday(spent: ron(40000), limit: ron(100000), today: date(2026, 1, 21), period: p) == ron(5454))
        #expect(BudgetMath.safeToSpendToday(spent: ron(150000), limit: ron(100000), today: date(2026, 1, 21), period: p) == ron(0))
        #expect(BudgetMath.safeToSpendToday(spent: ron(0), limit: ron(0), today: date(2026, 1, 21), period: p) == ron(0))
        // ultima zi: tot restul
        #expect(BudgetMath.safeToSpendToday(spent: ron(40000), limit: ron(100000), today: date(2026, 1, 31), period: p) == ron(60000))
    }

    @Test func projectionLinearAndBankersRounding() {
        let june = MonthPeriod(containing: date(2026, 6, 10), calendar: cal)
        #expect(BudgetMath.projectedMonthEnd(spent: ron(10000), asOf: date(2026, 6, 10), period: june) == ron(30000))
        let jan = MonthPeriod(containing: date(2026, 1, 7), calendar: cal)  // 31 zile, 7 scurse
        #expect(BudgetMath.projectedMonthEnd(spent: ron(5), asOf: date(2026, 1, 7), period: jan) == ron(22))  // 22,14 -> 22
        let feb = MonthPeriod(containing: date(2026, 2, 8), calendar: cal)  // 28 zile, 8 scurse
        #expect(BudgetMath.projectedMonthEnd(spent: ron(1), asOf: date(2026, 2, 8), period: feb) == ron(4))  // 3,5 -> 4
        #expect(BudgetMath.projectedMonthEnd(spent: ron(3), asOf: date(2026, 2, 8), period: feb) == ron(10))  // 10,5 -> 10
    }

    @Test func noProjectionBeforeMinimumDays() {
        let dec = MonthPeriod(containing: date(2026, 12, 1), calendar: cal)
        #expect(BudgetMath.projectionMinimumDays == 7)
        #expect(BudgetMath.projectedMonthEnd(spent: ron(150_000), asOf: date(2026, 12, 1), period: dec) == nil)
        #expect(BudgetMath.projectedMonthEnd(spent: ron(150_000), asOf: date(2026, 12, 6, 23), period: dec) == nil)
        #expect(BudgetMath.projectedMonthEnd(spent: ron(7_000), asOf: date(2026, 12, 7, 0), period: dec) == ron(31_000))
    }

    @Test func fixedSpendIsNotExtrapolated() {
        let dec = MonthPeriod(containing: date(2026, 12, 10), calendar: cal)  // 31 zile, 10 scurse
        // 100000 fix + 10000 variabil: 100000 + 10000/10*31
        #expect(BudgetMath.projectedMonthEnd(
            spent: ron(110_000), fixedSpent: ron(100_000), asOf: date(2026, 12, 10), period: dec) == ron(131_000))
        // fix > cheltuit total (rambursări): se plafonează la cheltuit
        #expect(BudgetMath.projectedMonthEnd(
            spent: ron(5_000), fixedSpent: ron(9_000), asOf: date(2026, 12, 10), period: dec) == ron(5_000))
        // fix negativ ignorat
        #expect(BudgetMath.projectedMonthEnd(
            spent: ron(10_000), fixedSpent: ron(-500), asOf: date(2026, 12, 10), period: dec) == ron(31_000))
    }

    @Test func pastMonthProjectionEqualsSpent() {
        let nov = MonthPeriod(containing: date(2026, 11, 10), calendar: cal)
        #expect(BudgetMath.projectedMonthEnd(spent: ron(12_345), asOf: date(2026, 12, 3), period: nov) == ron(12_345))
        #expect(BudgetMath.projectedMonthEnd(spent: ron(12_345), asOf: date(2026, 12, 1, 0), period: nov) == ron(12_345))
    }

    @Test func projectionEdgeDays() {
        let feb = MonthPeriod(containing: date(2028, 2, 1), calendar: cal)
        #expect(BudgetMath.projectedMonthEnd(spent: ron(1000), asOf: date(2028, 2, 1, 0), period: feb) == nil)
        #expect(BudgetMath.projectedMonthEnd(spent: ron(29000), asOf: date(2028, 2, 29, 23), period: feb) == ron(29000))
        #expect(BudgetMath.projectedMonthEnd(spent: ron(0), asOf: date(2028, 2, 10), period: feb) == ron(0))
        let march = MonthPeriod(containing: date(2026, 3, 1), calendar: cal)  // DST: 29 martie = ziua 29
        #expect(BudgetMath.projectedMonthEnd(spent: ron(2900), asOf: date(2026, 3, 29), period: march) == ron(3100))
    }

    // MARK: monede diferite, overflow, chei

    @Test func differentCurrenciesReturnNil() {
        let eur = Money(minorUnits: 100, currency: .eur)
        let p = MonthPeriod(containing: date(2026, 1, 21), calendar: cal)
        #expect(BudgetMath.progress(spent: eur, limit: ron(1000)) == nil)
        #expect(BudgetMath.crossedThresholds(spent: eur, limit: ron(1000), thresholds: [80]) == nil)
        #expect(BudgetMath.remaining(spent: eur, limit: ron(1000)) == nil)
        #expect(BudgetMath.safeToSpendToday(spent: eur, limit: ron(1000), today: date(2026, 1, 21), period: p) == nil)
    }

    @Test func hugeValuesDoNotCrash() {
        let big = ron(Int64.max)
        #expect(BudgetMath.crossedThresholds(spent: big, limit: big, thresholds: [80, 100]) == [80, 100])
        #expect(BudgetMath.crossedThresholds(spent: ron(1), limit: big, thresholds: [100]) == [])
        #expect(BudgetMath.remaining(spent: ron(Int64.min), limit: big) == big)
        #expect(BudgetMath.remaining(spent: big, limit: ron(Int64.min)) == ron(Int64.min))
        let jan = MonthPeriod(containing: date(2026, 1, 7), calendar: cal)
        #expect(BudgetMath.projectedMonthEnd(spent: big, asOf: date(2026, 1, 7), period: jan) == big)
        #expect(BudgetMath.projectedMonthEnd(spent: ron(Int64.min), asOf: date(2026, 1, 7), period: jan) == ron(Int64.min))
        let p = MonthPeriod(containing: date(2026, 1, 21), calendar: cal)
        #expect(BudgetMath.safeToSpendToday(spent: ron(Int64.min), limit: big, today: date(2026, 1, 21), period: p) != nil)
    }

    @Test func keyIsGregorianEvenWithOtherCalendar() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = cal.timeZone
        #expect(MonthPeriod(containing: date(2026, 3, 15), calendar: buddhist).key == "2026-03")
    }
}
