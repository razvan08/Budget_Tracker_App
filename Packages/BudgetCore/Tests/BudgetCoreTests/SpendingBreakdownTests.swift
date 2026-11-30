// fixtures: mărci reale permise — fixture istoric, anterior regulii — de convertit la nume inventate (ROADMAP M7)
import Foundation
import Testing
@testable import BudgetCore

@Suite("SpendingBreakdown")
struct SpendingBreakdownTests {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        Self.cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }
    func uuid(_ n: Int) -> UUID {
        UUID(uuidString: "00000000-0000-0000-0000-" + String(format: "%012d", n))!
    }
    func rec(
        _ minor: Int64, cat: Int? = nil, merchant: Int? = nil, name: String? = nil,
        day: Int = 10, currency: Currency = .ron
    ) -> SpendRecord {
        SpendRecord(
            amount: Money(minorUnits: minor, currency: currency), date: date(2026, 3, day),
            categoryID: cat.map(uuid), merchantID: merchant.map(uuid), merchantName: name)
    }
    func node(_ n: Int, _ name: String, parent: Int? = nil) -> CategoryNode {
        CategoryNode(id: uuid(n), name: name, parentID: parent.map(uuid), sortOrder: n)
    }

    // 1 Mâncare -> 2 Supermarket, 3 Restaurante ; 4 Transport
    var tree: [CategoryNode] {
        [node(1, "Mâncare"), node(2, "Supermarket", parent: 1), node(3, "Restaurante", parent: 1), node(4, "Transport")]
    }

    @Test func rootRollupMultiLevel() {
        let records = [rec(4599, cat: 2), rec(1000, cat: 3), rec(500, cat: 1), rec(2000, cat: 4)]
        let s = SpendingBreakdown.byRootCategory(records, categories: tree)
        #expect(s.map(\.kind) == [.category(uuid(1)), .category(uuid(4))])
        #expect(s[0].total.minorUnits == 6099)
        #expect(s[0].title == "Mâncare")
        #expect(s[0].count == 3)
    }

    @Test func uncategorizedAndUnknownCategory() {
        let records = [rec(100), rec(200, cat: 99), rec(300, cat: 4)]
        let s = SpendingBreakdown.byRootCategory(records, categories: tree)
        #expect(s.map(\.kind) == [.category(uuid(4)), .uncategorized])
        #expect(s[1].total.minorUnits == 300)
        #expect(s[1].title == nil)
        #expect(s[1].count == 2)
    }

    @Test func missingParentStopsAtLastValidNode() {
        let nodes = [node(5, "Orfan", parent: 77)]
        let s = SpendingBreakdown.byRootCategory([rec(100, cat: 5)], categories: nodes)
        #expect(s.map(\.kind) == [.category(uuid(5))])
    }

    @Test func cycleTerminates() {
        let nodes = [node(1, "A", parent: 2), node(2, "B", parent: 1), node(3, "Self", parent: 3)]
        let s = SpendingBreakdown.byRootCategory(
            [rec(100, cat: 1), rec(50, cat: 3)], categories: nodes)
        #expect(s.count == 2)
        #expect(s.map(\.total.minorUnits) == [100, 50])
        let c = SpendingBreakdown.children(of: uuid(1), [rec(100, cat: 2)], categories: nodes)
        #expect(c.count == 1)
        let m = SpendingBreakdown.merchants(in: uuid(1), [rec(100, cat: 2)], categories: nodes)
        #expect(m.count == 1)
    }

    @Test func childrenWithDirectInParent() {
        let records = [rec(4599, cat: 2), rec(1000, cat: 3), rec(500, cat: 1), rec(2000, cat: 4), rec(10), rec(7, cat: 99)]
        let s = SpendingBreakdown.children(of: uuid(1), records, categories: tree)
        #expect(s.map(\.kind) == [.category(uuid(2)), .category(uuid(3)), .directInParent(uuid(1))])
        #expect(s[2].title == nil)
        #expect(s[2].total.minorUnits == 500)
    }

    @Test func childrenIncludesSubtreeOfChild() {
        let nodes = tree + [node(6, "Fast food", parent: 3)]  // date inconsistente (3 niveluri)
        let s = SpendingBreakdown.children(of: uuid(1), [rec(100, cat: 6)], categories: nodes)
        #expect(s.map(\.kind) == [.category(uuid(3))])
    }

    @Test func merchantsLastNameWins() {
        let records = [
            rec(1000, cat: 2, merchant: 10, name: "LIDL DISCOUNT SRL 0123 BUCURESTI", day: 3),
            rec(500, cat: 2, merchant: 10, name: "Lidl", day: 20),
            rec(300, cat: 2, merchant: 10, name: nil, day: 25),
            rec(200, cat: 2, merchant: 11, name: "KAUFLAND 2341"),
        ]
        let s = SpendingBreakdown.merchants(in: uuid(1), records, categories: tree)
        #expect(s.map(\.kind) == [.merchant(uuid(10)), .merchant(uuid(11))])
        #expect(s[0].title == "Lidl")
        #expect(s[0].total.minorUnits == 1800)
        #expect(s[0].count == 3)
    }

    @Test func merchantWithoutID() {
        let records = [rec(100, cat: 4, merchant: nil, name: "Ceva"), rec(50, cat: 4, merchant: 10, name: "Bolt")]
        let s = SpendingBreakdown.merchants(in: uuid(4), records, categories: tree)
        #expect(s.map(\.kind) == [.unknownMerchant, .merchant(uuid(10))])
        #expect(s[0].kind == .unknownMerchant)
        #expect(s[0].title == nil)
    }

    @Test func merchantsOfUncategorized() {
        let records = [rec(100, merchant: 10, name: "A"), rec(200, cat: 99, merchant: 11, name: "B"), rec(900, cat: 4, merchant: 12, name: "C")]
        let s = SpendingBreakdown.merchants(in: nil, records, categories: tree)
        #expect(s.map(\.kind) == [.merchant(uuid(11)), .merchant(uuid(10))])
    }

    @Test func refundCancelsSlice() {
        let records = [rec(1000, cat: 4), rec(-1000, cat: 4), rec(300, cat: 1)]
        let s = SpendingBreakdown.byRootCategory(records, categories: tree)
        #expect(s.map(\.kind) == [.category(uuid(1))])
        #expect(s[0].share == 1)
    }

    @Test func negativeSliceHasZeroShare() {
        let records = [rec(1000, cat: 1), rec(-200, cat: 4)]
        let s = SpendingBreakdown.byRootCategory(records, categories: tree)
        #expect(s.count == 2)
        #expect(s[1].total.minorUnits == -200)
        #expect(s[1].share == 0)
        #expect(s[0].share == 1)
    }

    @Test func allNonPositiveGivesZeroShare() {
        let s = SpendingBreakdown.byRootCategory([rec(-500, cat: 1)], categories: tree)
        #expect(s.count == 1)
        #expect(s[0].share == 0)
    }

    @Test func otherCurrencyIgnored() {
        let records = [rec(1000, cat: 1), rec(9999, cat: 1, currency: .eur)]
        let s = SpendingBreakdown.byRootCategory(records, categories: tree)
        #expect(s[0].total.minorUnits == 1000)
        let eur = SpendingBreakdown.byRootCategory(records, categories: tree, currency: .eur)
        #expect(eur[0].total == Money(minorUnits: 9999, currency: .eur))
    }

    @Test func shareIsCorrectAndSumsToOne() {
        let records = [rec(100, cat: 1), rec(100, cat: 4), rec(100)]
        let s = SpendingBreakdown.byRootCategory(records, categories: tree)
        let sum = s.reduce(Decimal(0)) { $0 + $1.share }
        #expect(abs(NSDecimalNumber(decimal: sum - 1).doubleValue) < 1e-12)
        let two = SpendingBreakdown.byRootCategory([rec(2500, cat: 1), rec(7500, cat: 4)], categories: tree)
        #expect(two[0].share == Decimal(string: "0.75"))
        #expect(two[1].share == Decimal(string: "0.25"))
    }

    @Test func deterministicOrderTiesByTitleThenUUID() {
        let nodes = [node(1, "Zeta"), node(2, "Alfa"), node(3, "Alfa"), node(4, "Mid")]
        let records = [rec(100, cat: 1), rec(100, cat: 3), rec(100, cat: 2), rec(100, cat: 4), rec(100), rec(100, cat: 4)]
        let s = SpendingBreakdown.byRootCategory(records, categories: nodes)
        #expect(s.map(\.kind) == [.category(uuid(4)), .category(uuid(2)), .category(uuid(3)), .category(uuid(1)), .uncategorized])
        let reversed = SpendingBreakdown.byRootCategory(records.reversed(), categories: nodes.reversed())
        #expect(reversed.map(\.kind) == s.map(\.kind))
    }

    @Test func overflowSaturates() {
        let records = [rec(Int64.max, cat: 1), rec(Int64.max, cat: 1), rec(5, cat: 4)]
        let s = SpendingBreakdown.byRootCategory(records, categories: tree)
        #expect(s[0].total.minorUnits == Int64.max)
        #expect(s[0].share > 0 && s[0].share <= 1)
        let neg = SpendingBreakdown.byRootCategory([rec(Int64.min, cat: 1), rec(Int64.min, cat: 1)], categories: tree)
        #expect(neg[0].total.minorUnits == Int64.min)
    }

    @Test func periodFilterBoundaries() {
        let period = MonthPeriod(containing: date(2026, 3, 15), calendar: Self.cal)
        let at = { (d: Date) in SpendRecord(amount: Money(minorUnits: 1), date: d, categoryID: nil, merchantID: nil, merchantName: nil) }
        let records = [
            at(period.start), at(period.start.addingTimeInterval(-1)),
            at(period.end), at(period.end.addingTimeInterval(-1)),
        ]
        let kept = SpendingBreakdown.records(records, in: period)
        #expect(kept == [records[0], records[3]])
    }

    @Test func emptyInput() {
        #expect(SpendingBreakdown.byRootCategory([], categories: tree).isEmpty)
        #expect(SpendingBreakdown.children(of: uuid(1), [], categories: tree).isEmpty)
        #expect(SpendingBreakdown.merchants(in: nil, [], categories: []).isEmpty)
    }
}
