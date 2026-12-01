import AppIntents
import BudgetCore
import Foundation
import SwiftData
import WidgetKit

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
        let text = await Self.run(amount: amount, merchant: merchant, card: card, now: Date())
        return .result(dialog: IntentDialog(stringLiteral: text))
    }

    /// Orice eroare (store, salvare) devine un mesaj prietenos.
    @MainActor
    static func run(amount: String, merchant: String?, card: String?, now: Date) async -> String {
        do {
            let container = try SharedModelContainer.container()
            let context = ModelContext(container)
            let logger = TransactionLogger(context: context)
            let result = try logger.log(amountText: amount, merchantText: merchant, card: card, now: now)
            // Plata reconciliază o tranzacție `recurring`: notificarea abonamentului nu mai e relevantă.
            if case .logged(let id, _, _, _, _) = result {
                await RecurringReminderScheduler.removeDelivered(occId: id)
            }
            if let draft = TransactionNotificationContent.make(for: result) {
                await TransactionNotifier.post(draft)  // best-effort, nu aruncă
            }
            // Imediat, fără debounce: procesul intent-ului poate fi suspendat (ADR-0003).
            WidgetSnapshotService.shared.refreshNow(context: context)
            if case .logged(_, _, _, _, let status) = result, status == .confirmed {
                await BudgetAlertService.evaluate(container: container, now: now)  // best-effort, nu aruncă
            }
            // Abonamente (ADR-0005): materializare + resync, best-effort (nu aruncă).
            await RecurringAutoLogRunner.run(context: context, now: now)
            return message(for: result)
        } catch {
            return String(localized: "Nu am putut salva plata. Deschide aplicația.")
        }
    }

    /// Mesajul afișat utilizatorului, ex. „45,99 lei · Magazin Test → Supermarket”.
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
