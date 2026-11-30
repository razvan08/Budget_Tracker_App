import BudgetCore
import Foundation
import SwiftData

/// Construiește `WidgetSnapshot` (ADR-0003) din store. Doar agregate: sumele vin din `BudgetStore`,
/// plus ultimele 3 cheltuieli confirmate. Nu scrie nimic în store.
@MainActor
enum WidgetSnapshotBuilder {
    static func make(context: ModelContext, now: Date, calendar: Calendar) throws -> WidgetSnapshot {
        let period = MonthPeriod(containing: now, calendar: calendar)
        let summary = try BudgetStore(context: context).monthlySummary(today: now, calendar: calendar)
        return WidgetSnapshot(
            generatedAt: now,
            monthKey: period.key,
            currency: BudgetStore.baseCurrency.rawValue,
            spentMinor: summary.spent.minorUnits,
            limitMinor: summary.limit?.minorUnits,
            recent: try recentExpenses(context: context))
    }

    /// Confirmate, sumă pozitivă, cele mai noi primele, max `WidgetSnapshot.maxRecent`.
    private static func recentExpenses(context: ModelContext) throws -> [WidgetSnapshot.RecentExpense] {
        let confirmed = TransactionStatus.confirmed.rawValue
        var descriptor = FetchDescriptor<BudgetTransaction>(
            predicate: #Predicate { $0.statusRaw == confirmed && $0.amountMinor > 0 },
            sortBy: [SortDescriptor(\.date, order: .reverse), SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = WidgetSnapshot.maxRecent
        descriptor.relationshipKeyPathsForPrefetching = [\.merchant, \.category]
        return try context.fetch(descriptor).map { tx in
            WidgetSnapshot.RecentExpense(
                title: title(for: tx),
                amountMinor: tx.amountMinor,
                currency: tx.currency,
                date: tx.date,
                categorySymbol: tx.category?.icon)
        }
    }

    /// Comerciant canonic, apoi categoria, apoi un text generic; șirurile goale se sar.
    /// `rawMerchant` nu se folosește: textul brut al băncii poate conține fragmente de card.
    private static func title(for tx: BudgetTransaction) -> String {
        let candidates = [tx.merchant?.canonicalName, tx.category?.name]
        for candidate in candidates {
            if let text = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                return String(text.prefix(WidgetSnapshot.maxTitleLength))
            }
        }
        return String(localized: "Cheltuială")
    }
}
