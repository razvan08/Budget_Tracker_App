import BudgetCore
import Foundation
import SwiftData

/// Sursa de date pentru drill-down-ul cheltuielilor. Doar citire; nu schimbă schema (`SchemaV1` prin typealias-uri).
@MainActor
struct SpendingStore {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    /// Tranzacțiile confirmate cu data în [start, end). Suma e `amountBaseMinor` în moneda de bază.
    func records(in period: MonthPeriod) throws -> [SpendRecord] {
        let start = period.start
        let end = period.end
        let confirmed = TransactionStatus.confirmed.rawValue
        let descriptor = FetchDescriptor<BudgetTransaction>(
            predicate: #Predicate { $0.statusRaw == confirmed && $0.date >= start && $0.date < end },
            sortBy: [SortDescriptor(\.date)])
        return try context.fetch(descriptor).map { tx in
            SpendRecord(
                amount: Money(minorUnits: tx.amountBaseMinor, currency: BudgetStore.baseCurrency),
                date: tx.date,
                categoryID: tx.category?.id,
                merchantID: tx.merchant?.id,
                merchantName: tx.merchant?.canonicalName)
        }
    }

    /// Ierarhia de categorii (refolosește conversia din `CategoryStore`).
    func categoryNodes() throws -> [CategoryNode] {
        try CategoryStore(context: context).nodes()
    }
}
