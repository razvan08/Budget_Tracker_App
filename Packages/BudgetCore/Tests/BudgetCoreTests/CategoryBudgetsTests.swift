import Foundation
import Testing
@testable import BudgetCore

@Suite("CategoryBudgets")
struct CategoryBudgetsTests {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        return c
    }()
    var cal: Calendar { Self.cal }

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        Self.cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }
    func uuid(_ n: Int) -> UUID { UUID(uuidString: "00000000-0000-0000-0000-" + String(format: "%012d", n))! }
    func ron(_ minor: Int64, _ currency: Currency = .ron) -> Money { Money(minorUnits: minor, currency: currency) }

    let food = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
    let groceries = UUID(uuidString: "10000000-0000-0000-0000-000000000002")!
    let transport = UUID(uuidString: "10000000-0000-0000-0000-000000000003")!
    var nodes: [CategoryNode] {
        [
            CategoryNode(id: food, name: "Mâncare", parentID: nil, sortOrder: 0),
            CategoryNode(id: groceries, name: "Alimente", parentID: food, sortOrder: 0),
            CategoryNode(id: transport, name: "Transport", parentID: nil, sortOrder: 1),
        ]
    }
    func record(_ minor: Int64, _ d: Date, _ cat: UUID?, _ currency: Currency = .ron) -> SpendRecord {
        SpendRecord(amount: ron(minor, currency), date: d, categoryID: cat, merchantID: nil, merchantName: nil)
    }
    func budget(_ n: Int, _ cat: UUID, _ month: String? = nil, _ limit: Int64 = 10_000,
                _ currency: Currency = .ron, thresholds: [Int] = [80, 100]) -> CategoryBudgetCandidate {
        CategoryBudgetCandidate(id: uuid(n), categoryID: cat, month: month, limit: ron(limit, currency),
                                alertThresholds: thresholds)
    }
    func statuses(_ b: [CategoryBudgetCandidate], _ r: [SpendRecord], today: Date? = nil) -> [CategoryBudgetStatus] {
        CategoryBudgets.statuses(b, records: r, categories: nodes, today: today ?? date(2026, 3, 15), calendar: cal)
    }

    // MARK: effective

    @Test func specificBeatsRecurring() {
        let rec = budget(1, food, nil, 100)
        let spec = budget(2, food, "2026-03", 200)
        #expect(CategoryBudgets.effective([rec, spec], monthKey: "2026-03") == [spec])
        #expect(CategoryBudgets.effective([rec, spec], monthKey: "2026-04") == [rec])
    }

    @Test func multipleCategoriesAndMinIDOnDuplicates() {
        let a1 = budget(5, food), a2 = budget(3, food), t = budget(9, transport, "2026-03")
        let other = budget(1, transport, "2026-04")
        let result = CategoryBudgets.effective([a1, a2, t, other], monthKey: "2026-03")
        #expect(result.count == 2)
        #expect(result.contains(a2))
        #expect(result.contains(t))
        #expect(CategoryBudgets.effective([], monthKey: "2026-03").isEmpty)
    }

    // MARK: statuses

    @Test func rollupIncludesSubcategoriesAndPeriodOnly() {
        let r = [
            record(2_000, date(2026, 3, 2), food),
            record(3_000, date(2026, 3, 3), groceries),
            record(9_999, date(2026, 2, 28), groceries),   // luna trecută
            record(9_999, date(2026, 4, 1, 0), groceries), // luna viitoare
            record(500, date(2026, 3, 4), transport),
            record(700, date(2026, 3, 4), nil),
        ]
        let s = statuses([budget(1, food), budget(2, transport), budget(3, groceries)], r)
        let byCat = Dictionary(uniqueKeysWithValues: s.map { ($0.categoryID, $0) })
        #expect(byCat[food]?.spent == ron(5_000))
        #expect(byCat[groceries]?.spent == ron(3_000))
        #expect(byCat[transport]?.spent == ron(500))
        #expect(byCat[food]?.progress == Decimal(string: "0.5"))
        #expect(byCat[food]?.remaining == ron(5_000))
        #expect(byCat[food]?.monthKey == "2026-03")
    }

    @Test func refundsReduceSpent() {
        let s = statuses([budget(1, food)], [record(6_000, date(2026, 3, 2), groceries),
                                              record(-1_500, date(2026, 3, 5), groceries)])
        #expect(s[0].spent == ron(4_500))
        #expect(s[0].crossedThresholds.isEmpty)
        let neg = statuses([budget(1, food)], [record(-500, date(2026, 3, 5), food)])
        #expect(neg[0].spent == ron(-500))
        #expect(neg[0].projectedMonthEnd == ron(0))
    }

    @Test func otherCurrencyIgnored() {
        let eur = budget(1, food, nil, 10_000, .eur)
        #expect(statuses([eur], [record(100, date(2026, 3, 2), food)]).isEmpty)
        let s = statuses([budget(2, food)], [record(100, date(2026, 3, 2), food),
                                              record(9_000, date(2026, 3, 2), food, .eur)])
        #expect(s[0].spent == ron(100))
    }

    @Test func deletedCategoryIgnored() {
        let ghost = UUID(uuidString: "10000000-0000-0000-0000-0000000000ff")!
        let s = statuses([budget(1, ghost), budget(2, food)], [])
        #expect(s.map(\.categoryID) == [food])
    }

    @Test func overspendAndThresholdsAndProjection() {
        let s = statuses([budget(1, food, nil, 10_000)], [record(12_000, date(2026, 3, 10), food)],
                         today: date(2026, 3, 10))
        #expect(s[0].crossedThresholds == [80, 100])
        #expect(s[0].remaining == ron(-2_000))
        #expect(s[0].progress == Decimal(string: "1.2"))
        #expect(s[0].projectedMonthEnd == ron(12_000 * 31 / 10 + 0)) // 37 200
    }

    @Test func projectionHiddenEarlyAndFixedNotExtrapolated() {
        let early = statuses([budget(1, food, nil, 10_000)], [record(12_000, date(2026, 3, 2), food)],
                             today: date(2026, 3, 6))
        #expect(early[0].projectedMonthEnd == nil)
        let fixed = SpendRecord(
            amount: ron(10_000), date: date(2026, 3, 1), categoryID: food, merchantID: nil, merchantName: nil,
            isRecurring: true)
        let s = statuses([budget(1, food, nil, 10_000)], [fixed, record(1_000, date(2026, 3, 5), food)],
                         today: date(2026, 3, 10))
        #expect(s[0].projectedMonthEnd == ron(10_000 + 1_000 * 31 / 10))  // 13 100
    }

    @Test func zeroLimit() {
        let s = statuses([budget(1, food, nil, 0)], [record(500, date(2026, 3, 2), food)])
        #expect(s[0].progress == 0)
        #expect(s[0].crossedThresholds.isEmpty)
        #expect(s[0].remaining == ron(-500))
    }

    @Test func deterministicSorting() {
        let r = [record(5_000, date(2026, 3, 2), food), record(5_000, date(2026, 3, 2), transport),
                 record(9_000, date(2026, 3, 2), groceries)]
        let b = [budget(1, food), budget(2, transport), budget(3, groceries)]
        let s = statuses(b, r)
        #expect(s.map(\.categoryID) == [food, groceries, transport]) // 1.4, 0.9, 0.5
        #expect(statuses(b.reversed(), r.reversed()) == s)
    }

    // MARK: planner

    func plan(_ s: [CategoryBudgetStatus], total: MonthlyBudgetSummary? = nil, totalID: UUID? = nil,
              sent: Set<String> = []) -> (alerts: [BudgetAlert], alsoMarkSent: Set<String>) {
        BudgetAlertPlanner.plan(categoryStatuses: s, total: total, totalBudgetID: totalID, alreadySent: sent)
    }

    @Test func eightyThenHundred() {
        let b = [budget(1, transport)]
        let at80 = statuses(b, [record(8_500, date(2026, 3, 2), transport)])
        let p1 = plan(at80)
        #expect(p1.alerts.map(\.threshold) == [80])
        #expect(p1.alerts[0].key == "\(transport.uuidString)|2026-03|80")
        #expect(p1.alerts[0].categoryID == transport)
        #expect(p1.alsoMarkSent.isEmpty)

        let sent = Set(p1.alerts.map(\.key))
        #expect(plan(at80, sent: sent).alerts.isEmpty)

        let at100 = statuses(b, [record(10_500, date(2026, 3, 2), transport)])
        let p2 = plan(at100, sent: sent)
        #expect(p2.alerts.map(\.threshold) == [100])
        #expect(p2.alsoMarkSent.isEmpty)
        #expect(plan(at100, sent: sent.union(p2.alerts.map(\.key))).alerts.isEmpty)
    }

    @Test func jumpStraightTo100() {
        let at100 = statuses([budget(1, transport)], [record(10_000, date(2026, 3, 2), transport)])
        let p = plan(at100)
        #expect(p.alerts.map(\.threshold) == [100])
        #expect(p.alsoMarkSent == ["\(transport.uuidString)|2026-03|80"])
    }

    @Test func newMonthResetsKeys() {
        let b = [budget(1, transport)]
        let march = statuses(b, [record(10_000, date(2026, 3, 2), transport)])
        let sent = Set(plan(march).alerts.map(\.key))
        let april = statuses(b, [record(9_000, date(2026, 4, 2), transport)], today: date(2026, 4, 20))
        let p = plan(april, sent: sent)
        #expect(p.alerts.map(\.monthKey) == ["2026-04"])
        #expect(p.alerts.map(\.threshold) == [80])
    }

    @Test func totalBudgetIncluded() {
        let entries = [SpendEntry(amount: ron(9_000), date: date(2026, 3, 2))]
        let totalBudget = BudgetLimitCandidate(id: uuid(50), month: nil, limit: ron(10_000))
        let summary = MonthlyBudgetCalculator.summarize(
            entries: entries, budget: totalBudget, today: date(2026, 3, 15), calendar: cal)
        let cats = statuses([budget(1, transport)], [record(8_000, date(2026, 3, 2), transport)])
        let p = plan(cats, total: summary, totalID: uuid(50))
        #expect(p.alerts.count == 2)
        #expect(p.alerts[0].categoryID == nil)
        #expect(p.alerts[0].budgetID == uuid(50))
        #expect(p.alerts[0].threshold == 80)
        #expect(p.alerts[1].categoryID == transport)
        // Fără id sau fără limită: total ignorat.
        #expect(plan(cats, total: summary, totalID: nil).alerts.count == 1)
        let noLimit = MonthlyBudgetCalculator.summarize(entries: entries, budget: nil, today: date(2026, 3, 15), calendar: cal)
        #expect(plan(cats, total: noLimit, totalID: uuid(50)).alerts.count == 1)
    }

    @Test func customThresholds() {
        let s = statuses([budget(1, food, nil, 10_000, thresholds: [50, 90])], [record(9_500, date(2026, 3, 2), food)])
        let p = plan(s)
        #expect(p.alerts.map(\.threshold) == [90])
        #expect(p.alsoMarkSent == ["\(food.uuidString)|2026-03|50"])
    }

    @Test func monthOverrideDoesNotResendAlert() {
        let recurring = budget(1, transport, nil, 10_000)
        let r = [record(8_500, date(2026, 3, 2), transport)]
        let sent = Set(plan(statuses([recurring], r)).alerts.map(\.key))
        #expect(sent.count == 1)
        let override = budget(2, transport, "2026-03", 10_000)
        let p = plan(statuses([recurring, override], r), sent: sent)
        #expect(p.alerts.isEmpty)
        #expect(p.alsoMarkSent.isEmpty)
    }

    @Test func totalWithoutLimitNoAlertAndTotalKeyPrefix() {
        let entries = [SpendEntry(amount: ron(9_000), date: date(2026, 3, 2))]
        let noLimit = MonthlyBudgetCalculator.summarize(entries: entries, budget: nil, today: date(2026, 3, 15), calendar: cal)
        #expect(plan([], total: noLimit, totalID: uuid(50)).alerts.isEmpty)
        let withLimit = MonthlyBudgetCalculator.summarize(
            entries: entries, budget: BudgetLimitCandidate(id: uuid(50), month: nil, limit: ron(10_000)),
            today: date(2026, 3, 15), calendar: cal)
        let alerts = plan([], total: withLimit, totalID: uuid(50)).alerts
        #expect(alerts.count == 1)
        #expect(alerts[0].key == "total|2026-03|80")
        #expect(alerts[0].key.hasPrefix("total|"))
    }
}
