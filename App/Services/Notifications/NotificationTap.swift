import Foundation

/// Ce trebuie făcut după un tap/acțiune pe o notificare. Logică pură (fără UIKit/SwiftData),
/// construită din string-uri `Sendable` extrase în callback-ul delegate-ului.
enum NotificationTap: Equatable, Sendable {
    /// Alertă de buget → tab-ul Dashboard.
    case budgetAlert
    /// Confirmă tranzacția (acțiunea `CONFIRM`).
    case confirm(txID: UUID?, identifier: String, occurrence: RecurringOccurrence? = nil)
    /// Deschide inbox-ul / editorul (tap implicit sau `CHANGE_CATEGORY`).
    case open(txID: UUID?, occurrence: RecurringOccurrence? = nil)
    /// Acțiune necunoscută / dismiss: nimic de făcut.
    case ignore

    /// Ocurența unui abonament (din `userInfo`): permite materializarea tranzacției dacă încă nu există.
    struct RecurringOccurrence: Equatable, Sendable {
        let ruleID: UUID
        let due: Date
    }

    static func parse(
        actionIdentifier: String, categoryIdentifier: String, requestIdentifier: String, txIDString: String?,
        ruleIDString: String? = nil, dueString: String? = nil
    ) -> NotificationTap {
        if categoryIdentifier == BudgetAlertContent.category { return .budgetAlert }
        let txID = txIDString.flatMap { UUID(uuidString: $0) }
        var occurrence: RecurringOccurrence?
        if let ruleID = ruleIDString.flatMap({ UUID(uuidString: $0) }),
           let due = dueString.flatMap({ try? Date($0, strategy: .iso8601) }) {
            occurrence = RecurringOccurrence(ruleID: ruleID, due: due)
        }
        switch actionIdentifier {
        case TransactionNotifier.confirmAction:
            return .confirm(txID: txID, identifier: requestIdentifier, occurrence: occurrence)
        case TransactionNotifier.changeCategoryAction, "com.apple.UNNotificationDefaultActionIdentifier":
            return .open(txID: txID, occurrence: occurrence)
        default:
            return .ignore
        }
    }
}
