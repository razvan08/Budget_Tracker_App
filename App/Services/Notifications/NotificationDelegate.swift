import SwiftData
import SwiftUI
import UserNotifications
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
        await MainActor.run { Self.handle(action: action, txID: txID) }
    }

    @MainActor
    static func handle(action: String, txID: UUID?) {
        switch action {
        case TransactionNotifier.confirmAction:
            confirm(txID)
        case TransactionNotifier.changeCategoryAction, UNNotificationDefaultActionIdentifier:
            AppRouter.shared.openPendingInbox(focus: txID)
        default:
            break
        }
    }

    /// Confirmă doar dacă tranzacția e `pending` și confirmabilă; altfel rămâne în inbox. Eșecurile se ignoră.
    @MainActor
    private static func confirm(_ id: UUID?) {
        guard let id, let container = try? SharedModelContainer.container() else { return }
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<BudgetTransaction>(predicate: #Predicate { $0.id == id })
        let store = PendingInboxStore(context: context)
        guard let tx = try? context.fetch(descriptor).first, tx.status == .pending, store.canConfirm(tx) else { return }
        if (try? store.confirm(tx)) != nil {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
