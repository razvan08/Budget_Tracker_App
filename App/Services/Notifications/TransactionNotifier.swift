import Foundation
@preconcurrency import UserNotifications

/// Notificări locale (fără push). Best-effort: erorile se înghit, salvarea plății nu depinde de ele.
enum TransactionNotifier {
    static let confirmAction = "CONFIRM"
    static let changeCategoryAction = "CHANGE_CATEGORY"

    static func registerCategories() {
        let confirm = UNNotificationAction(
            identifier: confirmAction, title: String(localized: "Confirmă"), options: [])
        let change = UNNotificationAction(
            identifier: changeCategoryAction, title: String(localized: "Schimbă categoria"), options: [.foreground])
        let logged = UNNotificationCategory(
            identifier: TransactionNotificationContent.loggedCategory,
            actions: [change], intentIdentifiers: [], options: [])
        let pending = UNNotificationCategory(
            identifier: TransactionNotificationContent.pendingCategory,
            actions: [confirm, change], intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([logged, pending])
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Se apelează DOAR din ecranul de configurare (acțiune explicită a utilizatorului).
    @discardableResult
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Postează doar dacă permisiunea există deja; nu o cere niciodată.
    static func post(_ draft: NotificationDraft) async {
        let status = await authorizationStatus()
        guard status == .authorized || status == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = draft.title
        content.body = draft.body
        content.sound = .default
        content.categoryIdentifier = draft.categoryIdentifier
        content.userInfo = draft.userInfo
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
