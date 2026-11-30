import BudgetCore
import Foundation

/// Conținutul notificărilor de alertă de buget (logică pură). Fără sume în text.
enum BudgetAlertContent {
    static let category = "BUDGET_ALERT"
    static let threadID = "budget-alerts"

    /// `categoryName == nil` pentru bugetul total (sau categorie necunoscută).
    static func make(for alert: BudgetAlert, categoryName: String?) -> NotificationDraft {
        let exceeded = alert.threshold >= 100
        let title = exceeded
            ? String(localized: "Buget depășit")
            : String(localized: "Buget aproape atins")
        return NotificationDraft(
            title: title,
            body: body(threshold: alert.threshold, isTotal: alert.categoryID == nil, categoryName: categoryName),
            categoryIdentifier: category,
            userInfo: [:],
            identifier: alert.key,
            threadIdentifier: threadID)
    }

    private static func body(threshold: Int, isTotal: Bool, categoryName: String?) -> String {
        let exceeded = threshold >= 100
        if isTotal {
            return exceeded
                ? String(localized: "Ai depășit bugetul lunar.")
                : String(localized: "Ai folosit \(threshold)% din bugetul lunar.")
        }
        let name = categoryName ?? String(localized: "o categorie")
        return exceeded
            ? String(localized: "Ai depășit bugetul pentru \(name).")
            : String(localized: "Ai folosit \(threshold)% din bugetul pentru \(name).")
    }
}
