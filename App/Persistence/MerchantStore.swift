import BudgetCore
import Foundation
import SwiftData

enum MerchantStoreError: Error, Equatable, Sendable {
    case invalidName
    case duplicateName
    case categoryNotFound
    case cannotMergeIntoSelf
}

/// Ce se întâmplă la ștergerea unui comerciant; UI-ul îl arată înainte de confirmare.
struct MerchantDeletionImpact: Sendable, Equatable {
    /// Tranzacții care rămân, cu `merchant == nil` (`rawMerchant` neatins).
    var transactions: Int
    /// Bugete pe comerciant: se șterg (cascade).
    var budgets: Int
    /// Reguli recurente: rămân fără comerciant (nullify).
    var recurringRules: Int
    /// Puncte de preț: rămân fără comerciant (nullify).
    var pricePoints: Int
}

/// Rezultatul unei îmbinări de comercianți.
struct MerchantMergeResult: Sendable, Equatable {
    var movedTransactions: Int
    /// Bugete ale sursei eliminate pentru că ținta are deja unul cu același scope și lună.
    var droppedDuplicateBudgets: Int
}

/// CRUD pentru comercianți. Nu schimbă schema; folosește doar modelele din schema curentă (prin typealias-uri).
@MainActor
struct MerchantStore {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func all() throws -> [BudgetMerchant] {
        try context.fetch(FetchDescriptor<BudgetMerchant>())
            .sorted { $0.canonicalName.localizedStandardCompare($1.canonicalName) == .orderedAscending }
    }

    func transactionCount(of m: BudgetMerchant) -> Int {
        m.transactions.count
    }

    func update(_ m: BudgetMerchant, name: String, aliases: [String], defaultCategoryID: UUID?) throws {
        do {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = MerchantNormalizer.normalize(trimmed)
            guard MerchantAliases.validateName(trimmed), !key.isEmpty else { throw MerchantStoreError.invalidName }
            let others = try context.fetch(FetchDescriptor<BudgetMerchant>()).filter { $0.id != m.id }
            if others.contains(where: { MerchantNormalizer.normalize($0.canonicalName) == key }) {
                throw MerchantStoreError.duplicateName
            }
            var category: BudgetCategory?
            if let defaultCategoryID {
                var descriptor = FetchDescriptor<BudgetCategory>(predicate: #Predicate { $0.id == defaultCategoryID })
                descriptor.fetchLimit = 1
                guard let found = try context.fetch(descriptor).first else { throw MerchantStoreError.categoryNotFound }
                category = found
            }
            // Numele vechi devine alias când numele canonic se schimbă (dedup în `merged`).
            let previousName = m.canonicalName
            let renamed = previousName != trimmed
            m.canonicalName = trimmed
            m.aliases = MerchantAliases.merged(
                canonical: trimmed, existing: [], adding: aliases + (renamed ? [previousName] : []))
            m.defaultCategory = category
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    @discardableResult
    func merge(_ source: BudgetMerchant, into target: BudgetMerchant) throws -> MerchantMergeResult {
        do {
            guard source !== target else { throw MerchantStoreError.cannotMergeIntoSelf }
            // Liste copiate înainte de mutare: relațiile inverse se modifică pe parcurs.
            let transactions = source.transactions
            let rules = source.recurringRules
            let prices = source.pricePoints
            let budgets = source.budgets
            let targetKeys = Set(target.budgets.map { BudgetKey(scopeRaw: $0.scopeRaw, month: $0.month) })
            var dropped = 0
            for tx in transactions { tx.merchant = target }
            for rule in rules { rule.merchant = target }
            for price in prices { price.merchant = target }
            for budget in budgets {
                if targetKeys.contains(BudgetKey(scopeRaw: budget.scopeRaw, month: budget.month)) {
                    // Ținta are deja un buget pentru aceeași lună/scope: îl păstrăm pe al ei.
                    context.delete(budget)
                    dropped += 1
                } else {
                    budget.merchant = target
                }
            }
            target.aliases = MerchantAliases.merged(
                canonical: target.canonicalName,
                existing: target.aliases,
                adding: [source.canonicalName] + source.aliases)
            if target.defaultCategory == nil { target.defaultCategory = source.defaultCategory }
            context.delete(source)
            try context.save()
            return MerchantMergeResult(movedTransactions: transactions.count, droppedDuplicateBudgets: dropped)
        } catch {
            context.rollback()
            throw error
        }
    }

    func deletionImpact(of m: BudgetMerchant) -> MerchantDeletionImpact {
        MerchantDeletionImpact(
            transactions: m.transactions.count,
            budgets: m.budgets.count,
            recurringRules: m.recurringRules.count,
            pricePoints: m.pricePoints.count)
    }

    /// Tranzacțiile rămân (merchant = nil, `rawMerchant` neatins); bugetele pe comerciant pleacă prin cascade.
    func delete(_ m: BudgetMerchant) throws {
        do {
            context.delete(m)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private struct BudgetKey: Hashable {
        let scopeRaw: String
        let month: String?
    }
}
