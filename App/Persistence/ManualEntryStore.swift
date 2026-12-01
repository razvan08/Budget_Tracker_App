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

/// Persistența introducerii manuale. Nu schimbă schema; folosește doar modelele din schema curentă (prin typealias-uri).
@MainActor
struct ManualEntryStore {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - CRUD

    /// La orice eroare contextul e adus la starea de pe disc (`rollback`), ca un retry să nu dubleze
    /// tranzacția sau comerciantul, iar o editare eșuată să nu lase câmpuri modificate în memorie.
    @discardableResult
    func createExpense(_ draft: ManualExpenseDraft) throws -> BudgetTransaction {
        do {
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
        } catch {
            context.rollback()
            throw error
        }
    }

    func updateExpense(_ tx: BudgetTransaction, with draft: ManualExpenseDraft) throws {
        do {
            // Baza se recalculează doar dacă s-a schimbat suma sau moneda; altfel se păstrează
            // valoarea existentă (ex. tranzacții importate în EUR/USD cu baza RON corectă).
            let amountChanged = tx.amountMinor != draft.amount.minorUnits
                || tx.currency != draft.amount.currency.rawValue
            if amountChanged {
                tx.amountMinor = draft.amount.minorUnits
                tx.currency = draft.amount.currency.rawValue
                tx.amountBaseMinor = baseMinor(for: draft.amount)
            }
            tx.date = draft.date
            try apply(draft, to: tx)
            // Corecția sumei unui abonament auto-înregistrat: următoarele scadențe folosesc noua sumă (ADR-0005).
            if amountChanged, tx.source == .recurring {
                RecurringAutoLogger.updateExpectedAmount(merchant: tx.merchant, to: draft.amount)
            }
            // Editarea manuală a unei tranzacții „De verificat” = verificare. `note` (inclusiv textul
            // brut al sumei necitibile) rămâne așa cum l-a lăsat draftul; nu se șterge automat.
            if tx.status == .pending, tx.amountMinor > 0, tx.category != nil {
                tx.status = .confirmed
            }
            tx.updatedAt = Date()
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    func delete(_ tx: BudgetTransaction) throws {
        do {
            context.delete(tx)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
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

    // MARK: - Intern (refolosite și de `TransactionLogger`)

    func baseMinor(for amount: Money) -> Int64 {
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

        // Nume gol sau doar punctuație (normalizat gol) = fără comerciant.
        let key = MerchantNormalizer.normalize(trimmedName)
        guard !key.isEmpty else {
            tx.merchant = nil
            tx.rawMerchant = nil
            return
        }
        // Păstrează `rawMerchant` original (import/Apple Pay) dacă numele introdus e doar o
        // reformulare a comerciantului curent sau a sursei existente.
        var currentKeys: [String] = []
        if let current = tx.merchant {
            currentKeys += ([current.canonicalName] + current.aliases).map { MerchantNormalizer.normalize($0) }
        }
        if let raw = tx.rawMerchant { currentKeys.append(MerchantNormalizer.normalize(raw)) }
        if tx.rawMerchant == nil || !currentKeys.contains(key) {
            tx.rawMerchant = trimmedName
        }
        let merchant = try findOrCreateMerchant(named: trimmedName, key: key)
        tx.merchant = merchant
        if merchant.defaultCategory == nil, let category {
            merchant.defaultCategory = category
        }
    }

    func fetchCategory(id: UUID?) throws -> BudgetCategory? {
        guard let id else { return nil }
        var descriptor = FetchDescriptor<BudgetCategory>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    func findOrCreateMerchant(named name: String, key: String) throws -> BudgetMerchant {
        let existing = try context.fetch(FetchDescriptor<BudgetMerchant>())
        if let found = existing.first(where: { merchant in
            ([merchant.canonicalName] + merchant.aliases).contains { MerchantNormalizer.normalize($0) == key }
        }) {
            return found
        }
        let display = MerchantNormalizer.displayName(name)
        let merchant = BudgetMerchant(canonicalName: display.isEmpty ? name : display)
        context.insert(merchant)
        return merchant
    }
}
