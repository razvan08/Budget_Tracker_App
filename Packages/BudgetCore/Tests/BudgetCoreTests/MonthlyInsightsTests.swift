import Foundation
import Testing

@testable import BudgetCore

@Suite struct MonthlyInsightsTests {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        return c
    }()
    static let food = UUID(uuidString: "00000000-0000-0000-0000-0000000000F1")!
    static let fun = UUID(uuidString: "00000000-0000-0000-0000-0000000000F2")!
    static let shopA = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    static let shopB = UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!

    /// `m`/`d` la ora 12:00 în 2026.
    static func day(_ m: Int, _ d: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: m, day: d, hour: hour))!
    }

    static func rec(
        _ ron: Int64, _ m: Int, _ d: Int, cat: UUID? = nil, merchant: UUID? = nil,
        name: String? = nil, currency: Currency = .ron
    ) -> SpendRecord {
        SpendRecord(
            amount: Money(minorUnits: ron * currency.minorUnitScale, currency: currency), date: day(m, d),
            categoryID: cat, merchantID: merchant, merchantName: name)
    }

    static func run(_ records: [SpendRecord], budget: Money? = nil, month: Int = 6, dayOfMonth: Int = 15, limit: Int = 5) -> [Insight] {
        MonthlyInsights.compute(
            records: records, budgetLimit: budget, currency: .ron, asOf: day(month, dayOfMonth),
            calendar: calendar, limit: limit)
    }

    @Test func emptyMonthGivesNoInsights() {
        #expect(Self.run([]).isEmpty)
        // doar luna trecută are date
        #expect(Self.run([Self.rec(500, 5, 3, cat: Self.food)]).isEmpty)
    }

    @Test func noPreviousMonthMeansNoDeltas() {
        let out = Self.run([Self.rec(400, 6, 3, cat: Self.food), Self.rec(300, 6, 4, cat: Self.fun)])
        #expect(!out.contains { if case .categoryIncrease = $0.kind { true } else { false } })
        #expect(!out.contains { if case .totalChange = $0.kind { true } else { false } })
    }

    @Test func categoryIncreaseAboveThreshold() {
        let out = Self.run([Self.rec(200, 5, 3, cat: Self.food), Self.rec(300, 6, 3, cat: Self.food)])
        let inc = out.first { if case .categoryIncrease = $0.kind { true } else { false } }
        guard case let .categoryIncrease(cat, cur, prev, pct)? = inc?.kind else {
            Issue.record("lipsește categoryIncrease"); return
        }
        #expect(cat == Self.food && pct == 50)
        #expect(cur.minorUnits == 30_000 && prev.minorUnits == 20_000)
    }

    @Test func categoryDecreaseAboveThreshold() {
        let out = Self.run([Self.rec(400, 5, 3, cat: Self.food), Self.rec(200, 6, 3, cat: Self.food)])
        let dec = out.first { if case .categoryDecrease = $0.kind { true } else { false } }
        guard case let .categoryDecrease(_, _, _, pct)? = dec?.kind else {
            Issue.record("lipsește categoryDecrease"); return
        }
        #expect(pct == 50)
    }

    @Test(arguments: [
        (100, 115),  // +15% < prag
        (100, 85),  // -15% < prag
        (1000, 1190),  // +19% < prag
    ] as [(Int64, Int64)])
    func belowPercentThresholdIgnored(prev: Int64, cur: Int64) {
        let out = Self.run([Self.rec(prev, 5, 3, cat: Self.food), Self.rec(cur, 6, 3, cat: Self.food)])
        #expect(!out.contains { if case .categoryIncrease = $0.kind { true } else { false } })
        #expect(!out.contains { if case .categoryDecrease = $0.kind { true } else { false } })
    }

    @Test func absoluteMinimumSuppressesTinyChanges() {
        // 5 -> 10 lei: +100% dar sub minimul absolut
        let out = Self.run([Self.rec(5, 5, 3, cat: Self.food), Self.rec(10, 6, 3, cat: Self.food)])
        #expect(out.isEmpty)
    }

    @Test func percentRoundsDeterministically() {
        #expect(MonthlyInsights.percent(1, of: 3) == 33)
        #expect(MonthlyInsights.percent(2, of: 3) == 67)
        #expect(MonthlyInsights.percent(5, of: 200) == 2)  // 2.5 -> bancar 2
        #expect(MonthlyInsights.percent(-1, of: 3) == -33)
        #expect(MonthlyInsights.percent(1, of: 0) == nil)
    }

    @Test func projectedOverBudget() {
        // 15 zile, 750 RON => 1500 proiectat pe 30 de zile
        let out = Self.run([Self.rec(750, 6, 2)], budget: Money(minorUnits: 100_000))
        guard case let .projectedOverBudget(p, l)? = out.first(where: { $0.id == "projectedOverBudget" })?.kind else {
            Issue.record("lipsește proiecția"); return
        }
        #expect(p.minorUnits == 150_000 && l.minorUnits == 100_000)
    }

    @Test func projectedUnderBudget() {
        let out = Self.run([Self.rec(300, 6, 2)], budget: Money(minorUnits: 100_000))
        guard case let .projectedUnderBudget(p, _)? = out.first(where: { $0.id == "projectedUnderBudget" })?.kind else {
            Issue.record("lipsește proiecția"); return
        }
        #expect(p.minorUnits == 60_000)
    }

    @Test func noProjectionBeforeSevenDaysOrWithoutBudget() {
        let records = [Self.rec(750, 6, 2)]
        let early = Self.run(records, budget: Money(minorUnits: 100_000), dayOfMonth: 6)
        #expect(!early.contains { $0.id.hasPrefix("projected") })
        let atSeven = Self.run(records, budget: Money(minorUnits: 100_000), dayOfMonth: 7)
        #expect(atSeven.contains { $0.id.hasPrefix("projected") })
        #expect(!Self.run(records).contains { $0.id.hasPrefix("projected") })
    }

    @Test func topMerchant() {
        let out = Self.run([
            Self.rec(120, 6, 2, merchant: Self.shopA, name: "Magazin Test A"),
            Self.rec(80, 6, 5, merchant: Self.shopA, name: "Magazin Test A"),
            Self.rec(150, 6, 6, merchant: Self.shopB, name: "Brutăria Demo"),
        ])
        guard case let .topMerchant(id, name, total, count)? = out.first(where: { $0.id.hasPrefix("topMerchant") })?.kind else {
            Issue.record("lipsește topMerchant"); return
        }
        #expect(id == Self.shopA && name == "Magazin Test A" && count == 2 && total.minorUnits == 20_000)
    }

    @Test func orderingIsStableAndLimited() {
        let records = [
            Self.rec(200, 5, 3, cat: Self.food), Self.rec(400, 6, 3, cat: Self.food, merchant: Self.shopA, name: "Cofetăria Exemplu"),
            Self.rec(300, 6, 4, cat: Self.fun, merchant: Self.shopA, name: "Cofetăria Exemplu"),
        ]
        let budget = Money(minorUnits: 100_000)
        let all = Self.run(records, budget: budget, limit: 10)
        #expect(all.count >= 3)
        #expect(all == all.sorted { $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id })
        #expect(all == Self.run(records.reversed(), budget: budget, limit: 10))
        #expect(Self.run(records, budget: budget, limit: 2) == Array(all.prefix(2)))
        #expect(Self.run(records, budget: budget, limit: 0).isEmpty)
    }

    @Test func foreignCurrenciesIgnored() {
        let eur = Self.rec(900, 6, 3, cat: Self.food, currency: .eur)
        #expect(Self.run([eur]).isEmpty)
        let out = Self.run([Self.rec(200, 5, 3, cat: Self.food), Self.rec(300, 6, 3, cat: Self.food), eur])
        guard case let .categoryIncrease(_, cur, _, _)? = out.first(where: { $0.id.hasPrefix("categoryIncrease") })?.kind else {
            Issue.record("lipsește"); return
        }
        #expect(cur.minorUnits == 30_000)
    }

    @Test func weekendShareDetected() {
        // 2026-06-06 și 06-07 sunt sâmbătă/duminică
        let weekend = (0..<5).map { Self.rec(100, 6, $0 < 3 ? 6 : 7) }
        let out = Self.run(weekend + [Self.rec(100, 6, 3)], dayOfMonth: 20)
        guard case let .weekendShare(p)? = out.first(where: { $0.id == "weekendShare" })?.kind else {
            Issue.record("lipsește weekendShare"); return
        }
        #expect(p == 83)
        let weekdays = (1...6).map { Self.rec(100, 6, $0 == 6 ? 8 : $0) }  // luni-vineri
        #expect(!Self.run(weekdays, dayOfMonth: 20).contains { $0.id == "weekendShare" })
        // sub 14 zile scurse nu raportăm, chiar dacă ponderea e mare
        #expect(!Self.run(weekend + [Self.rec(100, 6, 3)], dayOfMonth: 13).contains { $0.id == "weekendShare" })
    }

    @Test func futureRecordsAreIgnored() {
        #expect(Self.run([Self.rec(900, 6, 20)]).isEmpty)
    }

    @Test func firstDayOfMonthHasNoComparisons() {
        let out = Self.run([Self.rec(200, 5, 1, cat: Self.food), Self.rec(900, 6, 1, cat: Self.food)], dayOfMonth: 1)
        #expect(!out.contains { $0.id.hasPrefix("categoryIncrease") || $0.id == "totalChange" })
    }

    @Test func saturatesAtInt64Max() {
        let big = SpendRecord(
            amount: Money(minorUnits: Int64.max), date: Self.day(6, 2), categoryID: nil, merchantID: nil, merchantName: nil)
        let out = Self.run([big, big], budget: Money(minorUnits: 100_000))
        #expect(out.contains { $0.id == "projectedOverBudget" })
        #expect(MonthlyInsights.percent(Int64.max, of: 1) == Int(100 * Decimal(Int64.max) > Decimal(Int.max) ? Int.max : 0))
    }

    @Test func invalidBudgetIgnored() {
        let records = [Self.rec(750, 6, 2)]
        #expect(!Self.run(records, budget: Money(minorUnits: 0)).contains { $0.id.hasPrefix("projected") })
        #expect(!Self.run(records, budget: Money(minorUnits: -5)).contains { $0.id.hasPrefix("projected") })
        let eur = Money(minorUnits: 100_000, currency: .eur)
        #expect(!Self.run(records, budget: eur).contains { $0.id.hasPrefix("projected") })
    }

    @Test func idsContainNoFinancialData() {
        let out = Self.run([Self.rec(750, 6, 2, cat: Self.food)])
        #expect(out.first { $0.id == "biggestExpense" } != nil)
    }
}
