import Foundation
@preconcurrency import UserNotifications

/// Notificări locale (fără push). Best-effort: erorile se înghit, salvarea plății nu depinde de ele.
enum TransactionNotifier {
    static let confirmAction = "CONFIRM"
    static let changeCategoryAction = "CHANGE_CATEGORY"

    /// Cu „Afișează previzualizări: Când e deblocat”, iOS arată doar placeholder-ul generic pe ecranul
    /// blocat (suma și comerciantul apar după deblocare). „Confirmă” cere deblocarea telefonului.
    static func registerCategories() {
        let confirm = UNNotificationAction(
            identifier: confirmAction, title: String(localized: "Confirmă"), options: [.authenticationRequired])
        let change = UNNotificationAction(
            identifier: changeCategoryAction, title: String(localized: "Schimbă categoria"), options: [.foreground])
        let logged = UNNotificationCategory(
            identifier: TransactionNotificationContent.loggedCategory,
            actions: [change], intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: String(localized: "Plată nouă"), options: [])
        let pending = UNNotificationCategory(
            identifier: TransactionNotificationContent.pendingCategory,
            actions: [confirm, change], intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: String(localized: "Plată de verificat"), options: [])
        let budget = UNNotificationCategory(
            identifier: BudgetAlertContent.category,
            actions: [], intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: String(localized: "Alertă de buget"), options: [])
        UNUserNotificationCenter.current().setNotificationCategories([logged, pending, budget])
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
        if let thread = draft.threadIdentifier { content.threadIdentifier = thread }
        let request = UNNotificationRequest(
            identifier: draft.identifier ?? UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
