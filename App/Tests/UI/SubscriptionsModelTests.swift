import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("Abonamente (model)")
struct SubscriptionsModelTests {
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        Self.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }

    private func rule(
        key: UUID? = UUID(), amount: Int64 = 4_999, cadence: RecurrenceCadence = .monthly,
        next: Date, confirmed: Bool = true
    ) -> RecurringRuleItem {
        RecurringRuleItem(
            id: UUID(), merchantID: key, merchantName: "StreamFlix",
            expectedAmount: Money(minorUnits: amount), cadence: cadence, nextDate: next, isConfirmed: confirmed)
    }

    private func candidate(key: String, next: Date) -> RecurrenceCandidate {
        RecurrenceCandidate(
            merchantKey: key, merchantName: "Sala Atlas", cadence: .monthly,
            typicalAmount: Money(minorUnits: 15_000), amountVaries: false, lastDate: next,
            nextDate: next, occurrences: 4, confidence: 1)
    }

    @Test func ruleConvertsToCandidate() throws {
        let id = UUID()
        let next = date(2026, 7, 5)
        let converted = try #require(
            SubscriptionsLogic.candidate(from: rule(key: id, amount: 2_500, cadence: .quarterly, next: next)))
        #expect(converted.merchantKey == id.uuidString)
        #expect(converted.cadence == .quarterly)
        #expect(converted.typicalAmount.minorUnits == 2_500)
        #expect(converted.nextDate == next)
        #expect(converted.merchantName == "StreamFlix")
    }

    @Test func unconfirmedOrMerchantlessRuleHasNoCandidate() {
        let next = date(2026, 7, 5)
        #expect(SubscriptionsLogic.candidate(from: rule(next: next, confirmed: false)) == nil)
        #expect(SubscriptionsLogic.candidate(from: rule(key: nil, next: next)) == nil)
    }

    @Test func foreignCurrencyRuleHasNoCandidate() {
        var foreign = rule(next: date(2026, 7, 5))
        foreign.expectedAmount = Money(minorUnits: 999, currency: .usd)
        #expect(SubscriptionsLogic.candidate(from: foreign) == nil)
    }

    @Test func groupsPaymentsByDayInOrder() {
        let a = UpcomingPayment(merchantKey: "a", merchantName: nil, cadence: .monthly,
                                date: date(2026, 7, 10, hour: 9), amount: Money(minorUnits: 1_000))
        let b = UpcomingPayment(merchantKey: "b", merchantName: nil, cadence: .monthly,
                                date: date(2026, 7, 10, hour: 18), amount: Money(minorUnits: 2_500))
        let c = UpcomingPayment(merchantKey: "c", merchantName: nil, cadence: .weekly,
                                date: date(2026, 7, 3), amount: Money(minorUnits: 700))
        let days = SubscriptionsLogic.groupByDay([a, b, c], calendar: Self.calendar)
        #expect(days.count == 2)
        #expect(days[0].day == Self.calendar.startOfDay(for: date(2026, 7, 3)))
        #expect(days[1].payments.count == 2)
        #expect(days[1].total.minorUnits == 3_500)
    }

    @Test func projectedConfirmedRulesFillTheWindow() {
        let now = date(2026, 7, 1)
        let window = SubscriptionsLogic.window(now: now, calendar: Self.calendar)
        let weekly = SubscriptionsLogic.candidate(from: rule(cadence: .weekly, next: date(2026, 7, 2)))
        let payments = RecurrenceDetector.upcoming(
            weekly.map { [$0] } ?? [], from: window.from, to: window.to, calendar: Self.calendar)
        #expect(payments.count == 5)
        #expect(SubscriptionsLogic.groupByDay(payments, calendar: Self.calendar).count == 5)
    }

    @Test func suggestionsExcludeDismissedAndConfirmed() {
        let next = date(2026, 7, 5)
        let all = ["k1", "k2", "k3"].map { candidate(key: $0, next: next) }
        let filtered = SubscriptionsLogic.suggestions(all, dismissed: ["k1"], confirmed: ["k3"])
        #expect(filtered.map(\.merchantKey) == ["k2"])
    }

    @Test func confirmMovesSuggestionToConfirmed() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        defer { withExtendedLifetime(container) {} }
        let context = ModelContext(container)
        let now = date(2026, 6, 15)
        let merchant = BudgetMerchant(canonicalName: "Serviciu Test C")
        context.insert(merchant)
        for i in 1...5 {
            let tx = BudgetTransaction(
                amountMinor: 5_000, date: Self.calendar.date(byAdding: .month, value: -i, to: now) ?? now)
            context.insert(tx)
            tx.merchant = merchant
        }
        try context.save()

        let model = SubscriptionsModel()
        model.reload(context: context, now: now, calendar: Self.calendar)
        let suggestion = try #require(model.suggestions.first)
        #expect(suggestion.merchantKey == merchant.id.uuidString)
        #expect(model.confirmed.isEmpty)

        model.confirm(suggestion, context: context, now: now, calendar: Self.calendar)
        #expect(model.errorMessage == nil)
        #expect(model.suggestions.isEmpty)
        #expect(model.confirmed.count == 1)
        #expect(model.confirmed.first?.merchantID == merchant.id)
        #expect(model.monthlyCost.minorUnits == 5_000)
        #expect(model.confirmTick == 1)
        #expect(!model.calendarDays.isEmpty)

        let confirmedRule = try #require(model.confirmed.first)
        model.delete(confirmedRule, context: context, now: now, calendar: Self.calendar)
        #expect(model.confirmed.isEmpty)
    }

    @Test func dismissRemovesSuggestionWithoutConfirming() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        defer { withExtendedLifetime(container) {} }
        let context = ModelContext(container)
        let now = date(2026, 6, 15)
        let merchant = BudgetMerchant(canonicalName: "Serviciu Test D")
        context.insert(merchant)
        for i in 1...5 {
            let tx = BudgetTransaction(
                amountMinor: 5_000, date: Self.calendar.date(byAdding: .month, value: -i, to: now) ?? now)
            context.insert(tx)
            tx.merchant = merchant
        }
        try context.save()
        let model = SubscriptionsModel()
        model.reload(context: context, now: now, calendar: Self.calendar)
        let suggestion = try #require(model.suggestions.first)
        model.dismiss(suggestion, context: context, now: now, calendar: Self.calendar)
        #expect(model.suggestions.isEmpty)
        #expect(model.confirmed.isEmpty)
        #expect(model.confirmTick == 0)
    }
}
