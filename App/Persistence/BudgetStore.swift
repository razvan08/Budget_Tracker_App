import BudgetCore
import Foundation
import SwiftData

enum BudgetStoreError: Error, Equatable {
    /// Limita unui buget trebuie să fie strict pozitivă.
    case invalidLimit
    /// Până la suportul multi-monedă (M6) bugetele sunt doar în moneda de bază.
    case unsupportedCurrency
}

/// Persistența bugetului total lunar. Nu schimbă schema; folosește doar `Budget` (typealias) (prin typealias).
/// `month == nil` = buget recurent (în fiecare lună); `month == "yyyy-MM"` = override pentru acea lună.
@MainActor
struct BudgetStore {
    /// Moneda de bază: `amountBaseMinor` e mereu în ea (TODO(M6): configurabilă).
    nonisolated static let baseCurrency: Currency = .ron

    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Citire

    func totalBudgetCandidates() throws -> [BudgetLimitCandidate] {
        try totalBudgets().map { budget in
            BudgetLimitCandidate(
                id: budget.id,
                month: budget.month,
                limit: Money(minorUnits: budget.limitMinor, currency: Currency(rawValue: budget.currency)),
                alertThresholds: budget.alertThresholds)
        }
    }

    /// Doar tranzacțiile confirmate (cele „în așteptare” nu intră în cheltuit) cu data în [start, end).
    func spendEntries(in period: MonthPeriod) throws -> [SpendEntry] {
        let start = period.start
        let end = period.end
        let confirmed = TransactionStatus.confirmed.rawValue
        var descriptor = FetchDescriptor<BudgetTransaction>(
            predicate: #Predicate { $0.statusRaw == confirmed && $0.date >= start && $0.date < end },
            sortBy: [SortDescriptor(\.date)])
        descriptor.relationshipKeyPathsForPrefetching = [\.merchant]
        let fixedMerchants = try Self.recurringMerchantIDs(in: context)
        return try context.fetch(descriptor).map {
            SpendEntry(
                amount: Money(minorUnits: $0.amountBaseMinor, currency: Self.baseCurrency), date: $0.date,
                isRecurring: $0.merchant.map { fixedMerchants.contains($0.id) } ?? false)
        }
    }

    /// Comercianții cu cel puțin o regulă recurentă confirmată (cheltuieli fixe: nu se extrapolează în proiecție).
    static func recurringMerchantIDs(in context: ModelContext) throws -> Set<UUID> {
        let descriptor = FetchDescriptor<BudgetRecurringRule>(predicate: #Predicate { $0.isConfirmed })
        return Set(try context.fetch(descriptor).compactMap { $0.merchant?.id })
    }

    func monthlySummary(today: Date = .now, calendar: Calendar = .current) throws -> MonthlyBudgetSummary {
        let period = MonthPeriod(containing: today, calendar: calendar)
        let budget = BudgetResolver.effective(try totalBudgetCandidates(), monthKey: period.key)
        return MonthlyBudgetCalculator.summarize(
            entries: try spendEntries(in: period), budget: budget, today: today, calendar: calendar,
            currency: Self.baseCurrency)
    }

    // MARK: - Scriere

    func setRecurringTotal(_ limit: Money) throws {
        try upsertTotal(limit, month: nil)
    }

    func setMonthTotal(_ limit: Money, monthKey: String) throws {
        try upsertTotal(limit, month: monthKey)
    }

    func removeMonthTotal(monthKey: String) throws {
        try removeTotals(month: monthKey)
    }

    func removeRecurringTotal() throws {
        try removeTotals(month: nil)
    }

    // MARK: - Intern

    private func totalBudgets() throws -> [BudgetLimit] {
        let total = BudgetScope.total.rawValue
        let descriptor = FetchDescriptor<BudgetLimit>(predicate: #Predicate { $0.scopeRaw == total })
        // Ordine deterministă (după id) — alegerea „unuia” dintre duplicate nu depinde de ordinea din store.
        return try context.fetch(descriptor).sorted { $0.id.uuidString < $1.id.uuidString }
    }

    private func upsertTotal(_ limit: Money, month: String?) throws {
        guard limit.minorUnits > 0 else { throw BudgetStoreError.invalidLimit }
        guard limit.currency == Self.baseCurrency else { throw BudgetStoreError.unsupportedCurrency }
        do {
            if let existing = try totalBudgets().first(where: { $0.month == month }) {
                existing.limitMinor = limit.minorUnits
                existing.currency = limit.currency.rawValue
            } else {
                context.insert(BudgetLimit(month: month, scope: .total, limitMinor: limit.minorUnits,
                                           currency: limit.currency.rawValue))
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private func removeTotals(month: String?) throws {
        do {
            for budget in try totalBudgets() where budget.month == month {
                context.delete(budget)
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
