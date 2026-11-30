import BudgetCore
import Foundation

/// Conținutul unei notificări locale, fără tipuri `UN*` (logică pură, testabilă).
struct NotificationDraft: Sendable, Equatable {
    let title: String
    let body: String
    let categoryIdentifier: String
    let userInfo: [String: String]
    /// `nil` = identificator aleatoriu (comportamentul tranzacțiilor).
    var identifier: String? = nil
    var threadIdentifier: String? = nil
}

enum TransactionNotificationContent {
    static let loggedCategory = "TRANSACTION_LOGGED"
    static let pendingCategory = "TRANSACTION_PENDING"
    static let txIDKey = "txID"

    /// `nil` pentru duplicat (nicio notificare).
    static func make(for result: TransactionLogResult) -> NotificationDraft? {
        guard case .logged(let id, let amount, let merchantName, let categoryName, let status) = result else {
            return nil
        }
        let userInfo = [txIDKey: id.uuidString]
        var summary = amount.map { MoneyFormatter.format($0) }
        if let merchantName, !merchantName.isEmpty {
            summary = summary.map { $0 + " · " + merchantName }
        }

        guard status == .pending || amount == nil else {
            // Confirmată: „45,99 lei · Magazin Test” / „→ Supermarket”.
            return NotificationDraft(
                title: summary ?? "",
                body: categoryName.map { String(localized: "→ \($0)") } ?? "",
                categoryIdentifier: loggedCategory,
                userInfo: userInfo)
        }
        if let summary {
            // „Confirmă” doar dacă tranzacția e confirmabilă (sumă citită și categorie setată).
            return NotificationDraft(
                title: String(localized: "De verificat: \(summary)"),
                body: String(localized: "Atinge pentru a alege categoria"),
                categoryIdentifier: categoryName != nil ? pendingCategory : loggedCategory,
                userInfo: userInfo)
        }
        // Sumă necitită: nu se poate confirma, deci doar „Schimbă categoria”.
        return NotificationDraft(
            title: String(localized: "Plată de verificat"),
            body: String(localized: "Atinge pentru a alege categoria"),
            categoryIdentifier: loggedCategory,
            userInfo: userInfo)
    }
}
