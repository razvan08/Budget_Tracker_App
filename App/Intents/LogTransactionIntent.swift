import AppIntents
import BudgetCore
import Foundation
import SwiftData

/// Folosit de automatizarea Shortcuts „Transaction” (Apple Pay): variabilele `Amount`, `Merchant`, `Card`
/// se leagă de parametri (ghid: `docs/SHORTCUTS_SETUP.md`). Nu aruncă niciodată spre utilizator.
struct LogTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Înregistrează plată"
    static let description = IntentDescription("Adaugă o plată în Buget (ex. din automatizarea Apple Pay).")
    static let openAppWhenRun = false

    static var parameterSummary: some ParameterSummary {
        Summary("Plată de \(\.$amount) la \(\.$merchant)")
    }

    @Parameter(title: "Sumă")
    var amount: String

    @Parameter(title: "Comerciant")
    var merchant: String?

    @Parameter(title: "Card")
    var card: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = Self.run(amount: amount, merchant: merchant, card: card, now: Date())
        // TODO(M3-inbox): notificare locală cu acțiuni, WidgetCenter.reloadAllTimelines() și verificare de buget.
        return .result(dialog: IntentDialog(stringLiteral: text))
    }

    /// Orice eroare (store, salvare) devine un mesaj prietenos.
    @MainActor
    static func run(amount: String, merchant: String?, card: String?, now: Date) -> String {
        do {
            let container = try SharedModelContainer.container()
            let logger = TransactionLogger(context: ModelContext(container))
            return message(for: try logger.log(amountText: amount, merchantText: merchant, card: card, now: now))
        } catch {
            return String(localized: "Nu am putut salva plata. Deschide aplicația.")
        }
    }

    /// Mesajul afișat utilizatorului, ex. „45,99 lei · Lidl → Supermarket”.
    static func message(for result: TransactionLogResult) -> String {
        switch result {
        case .duplicate:
            return String(localized: "Plată deja înregistrată")
        case .logged(_, let amount, let merchantName, let categoryName, let status):
            let amountText = amount.map { MoneyFormatter.format($0) } ?? String(localized: "sumă necunoscută")
            var summary = amountText
            if let merchantName { summary += " · " + merchantName }
            if status == .pending {
                return String(localized: "De verificat: \(summary)")
            }
            if let categoryName { summary += " → " + categoryName }
            return summary
        }
    }
}
