import BudgetCore
import Foundation
import SwiftData

/// Sursa de date pentru drill-down-ul cheltuielilor. Doar citire; nu schimbă schema (schema curentă prin typealias-uri).
@MainActor
struct SpendingStore {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    /// Tranzacțiile confirmate cu data în [start, end). Suma e `amountBaseMinor` în moneda de bază.
    /// Limitare: `splits` sunt ignorate (toată suma merge pe `tx.category`); nu există încă cod care creează split-uri.
    func records(in period: MonthPeriod) throws -> [SpendRecord] {
        try records(from: period.start, to: period.end)
    }

    /// Ultimele `count` luni calendaristice, incluzând luna lui `asOf`: [începutul lunii (count-1) înainte, sfârșitul lunii lui `asOf`).
    func records(lastMonths count: Int, asOf: Date, calendar: Calendar) throws -> [SpendRecord] {
        guard count >= 1 else { return [] }
        let current = MonthPeriod(containing: asOf, calendar: calendar)
        let shifted: Date? = calendar.date(byAdding: .month, value: -(count - 1), to: current.start)
        let rangeStart: Date = shifted ?? current.start
        return try records(from: rangeStart, to: current.end)
    }

    /// Tranzacțiile confirmate cu data în [start, end), sortate după dată.
    func records(from start: Date, to end: Date) throws -> [SpendRecord] {
        let confirmed = TransactionStatus.confirmed.rawValue
        var descriptor = FetchDescriptor<BudgetTransaction>(
            predicate: #Predicate { $0.statusRaw == confirmed && $0.date >= start && $0.date < end },
            sortBy: [SortDescriptor(\.date)])
        descriptor.relationshipKeyPathsForPrefetching = [\.category, \.merchant]
        let fixedMerchants = try BudgetStore.recurringMerchantIDs(in: context)
        return try context.fetch(descriptor).map { tx in
            SpendRecord(
                amount: Money(minorUnits: tx.amountBaseMinor, currency: BudgetStore.baseCurrency),
                date: tx.date,
                categoryID: tx.category?.id,
                merchantID: tx.merchant?.id,
                merchantName: tx.merchant?.canonicalName,
                isRecurring: tx.merchant.map { fixedMerchants.contains($0.id) } ?? false)
        }
    }

    /// Ierarhia de categorii (refolosește conversia din `CategoryStore`).
    func categoryNodes() throws -> [CategoryNode] {
        try CategoryStore(context: context).nodes()
    }
}
