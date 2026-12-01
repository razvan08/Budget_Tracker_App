import BudgetCore
import Foundation
import SwiftData
@preconcurrency import UserNotifications

/// Programează notificările locale ale abonamentelor (ADR-0005). Best-effort: erorile se înghit.
@MainActor
enum RecurringReminderScheduler {
    private static var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    /// Șterge toate cererile `recurring.*` și le reprogramează din regulile confirmate.
    /// Dezactivat (comutator oprit) ⇒ doar șterge.
    static func resync(context: ModelContext, now: Date = Date(), calendar: Calendar = .current) async {
        await removePending()
        guard RecurringAutoLogger.isEnabled() else { return }
        let status = await TransactionNotifier.authorizationStatus()
        guard status == .authorized || status == .provisional else { return }

        let confirmed = true
        let descriptor = FetchDescriptor<BudgetRecurringRule>(
            predicate: #Predicate { $0.isConfirmed == confirmed }, sortBy: [SortDescriptor(\.nextDate)])
        guard let rules = try? context.fetch(descriptor) else { return }
        let candidates: [ReminderCandidate] = rules.compactMap { rule in
            guard let merchant = rule.merchant, !merchant.canonicalName.isEmpty, rule.expectedAmountMinor > 0 else {
                return nil
            }
            return ReminderCandidate(
                ruleID: rule.id, merchantName: merchant.canonicalName,
                amount: Money(minorUnits: rule.expectedAmountMinor, currency: Currency(rawValue: rule.currency)),
                nextDate: rule.nextDate, hasCategory: merchant.defaultCategory != nil)
        }
        for plan in RecurringReminderPlanner.plan(candidates: candidates, now: now, calendar: calendar) {
            let draft = RecurringNotificationContent.make(
                merchantName: plan.candidate.merchantName, amount: plan.candidate.amount, due: plan.candidate.nextDate,
                occId: plan.occId, ruleID: plan.candidate.ruleID, hasCategory: plan.candidate.hasCategory)
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: plan.triggerDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(request(for: draft, trigger: trigger))
        }
    }

    /// Pentru tranzacțiile `recurring` create azi după 10:00, fără notificare livrată cu acel id: postează imediat.
    static func postImmediateIfNeeded(
        createdIDs: [UUID], context: ModelContext, now: Date = Date(), calendar: Calendar = .current
    ) async {
        guard !createdIDs.isEmpty else { return }
        let status = await TransactionNotifier.authorizationStatus()
        guard status == .authorized || status == .provisional else { return }
        let delivered = Set(await center.deliveredNotifications().map { $0.request.identifier })
        for id in createdIDs {
            var descriptor = FetchDescriptor<BudgetTransaction>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard let tx = (try? context.fetch(descriptor))?.first, tx.source == .recurring,
                  RecurringReminderPlanner.shouldPostImmediately(due: tx.date, now: now, calendar: calendar),
                  !delivered.contains(RecurringNotificationContent.identifier(occId: id)),
                  let merchantName = tx.merchant?.canonicalName, !merchantName.isEmpty else { continue }
            let draft = RecurringNotificationContent.make(
                merchantName: merchantName,
                amount: Money(minorUnits: tx.amountMinor, currency: Currency(rawValue: tx.currency)),
                due: tx.date, occId: id,
                ruleID: tx.merchant?.recurringRules.first(where: { $0.isConfirmed })?.id,
                hasCategory: tx.category != nil)
            try? await center.add(request(for: draft, trigger: nil))
        }
    }

    /// Șterge notificarea livrată `recurring.<occId>` (după reconciliere cu o plată reală sau confirmare).
    static func removeDelivered(occId: UUID) async {
        let identifier = RecurringNotificationContent.identifier(occId: occId)
        let delivered = await center.deliveredNotifications()
        if delivered.contains(where: { $0.request.identifier == identifier }) {
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
        }
    }

    private static func removePending() async {
        let pending = await center.pendingNotificationRequests()
        let ids = pending.map(\.identifier).filter { $0.hasPrefix(RecurringNotificationContent.identifierPrefix) }
        if !ids.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ids) }
    }

    private static func request(for draft: NotificationDraft, trigger: UNNotificationTrigger?) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = draft.title
        content.body = draft.body
        content.sound = .default
        content.categoryIdentifier = draft.categoryIdentifier
        content.userInfo = draft.userInfo
        return UNNotificationRequest(identifier: draft.identifier ?? UUID().uuidString, content: content, trigger: trigger)
    }
}
