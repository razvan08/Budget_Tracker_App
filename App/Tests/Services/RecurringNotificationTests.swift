import BudgetCore
import Foundation
import Testing
@testable import Budget

@Suite("RecurringNotification")
struct RecurringNotificationTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }
    private func date(_ d: Int, _ h: Int = 0, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: d, hour: h))!
    }
    private let ruleID = UUID()
    private let occId = UUID()

    private func draft(hasCategory: Bool = true) -> NotificationDraft {
        RecurringNotificationContent.make(
            merchantName: "Serviciu Test", amount: Money(minorUnits: 4599, currency: .ron),
            due: Date(timeIntervalSince1970: 1_800_000_000), occId: occId, ruleID: ruleID, hasCategory: hasCategory)
    }

    @Test func titleAndBody() {
        let d = draft()
        #expect(d.title.contains("Serviciu Test"))
        #expect(d.title.contains(MoneyFormatter.format(Money(minorUnits: 4599, currency: .ron))))
        #expect(d.body == String(localized: "Confirmă sau modifică suma"))
    }

    @Test func identifierAndCategory() {
        #expect(draft().identifier == "recurring." + occId.uuidString)
        #expect(draft(hasCategory: true).categoryIdentifier == "TRANSACTION_PENDING")
        #expect(draft(hasCategory: false).categoryIdentifier == "TRANSACTION_LOGGED")
    }

    @Test func userInfoHasOnlyIDsAndDate() {
        let info = draft().userInfo
        #expect(Set(info.keys) == ["txID", "ruleID", "due"])
        #expect(info["txID"] == occId.uuidString)
        #expect(info["ruleID"] == ruleID.uuidString)
        #expect(!info.values.contains { $0.contains("Serviciu") || $0.contains("RON") || $0.contains("lei") })
    }

    @Test func tapParsesOccurrence() throws {
        let info = draft().userInfo
        let tap = NotificationTap.parse(
            actionIdentifier: "CONFIRM", categoryIdentifier: "TRANSACTION_PENDING",
            requestIdentifier: "recurring." + occId.uuidString, txIDString: info["txID"],
            ruleIDString: info["ruleID"], dueString: info["due"])
        let expected = NotificationTap.RecurringOccurrence(ruleID: ruleID, due: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(tap == .confirm(txID: occId, identifier: "recurring." + occId.uuidString, occurrence: expected))
    }

    @Test func tapWithoutOrWithInvalidOccurrenceKeepsOldBehavior() {
        let open = NotificationTap.parse(
            actionIdentifier: "CHANGE_CATEGORY", categoryIdentifier: "TRANSACTION_LOGGED",
            requestIdentifier: "r", txIDString: occId.uuidString, ruleIDString: "x", dueString: "y")
        #expect(open == .open(txID: occId))
    }

    @Test func triggerIsTenAMOnDueDay() {
        let trigger = RecurringReminderPlanner.triggerDate(for: date(5, 0), calendar: calendar)
        #expect(trigger == date(5, 10))
    }

    @Test func pastTriggerTodayIsSkipped() {
        let c = ReminderCandidate(
            ruleID: ruleID, merchantName: "A", amount: Money(minorUnits: 100, currency: .ron),
            nextDate: date(5), hasCategory: true)
        #expect(RecurringReminderPlanner.plan(candidates: [c], now: date(5, 11), calendar: calendar).isEmpty)
        #expect(RecurringReminderPlanner.plan(candidates: [c], now: date(5, 9), calendar: calendar).count == 1)
    }

    @Test func capKeepsNearest() {
        let candidates = (1...60).map { i in
            ReminderCandidate(
                ruleID: UUID(), merchantName: "M\(i)", amount: Money(minorUnits: 100, currency: .ron),
                nextDate: date(1, month: 1).addingTimeInterval(Double(i) * 86_400 * 2), hasCategory: false)
        }.reversed()
        let plans = RecurringReminderPlanner.plan(
            candidates: Array(candidates), now: date(1, month: 1).addingTimeInterval(-86_400), calendar: calendar)
        #expect(plans.count == 50)
        #expect(plans.first?.candidate.merchantName == "M1")
        #expect(plans.last?.candidate.merchantName == "M50")
    }

    @Test func zeroAmountSkipped() {
        let c = ReminderCandidate(
            ruleID: ruleID, merchantName: "A", amount: Money(minorUnits: 0, currency: .ron),
            nextDate: date(9), hasCategory: true)
        #expect(RecurringReminderPlanner.plan(candidates: [c], now: date(1), calendar: calendar).isEmpty)
    }

    @Test func immediatePostOnlyTodayAfterTen() {
        #expect(RecurringReminderPlanner.shouldPostImmediately(due: date(5), now: date(5, 11), calendar: calendar))
        #expect(!RecurringReminderPlanner.shouldPostImmediately(due: date(5), now: date(5, 9), calendar: calendar))
        #expect(!RecurringReminderPlanner.shouldPostImmediately(due: date(4), now: date(5, 11), calendar: calendar))
    }

    @Test func tapIsoDueRoundTripAndInvalidRuleID() {
        let due = Date(timeIntervalSince1970: 1_800_000_000)
        let ok = NotificationTap.parse(
            actionIdentifier: "CHANGE_CATEGORY", categoryIdentifier: "TRANSACTION_LOGGED", requestIdentifier: "r",
            txIDString: occId.uuidString, ruleIDString: ruleID.uuidString, dueString: due.formatted(.iso8601))
        #expect(ok == .open(txID: occId, occurrence: NotificationTap.RecurringOccurrence(ruleID: ruleID, due: due)))
        let bad = NotificationTap.parse(
            actionIdentifier: "CHANGE_CATEGORY", categoryIdentifier: "TRANSACTION_LOGGED", requestIdentifier: "r",
            txIDString: occId.uuidString, ruleIDString: "nu-e-uuid", dueString: due.formatted(.iso8601))
        #expect(bad == .open(txID: occId))
    }

    @Test func todayTriggerOnlyBeforeTen() {
        #expect(RecurringReminderPlanner.todayTrigger(due: date(5, 0), now: date(5, 9), calendar: calendar) == date(5, 10))
        #expect(RecurringReminderPlanner.todayTrigger(due: date(5, 0), now: date(5, 10), calendar: calendar) == nil)
        #expect(RecurringReminderPlanner.todayTrigger(due: date(5, 0), now: date(5, 11), calendar: calendar) == nil)
        #expect(RecurringReminderPlanner.todayTrigger(due: date(6, 0), now: date(5, 9), calendar: calendar) == nil)
        #expect(RecurringReminderPlanner.todayTrigger(due: date(4, 0), now: date(5, 9), calendar: calendar) == nil)
    }
}
