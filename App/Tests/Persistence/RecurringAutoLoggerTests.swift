import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("RecurringAutoLogger")
struct RecurringAutoLoggerTests {
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    /// Azi = 15 martie 2026, 12:00 UTC; scadența regulii: azi la 08:00; cutover: 1 ianuarie.
    private var now: Date { date(2026, 3, 15, 12) }
    private var due: Date { date(2026, 3, 15, 8) }
    private var since: Date { date(2026, 1, 1) }

    private struct Stack {
        let container: ModelContainer
        let context: ModelContext
        let defaults: UserDefaults
        let suite: String
        let logger: RecurringAutoLogger
        let rule: BudgetRecurringRule
        let merchant: BudgetMerchant
        let category: BudgetCategory

        func cleanUp() { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        func transactions() throws -> [BudgetTransaction] {
            try context.fetch(FetchDescriptor<BudgetTransaction>(sortBy: [SortDescriptor(\.date)]))
        }
    }

    private func makeStack(nextDate: Date, expected: Int64 = 4_000) throws -> Stack {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let suite = "RecurringAutoLoggerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let category = BudgetCategory(name: "Divertisment")
        context.insert(category)
        let merchant = BudgetMerchant(canonicalName: "Streamo")
        context.insert(merchant)
        merchant.defaultCategory = category
        let rule = BudgetRecurringRule(expectedAmountMinor: expected, cadence: .monthly, nextDate: nextDate, isConfirmed: true)
        context.insert(rule)
        rule.merchant = merchant
        try context.save()
        return Stack(container: container, context: context, defaults: defaults, suite: suite,
                     logger: RecurringAutoLogger(context: context, defaults: defaults),
                     rule: rule, merchant: merchant, category: category)
    }

    @Test func materializeCreatesPendingAndAdvancesCursor() throws {
        let s = try makeStack(nextDate: due)
        defer { withExtendedLifetime(s.container) {}; s.cleanUp() }
        let created = try s.logger.materialize(now: now, calendar: calendar, since: since)
        let expectedID = OccurrenceID.make(ruleID: s.rule.id, dueDay: due, calendar: calendar)
        #expect(created == [expectedID])
        let all = try s.transactions()
        #expect(all.count == 1)
        #expect(all[0].id == expectedID)
        #expect(all[0].status == .pending)
        #expect(all[0].source == .recurring)
        #expect(all[0].amountMinor == 4_000)
        #expect(all[0].amountBaseMinor == 4_000)
        #expect(all[0].currency == "RON")
        #expect(all[0].date == due)
        #expect(all[0].merchant?.id == s.merchant.id)
        #expect(all[0].category?.id == s.category.id)
        #expect(s.rule.nextDate == date(2026, 4, 15, 8))
    }

    @Test func secondRunIsIdempotent() throws {
        let s = try makeStack(nextDate: due)
        defer { withExtendedLifetime(s.container) {}; s.cleanUp() }
        _ = try s.logger.materialize(now: now, calendar: calendar, since: since)
        let second = try s.logger.materialize(now: now, calendar: calendar, since: since)
        #expect(second.isEmpty)
        #expect(try s.transactions().count == 1)
        #expect(s.rule.nextDate == date(2026, 4, 15, 8))
    }

    @Test func existingTransactionIsNotOverwritten() throws {
        let s = try makeStack(nextDate: due)
        defer { withExtendedLifetime(s.container) {}; s.cleanUp() }
        _ = try s.logger.materialize(now: now, calendar: calendar, since: since)
        let tx = try #require(try s.transactions().first)
        tx.amountMinor = 5_000
        tx.amountBaseMinor = 5_000
        tx.note = "editat"
        tx.status = .confirmed
        s.rule.nextDate = due // cursorul „se întoarce”: aceeași ocurență e propusă din nou
        try s.context.save()

        let again = try s.logger.materialize(now: now, calendar: calendar, since: since)
        #expect(again.isEmpty)
        let all = try s.transactions()
        #expect(all.count == 1)
        #expect(all[0].amountMinor == 5_000)
        #expect(all[0].note == "editat")
        #expect(all[0].status == .confirmed)
    }

    @Test func existingApplePayPaymentCoversOccurrence() throws {
        let s = try makeStack(nextDate: due)
        defer { withExtendedLifetime(s.container) {}; s.cleanUp() }
        _ = try TransactionLogger(context: s.context).log(
            amountText: "40,00 RON", merchantText: "Streamo", card: nil, now: date(2026, 3, 14, 12))
        let created = try s.logger.materialize(now: now, calendar: calendar, since: since)
        #expect(created.isEmpty)
        let all = try s.transactions()
        #expect(all.count == 1)
        #expect(all[0].source == .applePay)
        #expect(s.rule.nextDate == date(2026, 4, 15, 8))
    }

    @Test func applePayAfterGenerationUpdatesPendingTransaction() throws {
        let s = try makeStack(nextDate: due)
        defer { withExtendedLifetime(s.container) {}; s.cleanUp() }
        let created = try s.logger.materialize(now: now, calendar: calendar, since: since)
        let result = try TransactionLogger(context: s.context).log(
            amountText: "41,50 RON", merchantText: "Streamo", card: "Visa 4242", now: now)
        guard case .logged(let id, let amount, _, _, let status) = result else {
            Issue.record("așteptat .logged"); return
        }
        #expect(id == created[0])
        #expect(amount == Money(minorUnits: 4_150))
        #expect(status == .confirmed)
        let all = try s.transactions()
        #expect(all.count == 1)
        #expect(all[0].source == .applePay)
        #expect(all[0].amountMinor == 4_150)
        #expect(all[0].amountBaseMinor == 4_150)
        #expect(all[0].date == now)
        #expect(all[0].cardLabel == "Visa 4242")
        #expect(all[0].rawMerchant == "Streamo")
        #expect(all[0].category?.id == s.category.id)
        #expect(all[0].status == .confirmed)
        #expect(s.rule.expectedAmountMinor == 4_150)
    }

    @Test func applePayOverConfirmedRecurringIsPendingWithNote() throws {
        let s = try makeStack(nextDate: due)
        defer { withExtendedLifetime(s.container) {}; s.cleanUp() }
        _ = try s.logger.materialize(now: now, calendar: calendar, since: since)
        let recurring = try #require(try s.transactions().first)
        recurring.status = .confirmed
        try s.context.save()

        let result = try TransactionLogger(context: s.context).log(
            amountText: "40,00 RON", merchantText: "Streamo", card: nil, now: now)
        guard case .logged(let id, _, _, _, let status) = result else {
            Issue.record("așteptat .logged"); return
        }
        #expect(id != recurring.id)
        #expect(status == .pending)
        let all = try s.transactions()
        #expect(all.count == 2)
        let payment = try #require(all.first { $0.id == id })
        #expect(payment.source == .applePay)
        #expect(payment.status == .pending)
        #expect(payment.note == String(localized: "Posibilă dublură cu abonamentul"))
        let untouched = try #require(all.first { $0.id == recurring.id })
        #expect(untouched.source == .recurring)
        #expect(untouched.status == .confirmed)
        #expect(untouched.amountMinor == 4_000)
        #expect(s.rule.expectedAmountMinor == 4_000)
    }

    @Test func disabledSwitchDoesNothing() throws {
        let s = try makeStack(nextDate: due)
        defer { withExtendedLifetime(s.container) {}; s.cleanUp() }
        RecurringAutoLogger.setEnabled(false, defaults: s.defaults)
        let created = try s.logger.materialize(now: now, calendar: calendar, since: since)
        #expect(created.isEmpty)
        #expect(try s.transactions().isEmpty)
        #expect(s.rule.nextDate == due)
    }

    @Test func manualAmountEditUpdatesExpectedAmount() throws {
        let s = try makeStack(nextDate: due)
        defer { withExtendedLifetime(s.container) {}; s.cleanUp() }
        _ = try s.logger.materialize(now: now, calendar: calendar, since: since)
        let tx = try #require(try s.transactions().first)
        let draft = ManualExpenseDraft(
            amount: Money(minorUnits: 4_500), merchantName: "Streamo", categoryID: s.category.id,
            date: tx.date, note: nil)
        try ManualEntryStore(context: s.context).updateExpense(tx, with: draft)
        #expect(tx.amountMinor == 4_500)
        #expect(tx.status == .confirmed)
        #expect(tx.source == .recurring)
        #expect(s.rule.expectedAmountMinor == 4_500)
    }

    @Test func editingNonRecurringTransactionLeavesRuleUntouched() throws {
        let s = try makeStack(nextDate: due)
        defer { withExtendedLifetime(s.container) {}; s.cleanUp() }
        let store = ManualEntryStore(context: s.context)
        let tx = try store.createExpense(ManualExpenseDraft(
            amount: Money(minorUnits: 4_000), merchantName: "Streamo", categoryID: s.category.id, date: now, note: nil))
        try store.updateExpense(tx, with: ManualExpenseDraft(
            amount: Money(minorUnits: 9_900), merchantName: "Streamo", categoryID: s.category.id, date: now, note: nil))
        #expect(s.rule.expectedAmountMinor == 4_000)
    }

    @Test func occurrencesBeforeCutoverAreNotGenerated() throws {
        let s = try makeStack(nextDate: due)
        defer { withExtendedLifetime(s.container) {}; s.cleanUp() }
        let created = try s.logger.materialize(now: now, calendar: calendar, since: date(2026, 3, 16))
        #expect(created.isEmpty)
        #expect(try s.transactions().isEmpty)
        #expect(s.rule.nextDate == date(2026, 4, 15, 8))
    }

    @Test func ensureSinceIsSetOnlyOnce() throws {
        let suite = "RecurringAutoLoggerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        #expect(RecurringAutoLogger.isEnabled(defaults: defaults))
        let first = RecurringAutoLogger.ensureSince(now: now, defaults: defaults)
        let second = RecurringAutoLogger.ensureSince(now: now.addingTimeInterval(86_400), defaults: defaults)
        #expect(first == now)
        #expect(second == now)
    }

    @Test func materializeOccurrenceCreatesOnceThenReturnsExistingId() throws {
        let s = try makeStack(nextDate: due)
        defer { withExtendedLifetime(s.container) {}; s.cleanUp() }
        let id = try s.logger.materializeOccurrence(ruleID: s.rule.id, due: due, calendar: calendar)
        #expect(id == OccurrenceID.make(ruleID: s.rule.id, dueDay: due, calendar: calendar))
        #expect(s.rule.nextDate == date(2026, 4, 15, 8))
        let again = try s.logger.materializeOccurrence(ruleID: s.rule.id, due: due, calendar: calendar)
        #expect(again == id)
        #expect(try s.transactions().count == 1)
    }

    @Test func materializeOccurrenceIsNoOpWhenCursorPassedAndTransactionMissing() throws {
        let s = try makeStack(nextDate: due)
        defer { withExtendedLifetime(s.container) {}; s.cleanUp() }
        let id = try #require(try s.logger.materializeOccurrence(ruleID: s.rule.id, due: due, calendar: calendar))
        let tx = try #require(try s.transactions().first { $0.id == id })
        s.context.delete(tx)
        try s.context.save()
        let result = try s.logger.materializeOccurrence(ruleID: s.rule.id, due: due, calendar: calendar)
        #expect(result == nil)
        #expect(try s.transactions().isEmpty)
    }
}
