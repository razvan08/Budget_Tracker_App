import Foundation
import SwiftData

/// Punct unic de intrare pentru apelanți (foreground, `LogTransactionIntent`, ecranul Abonamente, Setări).
/// Best-effort: erorile se înghit.
@MainActor
enum RecurringAutoLogRunner {
    /// Partea de date, sincronă: comutator pornit → materializează scadențele (ADR-0005);
    /// oprit → doar avansează cursorul (`rollForward`), fără materializare în paralel.
    /// Întoarce id-urile tranzacțiilor create.
    @discardableResult
    static func applyData(context: ModelContext, now: Date = Date(), calendar: Calendar = .current) -> [UUID] {
        if RecurringAutoLogger.isEnabled() {
            let since = RecurringAutoLogger.ensureSince(now: now)
            return (try? RecurringAutoLogger(context: context).materialize(
                now: now, calendar: calendar, since: since)) ?? []
        }
        try? RecurringStore(context: context).rollForward(now: now, calendar: calendar)
        return []
    }

    /// Partea de notificări: notificare imediată pentru scadențele create azi după ora programată + resync.
    static func syncNotifications(
        created: [UUID], context: ModelContext, now: Date = Date(), calendar: Calendar = .current
    ) async {
        if !created.isEmpty {
            await RecurringReminderScheduler.postImmediateIfNeeded(
                createdIDs: created, context: context, now: now, calendar: calendar)
        }
        await RecurringReminderScheduler.resync(context: context, now: now, calendar: calendar)
    }

    static func run(context: ModelContext, now: Date = Date(), calendar: Calendar = .current) async {
        let created = applyData(context: context, now: now, calendar: calendar)
        await syncNotifications(created: created, context: context, now: now, calendar: calendar)
    }
}
