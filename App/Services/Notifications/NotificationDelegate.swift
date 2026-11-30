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

final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NotificationResponder()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        let txID = (response.notification.request.content.userInfo[TransactionNotificationContent.txIDKey] as? String)
            .flatMap { UUID(uuidString: $0) }
        let identifier = response.notification.request.identifier
        if response.notification.request.content.categoryIdentifier == BudgetAlertContent.category {
            await MainActor.run { AppRouter.shared.selectedTab = .dashboard }
            return
        }
        let confirmed = await MainActor.run { Self.handle(action: action, txID: txID) }
        if confirmed {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
            if action == TransactionNotifier.confirmAction {
                await Self.evaluateBudgetAlerts()
            }
        }
    }

    /// Best-effort, după o confirmare reușită; erorile se înghit.
    @MainActor
    private static func evaluateBudgetAlerts() async {
        guard let container = try? SharedModelContainer.container() else { return }
        await BudgetAlertService.evaluate(container: container)
    }

    /// `true` dacă tranzacția a fost confirmată din notificare.
    @MainActor
    static func handle(action: String, txID: UUID?) -> Bool {
        switch action {
        case TransactionNotifier.confirmAction:
            return confirm(txID)
        case TransactionNotifier.changeCategoryAction, UNNotificationDefaultActionIdentifier:
            open(txID)
        default:
            break
        }
        return false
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
