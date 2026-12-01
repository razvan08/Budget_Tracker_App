import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("BudgetStore")
struct BudgetStoreTests {
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Self.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private func makeStack() throws -> (container: ModelContainer, context: ModelContext, store: BudgetStore) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        return (container, context, BudgetStore(context: context))
    }

    private func addTx(_ ctx: ModelContext, minor: Int64, on day: Date, status: TransactionStatus = .confirmed) {
        ctx.insert(BudgetTransaction(amountMinor: minor, date: day, status: status))
    }

    @Test func recurringUpsertDoesNotDuplicate() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        try store.setRecurringTotal(Money(minorUnits: 300_000))
        try store.setRecurringTotal(Money(minorUnits: 350_000))
        let all = try ctx.fetch(FetchDescriptor<BudgetLimit>())
        #expect(all.count == 1)
        #expect(all.first?.limitMinor == 350_000)
        #expect(all.first?.month == nil)
        #expect(try store.totalBudgetCandidates().count == 1)
    }

    @Test func monthOverrideTakesPriorityInSummary() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        try store.setRecurringTotal(Money(minorUnits: 300_000))
        try store.setMonthTotal(Money(minorUnits: 500_000), monthKey: "2026-03")
        addTx(ctx, minor: 10_000, on: date(2026, 3, 5))
        try ctx.save()
        let march = try store.monthlySummary(today: date(2026, 3, 10), calendar: Self.calendar)
        #expect(march.limit?.minorUnits == 500_000)
        let april = try store.monthlySummary(today: date(2026, 4, 10), calendar: Self.calendar)
        #expect(april.limit?.minorUnits == 300_000)
    }

    @Test func spendEntriesExcludePendingAndOtherMonths() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        addTx(ctx, minor: 1_000, on: date(2026, 3, 5))
        addTx(ctx, minor: 2_000, on: date(2026, 3, 31))
        addTx(ctx, minor: 4_000, on: date(2026, 3, 6), status: .pending)
        addTx(ctx, minor: 8_000, on: date(2026, 2, 28))
        addTx(ctx, minor: 16_000, on: date(2026, 4, 1))
        try ctx.save()
        let period = MonthPeriod(containing: date(2026, 3, 15), calendar: Self.calendar)
        let entries = try store.spendEntries(in: period)
        #expect(entries.map(\.amount.minorUnits) == [1_000, 2_000])
    }

    @Test func removeWorks() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        try store.setRecurringTotal(Money(minorUnits: 300_000))
        try store.setMonthTotal(Money(minorUnits: 500_000), monthKey: "2026-03")
        try store.removeMonthTotal(monthKey: "2026-03")
        var all = try ctx.fetch(FetchDescriptor<BudgetLimit>())
        #expect(all.count == 1)
        #expect(all.first?.month == nil)
        try store.removeRecurringTotal()
        all = try ctx.fetch(FetchDescriptor<BudgetLimit>())
        #expect(all.isEmpty)
    }

    @Test func invalidLimitIsRejectedWithoutWriting() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        #expect(throws: BudgetStoreError.invalidLimit) { try store.setRecurringTotal(Money(minorUnits: 0)) }
        #expect(throws: BudgetStoreError.invalidLimit) {
            try store.setMonthTotal(Money(minorUnits: -5), monthKey: "2026-03")
        }
        #expect(try ctx.fetch(FetchDescriptor<BudgetLimit>()).isEmpty)
    }

    @Test func duplicateRecurringUpdatesOneDeterministicallyAndKeepsOthers() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let a = BudgetLimit(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, limitMinor: 100)
        let b = BudgetLimit(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, limitMinor: 200)
        ctx.insert(a); ctx.insert(b)
        try ctx.save()
        try store.setRecurringTotal(Money(minorUnits: 999))
        #expect(a.limitMinor == 999)
        #expect(b.limitMinor == 200)
        #expect(try ctx.fetch(FetchDescriptor<BudgetLimit>()).count == 2)
    }

    @Test func nonTotalScopeIsIgnored() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        ctx.insert(BudgetLimit(scope: .category, limitMinor: 1_000))
        try ctx.save()
        #expect(try store.totalBudgetCandidates().isEmpty)
    }

    @Test func nonBaseCurrencyBudgetIsRejected() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        #expect(throws: BudgetStoreError.unsupportedCurrency) {
            try store.setRecurringTotal(Money(minorUnits: 100_000, currency: .eur))
        }
        #expect(try ctx.fetch(FetchDescriptor<BudgetLimit>()).isEmpty)
    }

    @Test func foreignCurrencyTransactionCountsAtBaseAmount() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let day = date(2026, 6, 10)
        ctx.insert(BudgetTransaction(amountMinor: 1_000, currency: "EUR", amountBaseMinor: 5_000, date: day))
        try ctx.save()
        let entries = try store.spendEntries(in: MonthPeriod(containing: day, calendar: Self.calendar))
        #expect(entries == [SpendEntry(amount: Money(minorUnits: 5_000, currency: .ron), date: day)])
    }

    @Test func entriesOfMerchantWithConfirmedRuleAreRecurring() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let day = date(2026, 6, 10)
        let fixed = BudgetMerchant(canonicalName: "Abonament Demo")
        let draft = BudgetMerchant(canonicalName: "Magazin Test")
        let plain = BudgetMerchant(canonicalName: "Brutăria Demo")
        for m in [fixed, draft, plain] { ctx.insert(m) }
        let confirmedRule = BudgetRecurringRule(expectedAmountMinor: 4_000, isConfirmed: true)
        let draftRule = BudgetRecurringRule(expectedAmountMinor: 900, isConfirmed: false)
        ctx.insert(confirmedRule)
        ctx.insert(draftRule)
        confirmedRule.merchant = fixed
        draftRule.merchant = draft
        for (minor, merchant) in [(4_000, fixed), (900, draft), (500, plain)] as [(Int64, BudgetMerchant)] {
            let tx = BudgetTransaction(amountMinor: minor, date: day)
            ctx.insert(tx)
            tx.merchant = merchant
        }
        addTx(ctx, minor: 100, on: day)
        try ctx.save()
        let entries = try store.spendEntries(in: MonthPeriod(containing: day, calendar: Self.calendar))
        #expect(entries.filter(\.isRecurring).map(\.amount.minorUnits) == [4_000])
        #expect(entries.count == 4)
    }
}
