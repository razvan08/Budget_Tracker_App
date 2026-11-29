import BudgetCore
import Foundation
import SwiftData

enum MerchantStoreError: Error, Equatable, Sendable {
    case invalidName
    case duplicateName
    case categoryNotFound
    case cannotMergeIntoSelf
}

/// CRUD pentru comercianți. Nu schimbă schema; folosește doar modelele `SchemaV1` (prin typealias-uri).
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
            m.canonicalName = trimmed
            m.aliases = MerchantAliases.merged(canonical: trimmed, existing: [], adding: aliases)
            m.defaultCategory = category
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    func merge(_ source: BudgetMerchant, into target: BudgetMerchant) throws {
        do {
            guard source !== target else { throw MerchantStoreError.cannotMergeIntoSelf }
            // Liste copiate înainte de mutare: relațiile inverse se modifică pe parcurs.
            let transactions = source.transactions
            let rules = source.recurringRules
            let prices = source.pricePoints
            let budgets = source.budgets
            for tx in transactions { tx.merchant = target }
            for rule in rules { rule.merchant = target }
            for price in prices { price.merchant = target }
            for budget in budgets { budget.merchant = target }
            target.aliases = MerchantAliases.merged(
                canonical: target.canonicalName,
                existing: target.aliases,
                adding: [source.canonicalName] + source.aliases)
            if target.defaultCategory == nil { target.defaultCategory = source.defaultCategory }
            context.delete(source)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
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
}
