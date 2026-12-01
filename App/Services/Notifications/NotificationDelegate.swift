import SwiftData
import SwiftUI
@preconcurrency import UserNotifications
import WidgetKit

/// Setează delegate-ul și categoriile la pornire (inclusiv la lansarea din notificare).
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = NotificationResponder.shared
        TransactionNotifier.registerCategories()
        return true
    }
}

/// Delegate-ul NU este izolat pe MainActor și folosește variantele cu completion handler:
/// variantele `async` ale protocolului provoacă crash de izolare (dispatch_assert_queue) la runtime
/// cu Swift 6 / iOS 18+ când sunt implementate într-o clasă neizolată. Din `response` (non-Sendable)
/// se extrag doar string-uri, iar munca reală rulează explicit pe MainActor.
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NotificationResponder()

    /// `completionHandler` e apelat de sistem pe orice thread și o singură dată; îl apelăm o singură dată.
    private struct Completion<T>: @unchecked Sendable {
        let call: (T) -> Void
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let request = response.notification.request
        let tap = NotificationTap.parse(
            actionIdentifier: response.actionIdentifier,
            categoryIdentifier: request.content.categoryIdentifier,
            requestIdentifier: request.identifier,
            txIDString: request.content.userInfo[TransactionNotificationContent.txIDKey] as? String,
            ruleIDString: request.content.userInfo[RecurringNotificationContent.ruleIDKey] as? String,
            dueString: request.content.userInfo[RecurringNotificationContent.dueKey] as? String)
        let done = Completion<Void> { completionHandler() }
        Task { @MainActor in
            await Self.perform(tap)
            done.call(())
        }
    }

    @MainActor
    static func perform(_ tap: NotificationTap) async {
        switch tap {
        case .budgetAlert:
            AppRouter.shared.selectedTab = .dashboard
        case .open(let id, let occurrence):
            await materializeIfNeeded(id, occurrence)
            open(id)
        case .confirm(let id, let identifier, let occurrence):
            await materializeIfNeeded(id, occurrence)
            if confirm(id) {
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
                await evaluateBudgetAlerts()
            }
        case .ignore:
            break
        }
    }

    /// Notificare de abonament: dacă tranzacția nu există încă, o creează (idempotent, ADR-0005),
    /// apoi reprogramează notificările (cursorul a avansat). Best-effort.
    @MainActor
    private static func materializeIfNeeded(_ id: UUID?, _ occurrence: NotificationTap.RecurringOccurrence?) async {
        guard let id, let occurrence, fetch(id).tx == nil,
              let container = try? SharedModelContainer.container() else { return }
        let context = ModelContext(container)
        let created = try? RecurringAutoLogger(context: context).materializeOccurrence(
            ruleID: occurrence.ruleID, due: occurrence.due)
        if created != nil { await RecurringReminderScheduler.resync(context: context) }
    }

    /// Best-effort, după o confirmare reușită; erorile se înghit.
    @MainActor
    private static func evaluateBudgetAlerts() async {
        guard let container = try? SharedModelContainer.container() else { return }
        await BudgetAlertService.evaluate(container: container)
    }

    /// Pending ⇒ inbox; deja confirmată ⇒ editorul tranzacției.
    @MainActor
    private static func open(_ id: UUID?) {
        guard let id else { AppRouter.shared.openPendingInbox(focus: nil); return }
        if let tx = fetch(id).tx, tx.status != .pending {
            AppRouter.shared.openTransaction(id)
        } else {
            AppRouter.shared.openPendingInbox(focus: id)
        }
    }

    @MainActor
    private static func fetch(_ id: UUID) -> (tx: BudgetTransaction?, context: ModelContext?) {
        guard let container = try? SharedModelContainer.container() else { return (nil, nil) }
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<BudgetTransaction>(predicate: #Predicate { $0.id == id })
        return ((try? context.fetch(descriptor).first) ?? nil, context)
    }

    /// Confirmă doar dacă e `pending` și confirmabilă; altfel o duce pe utilizator în inbox.
    @MainActor
    private static func confirm(_ id: UUID?) -> Bool {
        guard let id else { return false }
        let (tx, context) = fetch(id)
        guard let tx, let context else { AppRouter.shared.openPendingInbox(focus: id); return false }
        let store = PendingInboxStore(context: context)
        guard tx.status == .pending, store.canConfirm(tx) else {
            AppRouter.shared.openPendingInbox(focus: id)
            return false
        }
        guard (try? store.confirm(tx)) != nil else { return false }
        WidgetCenter.shared.reloadAllTimelines()
        return true
    }
}
