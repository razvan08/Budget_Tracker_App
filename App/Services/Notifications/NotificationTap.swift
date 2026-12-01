import Foundation

/// Ce trebuie făcut după un tap/acțiune pe o notificare. Logică pură (fără UIKit/SwiftData),
/// construită din string-uri `Sendable` extrase în callback-ul delegate-ului.
enum NotificationTap: Equatable, Sendable {
    /// Alertă de buget → tab-ul Dashboard.
    case budgetAlert
    /// Confirmă tranzacția (acțiunea `CONFIRM`).
    case confirm(txID: UUID?, identifier: String)
    /// Deschide inbox-ul / editorul (tap implicit sau `CHANGE_CATEGORY`).
    case open(txID: UUID?)
    /// Acțiune necunoscută / dismiss: nimic de făcut.
    case ignore

    static func parse(
        actionIdentifier: String, categoryIdentifier: String, requestIdentifier: String, txIDString: String?
    ) -> NotificationTap {
        if categoryIdentifier == BudgetAlertContent.category { return .budgetAlert }
        let txID = txIDString.flatMap { UUID(uuidString: $0) }
        switch actionIdentifier {
        case TransactionNotifier.confirmAction:
            return .confirm(txID: txID, identifier: requestIdentifier)
        case TransactionNotifier.changeCategoryAction, "com.apple.UNNotificationDefaultActionIdentifier":
            return .open(txID: txID)
        default:
            return .ignore
        }
    }
}
