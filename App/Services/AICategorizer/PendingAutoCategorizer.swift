import BudgetCore
import Foundation
import SwiftData

/// Propune categorii pentru tranzacțiile `pending` fără categorie. Sugestiile rămân `pending`
/// (utilizatorul confirmă în inbox) și NU creează reguli învățate.
@MainActor
enum PendingAutoCategorizer {
    /// Maxim de comercianți încercați la o rulare.
    static let maxPerRun = 20
    private static var isRunning = false
    /// Comercianți (normalizați) încercați fără rezultat în această sesiune; nu se mai reîncearcă.
    private static var attemptedMerchantKeys: Set<String> = []

    static func resetCacheForTesting() {
        attemptedMerchantKeys = []
        isRunning = false
    }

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
        for tx in pending where tx.category == nil {
            let name = [tx.merchant?.canonicalName, tx.rawMerchant]
                .compactMap { $0 }.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            guard let name else { continue }
            let key = MerchantNormalizer.normalize(name)
            guard !key.isEmpty, !attemptedMerchantKeys.contains(key) else { continue }
            if groups[key] == nil { order.append(key); groups[key] = (name, []) }
            groups[key]?.txs.append(tx)
        }
        guard !order.isEmpty else { return 0 }

        guard let categories = try? context.fetch(FetchDescriptor<BudgetCategory>()) else { return 0 }
        let catalog = categories.map {
            CategoryCatalog.Entry(id: $0.id, name: $0.name, parentName: $0.parent?.name)
        }
        guard !catalog.isEmpty else { return 0 }

        let store = PendingInboxStore(context: context)
        var assigned = 0
        var attempts = 0
        for key in order {
            guard attempts < maxPerRun, !Task.isCancelled, let group = groups[key] else { break }
            attempts += 1
            let suggestion = await categorizer.suggest(merchant: group.name, catalog: catalog)
            if Task.isCancelled { break }
            var ok = 0
            if let suggestion {
                for tx in group.txs where tx.category == nil && tx.status == .pending {
                    // `assignCategory` re-verifică în store că `categoryID` există încă.
                    if (try? store.assignCategory(tx, categoryID: suggestion.categoryID, learn: false, confirm: false)) != nil {
                        ok += 1
                    }
                }
            }
            if ok == 0 { attemptedMerchantKeys.insert(key) } else { assigned += ok }
        }
        return assigned
    }
}
