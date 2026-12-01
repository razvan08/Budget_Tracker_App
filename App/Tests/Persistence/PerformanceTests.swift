import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

/// Plase de siguranță pentru M7 (10.000 de tranzacții): pragurile sunt generoase (prind regresii de tip
/// „încarcă tot / N+1”, nu variații de CI). Datele sunt sintetice și deterministe; store in-memory.
@MainActor
@Suite(.serialized)
struct PerformanceTests {
    private static let transactionCount = 10_000
    private static let merchantCount = 300
    /// Prinde N+1 / scanări complete, nu variații de runner. Simulatorul pe runner-ele macOS Intel
    /// (folosite cât GitHub nu are capacitate pe arm64) e ~1,5× mai lent; o regresie reală (N+1) e de ordinul 10×.
    #if arch(x86_64)
    private static let limit: Duration = .seconds(7)
    #else
    private static let limit: Duration = .seconds(4)
    #endif

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// „Acum” fix: 15 noiembrie 2026; datele merg 24 de luni înapoi.
    private static let now = utc.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 12))!

    /// Generator pseudo-aleator determinist (LCG) — rulări reproductibile.
    private struct Lcg {
        var state: UInt64
        mutating func next(_ bound: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(bound))
        }
    }

    private struct Fixture {
        let container: ModelContainer
        let context: ModelContext
        let confirmedInLastSixMonths: Int
        let confirmedInCurrentMonth: Int
    }

    private func makeFixture() throws -> Fixture {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let suite = "perf-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try CategorySeeder(defaults: defaults).seedIfNeeded(in: context)
        let categories = try context.fetch(FetchDescriptor<BudgetCategory>())
        try #require(!categories.isEmpty)

        var merchants: [BudgetMerchant] = []
        for index in 0..<Self.merchantCount {
            let merchant = BudgetMerchant(canonicalName: "Comerciant Fictiv \(index)")
            context.insert(merchant)
            merchants.append(merchant)
        }
        try context.save()

        let calendar = Self.utc
        let sixMonthsStart = MonthPeriod(containing: Self.now, calendar: calendar)
        let recentStart = calendar.date(byAdding: .month, value: -5, to: sixMonthsStart.start)!
        let monthStart = sixMonthsStart.start
        let spanSeconds = Int(Self.now.timeIntervalSince(calendar.date(byAdding: .month, value: -24, to: monthStart)!))
        let earliest = calendar.date(byAdding: .month, value: -24, to: monthStart)!

        var rng = Lcg(state: 42)
        var inSix = 0
        var inMonth = 0
        for index in 0..<Self.transactionCount {
            let date = earliest.addingTimeInterval(TimeInterval(rng.next(spanSeconds)))
            // ~1 din 20 în așteptare; ~1 din 25 rambursare (sumă negativă).
            let status: TransactionStatus = index % 20 == 0 ? .pending : .confirmed
            let amount = Int64(100 + rng.next(50_000)) * (index % 25 == 0 ? -1 : 1)
            let tx = BudgetTransaction(amountMinor: amount, date: date, status: status,
                                       rawMerchant: "COMERCIANT FICTIV \(index % Self.merchantCount)")
            context.insert(tx)
            tx.merchant = merchants[rng.next(merchants.count)]
            tx.category = categories[rng.next(categories.count)]
            if status == .confirmed, date >= recentStart, date <= Self.now { inSix += 1 }
            if status == .confirmed, date >= monthStart, date <= Self.now { inMonth += 1 }
            if (index + 1) % 1000 == 0 { try context.save() }  // batch save
        }
        try context.save()
        try BudgetStore(context: context).setRecurringTotal(Money(minorUnits: 500_000))
        return Fixture(container: container, context: context,
                       confirmedInLastSixMonths: inSix, confirmedInCurrentMonth: inMonth)
    }

    private func measure<T>(_ label: String, _ work: () throws -> T) rethrows -> T {
        let clock = ContinuousClock()
        var result: T?
        let elapsed = try clock.measure { result = try work() }
        #expect(elapsed < Self.limit, "\(label) a durat \(elapsed) (prag \(Self.limit))")
        return result!
    }

    @Test func hotPathsStayFastWithTenThousandTransactions() throws {
        let fixture = try makeFixture()
        defer { withExtendedLifetime(fixture.container) {} }
        let context = fixture.context
        let calendar = Self.utc
        let spending = SpendingStore(context: context)
        let period = MonthPeriod(containing: Self.now, calendar: calendar)

        let month = try measure("SpendingStore.records(o lună)") { try spending.records(in: period) }
        #expect(month.count > 0)
        #expect(month.count == fixture.confirmedInCurrentMonth)
        #expect(month.map(\.date) == month.map(\.date).sorted())

        let six = try measure("SpendingStore.records(6 luni)") {
            try spending.records(lastMonths: 6, asOf: Self.now, calendar: calendar)
        }
        // Luna curentă se întinde până la sfârșitul lunii, dar datele sintetice se opresc la `now`.
        #expect(six.count == fixture.confirmedInLastSixMonths)
        #expect(six.count > month.count)

        let summary = try measure("BudgetStore.monthlySummary") {
            try BudgetStore(context: context).monthlySummary(today: Self.now, calendar: calendar)
        }
        #expect(summary.limit?.minorUnits == 500_000)

        let snapshot = try measure("WidgetSnapshotBuilder.make") {
            try WidgetSnapshotBuilder.make(context: context, now: Self.now, calendar: calendar)
        }
        #expect(snapshot.recent.count == WidgetSnapshot.maxRecent)
        #expect(snapshot.spentMinor == summary.spent.minorUnits)

        let nodes = try measure("SpendingStore.categoryNodes") { try spending.categoryNodes() }
        #expect(!nodes.isEmpty)

        // Fluxul „Tendințe”: 6 luni + luna + luna precedentă (cum le cere TrendsModel).
        let previousStart = calendar.date(byAdding: .month, value: -1, to: period.start)!
        let trendsRecords = try measure("Trends: records(luna precedentă + curentă)") {
            try spending.records(from: previousStart, to: period.end)
        }
        #expect(trendsRecords.count >= month.count)
        let trend = measure("StatsAggregator.monthlyTrend") {
            StatsAggregator.monthlyTrend(six, months: 6, asOf: Self.now, calendar: calendar, currency: .ron)
        }
        #expect(trend.count == 6)

        let breakdown = measure("SpendingBreakdown.byRootCategory") {
            SpendingBreakdown.byRootCategory(six, categories: nodes, currency: .ron)
        }
        #expect(!breakdown.isEmpty)

        let observations = try measure("RecurringStore.observations") {
            try RecurringStore(context: context).observations(asOf: Self.now, calendar: calendar)
        }
        #expect(!observations.isEmpty)

        _ = try measure("CategoryBudgetStore.statuses") {
            try CategoryBudgetStore(context: context).statuses(today: Self.now, calendar: calendar)
        }
    }
}
