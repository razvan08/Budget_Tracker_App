import BudgetCore
import Foundation
import SwiftData

enum CategoryBudgetStoreError: Error, Equatable {
    /// Limita trebuie să fie strict pozitivă.
    case invalidLimit
    /// Până la suportul multi-monedă bugetele sunt doar în moneda de bază.
    case unsupportedCurrency
    /// Categoria nu există (sau a fost ștearsă).
    case categoryNotFound
    /// `monthKey` gol.
    case invalidMonth
}

/// Persistența bugetelor pe categorii. Nu schimbă schema; folosește `Budget` (typealias) cu `scope == .category`.
/// `month == nil` = buget recurent; `month == "yyyy-MM"` = override pentru acea lună.
@MainActor
struct CategoryBudgetStore {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Citire

    /// Doar bugetele de categorie care au categoria existentă.
    func candidates() throws -> [CategoryBudgetCandidate] {
        var result: [CategoryBudgetCandidate] = []
        for budget in try categoryBudgets() {
            guard let categoryID = budget.category?.id else { continue }
            let currency = Currency(rawValue: budget.currency)
            let limit = Money(minorUnits: budget.limitMinor, currency: currency)
            result.append(CategoryBudgetCandidate(
                id: budget.id, categoryID: categoryID, month: budget.month, limit: limit,
                alertThresholds: budget.alertThresholds))
        }
        return result
    }

    func statuses(today: Date, calendar: Calendar) throws -> [CategoryBudgetStatus] {
        let spending = SpendingStore(context: context)
        let period = MonthPeriod(containing: today, calendar: calendar)
        let fixedMerchants = try BudgetStore.recurringMerchantIDs(in: context)
        var records = try spending.records(in: period)
        for index in records.indices {
            records[index].isRecurring = records[index].merchantID.map { fixedMerchants.contains($0) } ?? false
        }
        let nodes = try spending.categoryNodes()
        let all = try candidates()
        return CategoryBudgets.statuses(
            all, records: records, categories: nodes, today: today, calendar: calendar,
            currency: BudgetStore.baseCurrency)
    }

    // MARK: - Scriere

    func setRecurring(_ limit: Money, categoryID: UUID) throws {
        try upsert(limit, categoryID: categoryID, month: nil)
    }

    func setMonth(_ limit: Money, categoryID: UUID, monthKey: String) throws {
        guard !monthKey.isEmpty else { throw CategoryBudgetStoreError.invalidMonth }
        try upsert(limit, categoryID: categoryID, month: monthKey)
    }

    func remove(categoryID: UUID, monthKey: String?) throws {
        do {
            for budget in try categoryBudgets() where budget.category?.id == categoryID && budget.month == monthKey {
                context.delete(budget)
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    // MARK: - Intern

    private func categoryBudgets() throws -> [BudgetLimit] {
        let scope = BudgetScope.category.rawValue
        let descriptor = FetchDescriptor<BudgetLimit>(predicate: #Predicate { $0.scopeRaw == scope })
        // Ordine deterministă (după id), ca în BudgetStore.
        return try context.fetch(descriptor).sorted { $0.id.uuidString < $1.id.uuidString }
    }

    private func findCategory(_ id: UUID) throws -> BudgetCategory? {
        let descriptor = FetchDescriptor<BudgetCategory>(predicate: #Predicate { $0.id == id })
        return try context.fetch(descriptor).first
    }

    private func upsert(_ limit: Money, categoryID: UUID, month: String?) throws {
        guard limit.minorUnits > 0 else { throw CategoryBudgetStoreError.invalidLimit }
        guard limit.currency == BudgetStore.baseCurrency else { throw CategoryBudgetStoreError.unsupportedCurrency }
        do {
            guard let category = try findCategory(categoryID) else { throw CategoryBudgetStoreError.categoryNotFound }
            let existing = try categoryBudgets().first { $0.category?.id == categoryID && $0.month == month }
            if let existing {
                existing.limitMinor = limit.minorUnits
                existing.currency = limit.currency.rawValue
            } else {
                let budget = BudgetLimit(
                    month: month, scope: .category, limitMinor: limit.minorUnits, currency: limit.currency.rawValue)
                context.insert(budget)
                budget.category = category
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
