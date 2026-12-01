import Foundation
import SwiftData

/// Configurația înregistrării automate pentru apelanți: de unde se citește comutatorul / cutover-ul
/// și dacă se ating notificările. Testele folosesc un `UserDefaults(suiteName:)` efemer și `syncNotifications: false`.
@MainActor
struct AutoLogConfig {
    var defaults: UserDefaults = RecurringAutoLogger.sharedDefaults
    var syncNotifications = true
}

/// Punct unic de intrare pentru apelanți (foreground, `LogTransactionIntent`, ecranul Abonamente, Setări).
/// Best-effort: `run` înghite erorile; `applyData` le întoarce ca apelantul să le poată afișa.
@MainActor
enum RecurringAutoLogRunner {
    /// Partea de date, sincronă: comutator pornit → materializează scadențele (ADR-0005);
    /// oprit → doar avansează cursorul (`rollForward`), fără materializare în paralel.
    /// Întoarce id-urile tranzacțiilor create și eroarea (dacă există).
    @discardableResult
    static func applyData(
        context: ModelContext, now: Date = Date(), calendar: Calendar = .current,
        defaults: UserDefaults = RecurringAutoLogger.sharedDefaults
    ) -> (created: [UUID], error: Error?) {
        if RecurringAutoLogger.isEnabled(defaults: defaults) {
            let since = RecurringAutoLogger.ensureSince(now: now, defaults: defaults)
            do {
                let created = try RecurringAutoLogger(context: context, defaults: defaults).materialize(
                    now: now, calendar: calendar, since: since)
                return (created, nil)
            } catch {
                return ([], error)
            }
        }
        do {
            try RecurringStore(context: context).rollForward(now: now, calendar: calendar)
            return ([], nil)
        } catch {
            return ([], error)
        }
    }

    /// Partea de notificări: notificare imediată pentru scadențele create azi după ora programată + resync
    /// (resync programează la 10:00 și scadențele de azi create înainte de 10:00).
    static func syncNotifications(
        created: [UUID], context: ModelContext, now: Date = Date(), calendar: Calendar = .current,
        defaults: UserDefaults = RecurringAutoLogger.sharedDefaults
    ) async {
        if !created.isEmpty {
            await RecurringReminderScheduler.postImmediateIfNeeded(
                createdIDs: created, context: context, now: now, calendar: calendar)
        }
        await RecurringReminderScheduler.resync(context: context, now: now, calendar: calendar, defaults: defaults)
    }

    static func run(
        context: ModelContext, now: Date = Date(), calendar: Calendar = .current,
        defaults: UserDefaults = RecurringAutoLogger.sharedDefaults
    ) async {
        let result = applyData(context: context, now: now, calendar: calendar, defaults: defaults)
        await syncNotifications(created: result.created, context: context, now: now, calendar: calendar, defaults: defaults)
    }
}
