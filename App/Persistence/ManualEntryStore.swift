import BudgetCore
import Foundation
import SwiftData

/// Datele introduse de utilizator în ecranul „Adaugă cheltuială”.
/// `amount` e pozitiv pentru o cheltuială (convenția din BudgetCore: `spent` pozitiv față de `limit`).
struct ManualExpenseDraft: Sendable, Equatable {
    var amount: Money
    var merchantName: String
    var categoryID: UUID?
    var date: Date
    var note: String?
}

/// Persistența introducerii manuale. Nu schimbă schema; folosește doar modelele `SchemaV1` (prin typealias-uri).
@MainActor
struct ManualEntryStore {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - CRUD

    @discardableResult
    func createExpense(_ draft: ManualExpenseDraft) throws -> BudgetTransaction {
        let tx = BudgetTransaction(
            amountMinor: draft.amount.minorUnits,
            currency: draft.amount.currency.rawValue,
            amountBaseMinor: baseMinor(for: draft.amount),
            date: draft.date,
            source: .manual,
            status: .confirmed)
        context.insert(tx)
        try apply(draft, to: tx)
        try context.save()
        return tx
    }

    func updateExpense(_ tx: BudgetTransaction, with draft: ManualExpenseDraft) throws {
        tx.amountMinor = draft.amount.minorUnits
        tx.currency = draft.amount.currency.rawValue
        tx.amountBaseMinor = baseMinor(for: draft.amount)
        tx.date = draft.date
        try apply(draft, to: tx)
        tx.updatedAt = Date()
        try context.save()
    }

    func delete(_ tx: BudgetTransaction) throws {
        context.delete(tx)
        try context.save()
    }

    // MARK: - Interogări pentru UI

    func merchantCandidates() throws -> [MerchantCandidate] {
        try context.fetch(FetchDescriptor<BudgetMerchant>()).map { merchant in
            MerchantCandidate(
                id: merchant.id,
                name: merchant.canonicalName,
                aliases: merchant.aliases,
                useCount: merchant.transactions.count,
                lastUsed: merchant.transactions.map(\.date).max(),
                defaultCategoryID: merchant.defaultCategory?.id)
        }
    }

    func rulesEngine() throws -> RulesEngine {
        let stored = try context.fetch(FetchDescriptor<StoredCategorizationRule>())
        return RulesEngine(rules: stored.compactMap { $0.toCore() })
    }

    /// Toate categoriile, ierarhic: părinte urmat de copiii lui (după `sortOrder`, apoi nume).
    func categoriesForPicker() throws -> [BudgetCategory] {
        let all = try context.fetch(FetchDescriptor<BudgetCategory>())
        func ordered(_ items: [BudgetCategory]) -> [BudgetCategory] {
            items.sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
        }
        var result: [BudgetCategory] = []
        for root in ordered(all.filter { $0.parent == nil }) {
            result.append(root)
            result.append(contentsOf: ordered(root.children))
        }
        return result
    }

    // MARK: - Intern

    private func baseMinor(for amount: Money) -> Int64 {
        // TODO(M6): conversie în moneda de bază la cursul zilei pentru monede != RON.
        // Până atunci amountBaseMinor = amountMinor, indiferent de monedă.
        amount.minorUnits
    }

    /// Setează comerciantul, categoria, nota și `rawMerchant`; aplică învățarea categoriei implicite.
    private func apply(_ draft: ManualExpenseDraft, to tx: BudgetTransaction) throws {
        let trimmedName = draft.merchantName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = draft.note?.trimmingCharacters(in: .whitespacesAndNewlines)
        tx.note = (trimmedNote?.isEmpty ?? true) ? nil : trimmedNote

        let category = try fetchCategory(id: draft.categoryID)
        tx.category = category

        guard !trimmedName.isEmpty else {
            tx.merchant = nil
            tx.rawMerchant = nil
            return
        }
        tx.rawMerchant = trimmedName
        let merchant = try findOrCreateMerchant(named: trimmedName)
        tx.merchant = merchant
        if merchant.defaultCategory == nil, let category {
            merchant.defaultCategory = category
        }
    }

    private func fetchCategory(id: UUID?) throws -> BudgetCategory? {
        guard let id else { return nil }
        var descriptor = FetchDescriptor<BudgetCategory>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func findOrCreateMerchant(named name: String) throws -> BudgetMerchant {
        let key = MerchantNormalizer.normalize(name)
        if !key.isEmpty {
            let existing = try context.fetch(FetchDescriptor<BudgetMerchant>())
            if let found = existing.first(where: { merchant in
                ([merchant.canonicalName] + merchant.aliases).contains { MerchantNormalizer.normalize($0) == key }
            }) {
                return found
            }
        }
        let display = MerchantNormalizer.displayName(name)
        let merchant = BudgetMerchant(canonicalName: display.isEmpty ? name : display)
        context.insert(merchant)
        return merchant
    }
}
