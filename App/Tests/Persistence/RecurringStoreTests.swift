import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("RecurringStore")
struct RecurringStoreTests {
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        Self.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }

    private func makeStack() throws -> (container: ModelContainer, context: ModelContext, store: RecurringStore) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        return (container, context, RecurringStore(context: context))
    }

    /// Comerciant cu `count` plăți lunare de 50,00 (în ultimele luni dinainte de `asOf`), pentru detector.
    private func seedMonthly(_ ctx: ModelContext, name: String, count: Int, asOf: Date) throws -> BudgetMerchant {
        let merchant = BudgetMerchant(canonicalName: name)
        ctx.insert(merchant)
        for i in 0..<count {
            let when: Date = Self.calendar.date(byAdding: .month, value: -(i + 1), to: asOf) ?? asOf
            let tx = BudgetTransaction(amountMinor: 5_000, date: when)
            ctx.insert(tx)
            tx.merchant = merchant
        }
        try ctx.save()
        return merchant
    }

    private func firstCandidate(_ store: RecurringStore, asOf: Date) throws -> RecurrenceCandidate {
        let obs = try store.observations(months: 14, asOf: asOf, calendar: Self.calendar)
        let found = RecurrenceDetector.detect(obs, asOf: asOf, calendar: Self.calendar)
        return try #require(found.first)
    }

    @Test func observationsFilterAndRange() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let asOf = date(2026, 6, 15)
        let merchant = BudgetMerchant(canonicalName: "Serviciu Test A")
        ctx.insert(merchant)
        let okTx = BudgetTransaction(amountMinor: 4_000, date: date(2026, 5, 1))
        let pendingTx = BudgetTransaction(amountMinor: 4_100, date: date(2026, 5, 2), status: .pending)
        let negativeTx = BudgetTransaction(amountMinor: -4_200, date: date(2026, 5, 3))
        let noMerchantTx = BudgetTransaction(amountMinor: 4_300, date: date(2026, 5, 4))
        let oldTx = BudgetTransaction(amountMinor: 4_400, date: date(2024, 1, 1))
        for tx in [okTx, pendingTx, negativeTx, oldTx] { ctx.insert(tx); tx.merchant = merchant }
        ctx.insert(noMerchantTx)
        try ctx.save()
        let obs = try store.observations(months: 14, asOf: asOf, calendar: Self.calendar)
        #expect(obs.count == 1)
        #expect(obs.first?.transactionID == okTx.id)
        #expect(obs.first?.merchantKey == merchant.id.uuidString)
        #expect(obs.first?.merchantName == "Serviciu Test A")
        #expect(obs.first?.amount.minorUnits == 4_000)
    }

    @Test func confirmCreatesThenUpdatesWithoutDuplicating() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let asOf = date(2026, 6, 15)
        let merchant = try seedMonthly(ctx, name: "Serviciu Test B", count: 5, asOf: asOf)
        let candidate = try firstCandidate(store, asOf: asOf)
        #expect(candidate.merchantKey == merchant.id.uuidString)
        try store.confirm(candidate)
        let first = try store.rules()
        #expect(first.count == 1)
        #expect(first.first?.isConfirmed == true)
        #expect(first.first?.merchantID == merchant.id)
        #expect(first.first?.cadence == .monthly)
        #expect(first.first?.nextDate == candidate.nextDate)
        try store.confirm(candidate)
        let second = try store.rules()
        #expect(second.count == 1)
        #expect(second.first?.id == first.first?.id)
    }

    @Test func dismissCreatesUnconfirmedRule() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let merchant = BudgetMerchant(canonicalName: "Magazin Test C")
        ctx.insert(merchant)
        try ctx.save()
        try store.dismiss(merchantKey: merchant.id.uuidString)
        let all = try store.rules()
        #expect(all.count == 1)
        #expect(all.first?.isConfirmed == false)
        #expect(all.first?.merchantID == merchant.id)
    }

    @Test func deleteRemovesRule() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let merchant = BudgetMerchant(canonicalName: "Magazin Test C")
        ctx.insert(merchant)
        try ctx.save()
        try store.dismiss(merchantKey: merchant.id.uuidString)
        let all = try store.rules()
        let ruleID = try #require(all.first?.id)
        try store.delete(ruleID: ruleID)
        #expect(try store.rules().isEmpty)
        try store.delete(ruleID: ruleID)
    }

    @Test func rollForwardMonthlyClampsToEndOfFebruary() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let rule = BudgetRecurringRule(expectedAmountMinor: 1_000, cadence: .monthly,
                                       nextDate: date(2026, 1, 31), isConfirmed: true)
        ctx.insert(rule)
        try ctx.save()
        try store.rollForward(now: date(2026, 2, 5), calendar: Self.calendar)
        #expect(try store.rules().first?.nextDate == date(2026, 2, 28))
    }

    @Test func rollForwardWeeklyAndSkipsUnconfirmedAndFuture() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let weekly = BudgetRecurringRule(expectedAmountMinor: 100, cadence: .weekly,
                                         nextDate: date(2026, 3, 1), isConfirmed: true)
        let unconfirmed = BudgetRecurringRule(expectedAmountMinor: 100, cadence: .weekly,
                                              nextDate: date(2026, 3, 1), isConfirmed: false)
        let future = BudgetRecurringRule(expectedAmountMinor: 100, cadence: .weekly,
                                         nextDate: date(2026, 4, 1), isConfirmed: true)
        for rule in [weekly, unconfirmed, future] { ctx.insert(rule) }
        try ctx.save()
        try store.rollForward(now: date(2026, 3, 16), calendar: Self.calendar)
        #expect(weekly.nextDate == date(2026, 3, 22))
        #expect(unconfirmed.nextDate == date(2026, 3, 1))
        #expect(future.nextDate == date(2026, 4, 1))
    }

    @Test func invalidMerchantKeyThrowsWithoutWriting() throws {
        let (container, _, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        #expect(throws: RecurringStoreError.invalidMerchantKey) {
            try store.dismiss(merchantKey: "not-a-uuid")
        }
        #expect(throws: RecurringStoreError.merchantNotFound) {
            try store.dismiss(merchantKey: UUID().uuidString)
        }
        #expect(try store.rules().isEmpty)
    }

    @Test func rollForwardDoesNotDriftAcrossCalls() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let rule = BudgetRecurringRule(expectedAmountMinor: 1_000, cadence: .monthly,
                                       nextDate: date(2026, 1, 31), isConfirmed: true)
        ctx.insert(rule)
        try ctx.save()
        try store.rollForward(now: date(2026, 2, 5), calendar: Self.calendar)
        #expect(rule.nextDate == date(2026, 2, 28))
        try store.rollForward(now: date(2026, 3, 5), calendar: Self.calendar)
        #expect(rule.nextDate == date(2026, 3, 31))
    }

    @Test func rollForwardKeepsPaymentDueToday() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let rule = BudgetRecurringRule(expectedAmountMinor: 1_000, cadence: .monthly,
                                       nextDate: date(2026, 3, 10, hour: 9), isConfirmed: true)
        ctx.insert(rule)
        try ctx.save()
        try store.rollForward(now: date(2026, 3, 10, hour: 18), calendar: Self.calendar)
        #expect(rule.nextDate == date(2026, 3, 10, hour: 9))
    }

    @Test func observationsDefaultWindowCoversYearlyPayments() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let merchant = BudgetMerchant(canonicalName: "Domeniu")
        ctx.insert(merchant)
        let first = BudgetTransaction(amountMinor: 9_000, date: date(2024, 6, 1))
        let second = BudgetTransaction(amountMinor: 9_000, date: date(2025, 6, 1))
        for tx in [first, second] { ctx.insert(tx); tx.merchant = merchant }
        try ctx.save()
        let obs = try store.observations(asOf: date(2025, 12, 1), calendar: Self.calendar)
        #expect(obs.count == 2)
    }

    @Test func dismissedMerchantKeysListsOnlyUnconfirmed() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let dismissed = BudgetMerchant(canonicalName: "Magazin Test C")
        let confirmedMerchant = BudgetMerchant(canonicalName: "Serviciu Test A")
        ctx.insert(dismissed)
        ctx.insert(confirmedMerchant)
        let rule = BudgetRecurringRule(expectedAmountMinor: 1_000, isConfirmed: true)
        ctx.insert(rule)
        rule.merchant = confirmedMerchant
        try ctx.save()
        try store.dismiss(merchantKey: dismissed.id.uuidString)
        #expect(try store.dismissedMerchantKeys() == [dismissed.id.uuidString])
    }
}
