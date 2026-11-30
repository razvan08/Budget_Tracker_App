import Foundation
import Testing
@testable import BudgetCore

/// Teste de performanță pe ~10.000 de tranzacții sintetice (24 de luni). Pragurile sunt generoase
/// (debug, CI Linux): prind regresii algoritmice (O(n²)), nu micro-variații.
@Suite("Performanță 10k tranzacții", .serialized)
struct PerformanceTests {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        c.firstWeekday = 2
        return c
    }()

    /// Generator congruențial determinist (fără `SystemRandomNumberGenerator`).
    struct SeededRNG: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state ^ (state >> 29)
        }
    }

    static func uuid(_ n: Int) -> UUID {
        UUID(uuidString: "00000000-0000-0000-0000-" + String(format: "%012d", n))!
    }

    struct Dataset {
        var records: [SpendRecord]
        var rows: [TransactionRow]
        var categories: [CategoryNode]
        var observations: [RecurrenceObservation]
        var dedup: [DedupCandidate]
        var now: Date
    }

    /// 10.000 de înregistrări, 24 de luni care se termină la 2026-06-15, 40 de categorii (8 rădăcini × 4 copii
    /// + 8 rădăcini), 300 de comercianți inventați.
    static let data: Dataset = {
        var rng = SeededRNG(state: 42)
        var categories: [CategoryNode] = []
        for r in 0..<8 {
            categories.append(CategoryNode(id: uuid(1000 + r), name: "Categorie \(r)", parentID: nil, sortOrder: r))
            for c in 0..<4 {
                categories.append(CategoryNode(
                    id: uuid(2000 + r * 10 + c), name: "Subcategorie \(r).\(c)", parentID: uuid(1000 + r), sortOrder: c))
            }
        }
        // Total 40 de noduri.
        let merchantNames = (0..<300).map { "MAGAZIN FICTIV \(String(format: "%04d", $0)) BUCURESTI" }
        let now = cal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
        let start = cal.date(byAdding: .month, value: -24, to: now)!
        let span = now.timeIntervalSince(start)

        var records: [SpendRecord] = []
        var rows: [TransactionRow] = []
        var observations: [RecurrenceObservation] = []
        var dedup: [DedupCandidate] = []
        for i in 0..<10_000 {
            let offset = Double(rng.next() % 1_000_000) / 1_000_000 * span
            let date = start.addingTimeInterval(offset)
            let m = Int(rng.next() % 300)
            let cat = categories[Int(rng.next() % UInt64(categories.count))]
            let minor = Int64(rng.next() % 50_000) + 100
            let money = Money(minorUnits: minor, currency: .ron)
            records.append(SpendRecord(
                amount: money, date: date, categoryID: cat.id, merchantID: uuid(5000 + m), merchantName: merchantNames[m]))
            rows.append(TransactionRow(
                id: uuid(100_000 + i), amount: money, date: date, merchantName: merchantNames[m],
                rawMerchant: merchantNames[m] + " RO", categoryID: cat.id, categoryName: cat.name,
                note: i % 7 == 0 ? "notă cu diacritice ăâîșț \(i)" : nil))
            observations.append(RecurrenceObservation(
                transactionID: uuid(100_000 + i), merchantKey: "magazin fictiv \(m)",
                merchantName: merchantNames[m], amount: money, date: date))
            dedup.append(DedupCandidate(
                id: uuid(100_000 + i), amount: money, merchantKey: "magazin fictiv \(m)", date: date, source: .manual))
        }
        // Abonamente lunare sintetice (20 de comercianți × 24 de luni) pentru ca detectorul să aibă ce găsi.
        for s in 0..<20 {
            for month in 0..<24 {
                let d = cal.date(byAdding: .month, value: month, to: start)!
                observations.append(RecurrenceObservation(
                    transactionID: uuid(900_000 + s * 100 + month), merchantKey: "abonament fictiv \(s)",
                    merchantName: "ABONAMENT FICTIV \(s)", amount: Money(minorUnits: 2_999 + Int64(s), currency: .ron),
                    date: d))
            }
        }
        return Dataset(records: records, rows: rows, categories: categories, observations: observations,
                       dedup: dedup, now: now)
    }()

    /// Rulează `body` și verifică că durează sub `limit`; returnează durata (afișată cu `-s` în log).
    @discardableResult
    func measure(_ name: String, limit: Duration = .milliseconds(500), _ body: () -> Void) -> Duration {
        let elapsed = ContinuousClock().measure(body)
        print("PERF \(name): \(elapsed)")
        #expect(elapsed < limit, "\(name) a durat \(elapsed) (limită \(limit))")
        return elapsed
    }

    @Test func datasetShape() {
        let d = Self.data
        #expect(d.records.count == 10_000)
        #expect(d.categories.count == 40)
        #expect(Set(d.records.compactMap(\.merchantID)).count > 250)
    }

    @Test func statsAggregator() {
        let d = Self.data
        var trend: [MonthTotal] = []
        measure("monthlyTrend") { trend = StatsAggregator.monthlyTrend(d.records, months: 24, asOf: d.now, calendar: Self.cal) }
        #expect(trend.count == 24)
        measure("monthOverMonth") { _ = StatsAggregator.monthOverMonth(d.records, asOf: d.now, calendar: Self.cal) }
        var days: [DayTotal] = []
        measure("dailyTotals") { days = StatsAggregator.dailyTotals(d.records, month: d.now, calendar: Self.cal) }
        #expect(days.count == 30)
        var cells: [HourWeekdayCell] = []
        measure("hourWeekdayHeatmap") { cells = StatsAggregator.hourWeekdayHeatmap(d.records, calendar: Self.cal) }
        #expect(cells.count == 168)
        #expect(cells.reduce(0) { $0 + $1.count } == 10_000)
        var weekdays: [(weekday: Int, total: Money)] = []
        measure("weekdayTotals") { weekdays = StatsAggregator.weekdayTotals(d.records, calendar: Self.cal) }
        #expect(weekdays.count == 7)
        // Totalul pe zile ale săptămânii = totalul general.
        #expect(weekdays.reduce(Int64(0)) { $0 + $1.total.minorUnits } == d.records.reduce(Int64(0)) { $0 + $1.amount.minorUnits })
    }

    @Test func spendingBreakdown() {
        let d = Self.data
        var roots: [BreakdownSlice] = []
        measure("byRootCategory") { roots = SpendingBreakdown.byRootCategory(d.records, categories: d.categories) }
        #expect(roots.count == 8)
        var kids: [BreakdownSlice] = []
        measure("children") { kids = SpendingBreakdown.children(of: Self.uuid(1000), d.records, categories: d.categories) }
        #expect(kids.count == 5) // 4 copii + directInParent
        var merchants: [BreakdownSlice] = []
        measure("merchants") { merchants = SpendingBreakdown.merchants(in: nil, d.records, categories: d.categories) }
        #expect(merchants.isEmpty)
        measure("merchants(root)") { merchants = SpendingBreakdown.merchants(in: Self.uuid(1000), d.records, categories: d.categories) }
        #expect(!merchants.isEmpty)
        let period = MonthPeriod(containing: d.now, calendar: Self.cal)
        measure("records(in:)") { _ = SpendingBreakdown.records(d.records, in: period) }
    }

    @Test func monthlyInsights() {
        let d = Self.data
        var insights: [Insight] = []
        let budget = Money(minorUnits: 500_000, currency: .ron)
        measure("MonthlyInsights.compute") {
            insights = MonthlyInsights.compute(records: d.records, budgetLimit: budget, asOf: d.now, calendar: Self.cal)
        }
        #expect(insights.count <= 5)
    }

    @Test func recurrenceDetector() {
        let d = Self.data
        var found: [RecurrenceCandidate] = []
        measure("RecurrenceDetector.detect") {
            found = RecurrenceDetector.detect(d.observations, asOf: d.now, calendar: Self.cal)
        }
        #expect(found.filter { $0.merchantKey.hasPrefix("abonament") }.count == 20)
        var upcoming: [UpcomingPayment] = []
        let to = Self.cal.date(byAdding: .month, value: 3, to: d.now)!
        measure("RecurrenceDetector.upcoming") {
            upcoming = RecurrenceDetector.upcoming(found, from: d.now, to: to, calendar: Self.cal)
        }
        #expect(!upcoming.isEmpty)
        measure("RecurrenceDetector.monthlyCost") { _ = RecurrenceDetector.monthlyCost(found) }
    }

    @Test func deduplicator() {
        let d = Self.data
        let dedup = Deduplicator()
        // Scenariul real: o tranzacție nouă față de toate cele existente; 200 de verificări consecutive.
        var hits = 0
        measure("Deduplicator ×200", limit: .seconds(2)) {
            for candidate in d.dedup.prefix(200) {
                var probe = candidate
                probe.id = Self.uuid(999_999)
                if dedup.duplicate(of: probe, among: d.dedup) != nil { hits += 1 }
            }
        }
        #expect(hits == 200)
    }

    @Test func transactionQuery() {
        let d = Self.data
        var textual: [TransactionRow] = []
        let textFilter = TransactionFilter(query: "fictiv 0042")
        measure("TransactionFilter text", limit: .seconds(2)) {
            textual = textFilter.apply(to: d.rows, now: d.now, calendar: Self.cal)
        }
        // Referința (lentă) e în afara măsurătorii: `apply` == `filter { matches }`.
        #expect(textual == d.rows.filter { textFilter.matches($0, now: d.now, calendar: Self.cal) })
        #expect(!textual.isEmpty)
        var combined: [TransactionRow] = []
        measure("TransactionFilter combinat") {
            let filter = TransactionFilter(
                query: "magazin", categoryIDs: [Self.uuid(1000), Self.uuid(2000)], period: .last30Days,
                minAmount: Money(minorUnits: 1_000, currency: .ron))
            combined = filter.apply(to: d.rows, now: d.now, calendar: Self.cal)
        }
        #expect(combined.count < d.rows.count)
        measure("TransactionFilter sumă", limit: .seconds(2)) {
            let filter = TransactionFilter(query: "45,99 RON")
            _ = filter.apply(to: d.rows, now: d.now, calendar: Self.cal)
        }
        var sections: [TransactionDaySection] = []
        measure("TransactionGrouping.byDay") { sections = TransactionGrouping.byDay(d.rows, calendar: Self.cal) }
        #expect(sections.count > 600)
    }
}
