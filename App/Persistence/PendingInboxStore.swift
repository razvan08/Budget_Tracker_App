import BudgetCore
import Foundation
import SwiftData

/// Motivele pentru care o tranzacție „De verificat” nu poate fi confirmată.
enum PendingInboxError: Error, Sendable, Equatable {
    case missingAmount
    case missingCategory
    case categoryNotFound
}

/// Persistența inbox-ului „De verificat” (tranzacții `pending` create de `LogTransactionIntent`).
/// Nu schimbă schema; folosește doar modelele din schema curentă (prin typealias-uri).
@MainActor
struct PendingInboxStore {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    /// Tranzacțiile `pending`, cele mai recente primele. Refolosibil în `@Query(PendingInboxStore.pendingDescriptor)`.
    static var pendingDescriptor: FetchDescriptor<BudgetTransaction> {
        // Literal în predicat (macro-ul nu poate traduce `TransactionStatus.pending.rawValue`);
        // valoarea e contract cu `TransactionStatus.pending`, verificat în teste.
        FetchDescriptor<BudgetTransaction>(
            predicate: #Predicate { $0.statusRaw == "pending" },
            sortBy: [SortDescriptor(\.date, order: .reverse)])
    }

    func pendingCount() throws -> Int {
        try context.fetchCount(Self.pendingDescriptor)
    }

    /// Confirmabilă = sumă citită (> 0) și categorie setată.
    func canConfirm(_ tx: BudgetTransaction) -> Bool {
        tx.amountMinor > 0 && tx.category != nil
    }

    func confirm(_ tx: BudgetTransaction) throws {
        if tx.amountMinor <= 0 { throw PendingInboxError.missingAmount }
        if tx.category == nil { throw PendingInboxError.missingCategory }
        do {
            markConfirmed(tx)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Setează categoria. Cu `learn` și comerciant: completează `defaultCategory` (doar dacă lipsește)
    /// și creează o regulă învățată `.exact` (nu dublează o regulă existentă cu același pattern;
    /// o regulă învățată existentă primește noua categorie, una definită de utilizator rămâne neatinsă).
    /// Cu `confirm`, tranzacția devine `confirmed` dacă `canConfirm`.
    func assignCategory(_ tx: BudgetTransaction, categoryID: UUID, learn: Bool, confirm: Bool) throws {
        do {
            guard let category = try ManualEntryStore(context: context).fetchCategory(id: categoryID) else {
                throw PendingInboxError.categoryNotFound
            }
            tx.category = category
            tx.updatedAt = Date()
            if learn, let merchant = tx.merchant {
                if merchant.defaultCategory == nil { merchant.defaultCategory = category }
                try learnRule(merchant: merchant, category: category)
            }
            if confirm, canConfirm(tx) { markConfirmed(tx) }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Confirmă toate tranzacțiile `pending` care pot fi confirmate; întoarce câte au fost.
    @discardableResult
    func confirmAllReady() throws -> Int {
        do {
            let ready = try context.fetch(Self.pendingDescriptor).filter { canConfirm($0) }
            guard !ready.isEmpty else { return 0 }
            ready.forEach(markConfirmed)
            try context.save()
            return ready.count
        } catch {
            context.rollback()
            throw error
        }
    }

    func delete(_ tx: BudgetTransaction) throws {
        try ManualEntryStore(context: context).delete(tx)
    }

    // MARK: - Intern

    private func markConfirmed(_ tx: BudgetTransaction) {
        tx.status = .confirmed
        tx.updatedAt = Date()
    }

    private func learnRule(merchant: BudgetMerchant, category: BudgetCategory) throws {
        guard let core = RulesEngine.learnedRule(merchant: merchant.canonicalName, categoryID: category.id) else { return }
        let pattern = core.pattern
        let kindRaw = core.kind.rawValue
        let descriptor = FetchDescriptor<StoredCategorizationRule>(
            predicate: #Predicate { $0.pattern == pattern && $0.kindRaw == kindRaw })
        if let existing = try context.fetch(descriptor).first {
            if existing.isLearned { existing.category = category }
            return
        }
        let rule = StoredCategorizationRule(
            id: core.id, pattern: pattern, kindRaw: kindRaw, priority: core.priority, isLearned: true)
        context.insert(rule)
        rule.category = category
    }
}
