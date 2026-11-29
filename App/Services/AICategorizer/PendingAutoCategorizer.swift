import BudgetCore
import Foundation
import SwiftData

/// Propune categorii pentru tranzacțiile `pending` fără categorie. Sugestiile rămân `pending`
/// (utilizatorul confirmă în inbox) și NU creează reguli învățate.
@MainActor
enum PendingAutoCategorizer {
    /// Maxim de tranzacții procesate la o rulare.
    static let maxPerRun = 20
    private static var isRunning = false

    /// Întoarce câte tranzacții au primit o sugestie. Nu aruncă; rulările concurente se ignoră.
    @discardableResult
    static func run(
        container: ModelContainer,
        categorizer: any CategorySuggesting = AICategorizer.makeDefault()
    ) async -> Int {
        guard !isRunning else { return 0 }
        isRunning = true
        defer { isRunning = false }

        let context = container.mainContext
        guard let pending = try? context.fetch(PendingInboxStore.pendingDescriptor) else { return 0 }

        // Comerciant normalizat → (nume afișat, tranzacții).
        var order: [String] = []
        var groups: [String: (name: String, txs: [BudgetTransaction])] = [:]
        var taken = 0
        for tx in pending where tx.category == nil {
            guard taken < maxPerRun else { break }
            let name = [tx.merchant?.canonicalName, tx.rawMerchant]
                .compactMap { $0 }.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            guard let name else { continue }
            let key = MerchantNormalizer.normalize(name)
            guard !key.isEmpty else { continue }
            if groups[key] == nil { order.append(key); groups[key] = (name, []) }
            groups[key]?.txs.append(tx)
            taken += 1
        }
        guard !order.isEmpty else { return 0 }

        guard let categories = try? context.fetch(FetchDescriptor<BudgetCategory>()) else { return 0 }
        let catalog = categories.map {
            CategoryCatalog.Entry(id: $0.id, name: $0.name, parentName: $0.parent?.name)
        }
        guard !catalog.isEmpty else { return 0 }

        let store = PendingInboxStore(context: context)
        var assigned = 0
        for key in order {
            guard !Task.isCancelled, let group = groups[key] else { break }
            guard let suggestion = await categorizer.suggest(merchant: group.name, catalog: catalog) else { continue }
            for tx in group.txs where tx.category == nil && tx.status == .pending {
                // `assignCategory` re-verifică în store că `categoryID` există încă.
                if (try? store.assignCategory(tx, categoryID: suggestion.categoryID, learn: false, confirm: false)) != nil {
                    assigned += 1
                }
            }
        }
        return assigned
    }
}
