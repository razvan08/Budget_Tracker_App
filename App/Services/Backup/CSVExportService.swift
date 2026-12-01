import BudgetCore
import Foundation
import SwiftData

/// Export CSV al tranzacțiilor (format Excel românesc, vezi `BudgetCore.CSVExporter`).
enum CSVExportService {
    /// Rânduri sortate crescător după dată (apoi `createdAt`). `interval` (capete incluse) filtrează după `date`.
    /// Categorie: dacă are părinte ⇒ categorie = părinte, subcategorie = ea; altfel categorie = ea.
    /// Comerciant: numele canonic, altfel textul brut din notificare.
    static func rows(from context: ModelContext, interval: DateInterval? = nil) throws -> [CSVTransactionRow] {
        var descriptor = FetchDescriptor<BudgetTransaction>(
            sortBy: [SortDescriptor(\BudgetTransaction.date), SortDescriptor(\BudgetTransaction.createdAt)])
        if let interval {
            let start = interval.start
            let end = interval.end
            descriptor.predicate = #Predicate<BudgetTransaction> { $0.date >= start && $0.date <= end }
        }
        return try context.fetch(descriptor).map(csvRow)
    }

    /// Doar tranzacțiile care corespund `filter` (aceeași filtrare ca în ecranul Tranzacții, din BudgetCore),
    /// sortate crescător după dată (apoi `createdAt`).
    static func rows(from context: ModelContext, matching filter: TransactionFilter,
                     now: Date = Date(), calendar: Calendar = .current) throws -> [CSVTransactionRow] {
        let descriptor = FetchDescriptor<BudgetTransaction>(
            sortBy: [SortDescriptor(\BudgetTransaction.date), SortDescriptor(\BudgetTransaction.createdAt)])
        let all = try context.fetch(descriptor)
        let matching = Set(filter.apply(to: all.map(\.row), now: now, calendar: calendar).map(\.id))
        return all.filter { matching.contains($0.id) }.map(csvRow)
    }

    private static func csvRow(_ tx: BudgetTransaction) -> CSVTransactionRow {
        var category: String?
        var subcategory: String?
        if let own = tx.category {
            if let parent = own.parent {
                category = parent.name
                subcategory = own.name
            } else {
                category = own.name
            }
        }
        return CSVTransactionRow(
            date: tx.date,
            amount: Money(minorUnits: tx.amountMinor, currency: Currency(rawValue: tx.currency)),
            merchant: tx.merchant?.canonicalName ?? tx.rawMerchant,
            category: category, subcategory: subcategory, note: tx.note,
            source: sourceLabel(tx.sourceRaw), status: statusLabel(tx.statusRaw),
            tags: tx.tags.map { $0.name }.sorted())
    }

    /// Etichete în română pentru valorile raw din store; necunoscut ⇒ valoarea raw.
    static func sourceLabel(_ raw: String) -> String {
        switch TransactionSource(rawValue: raw) {
        case .applePay: String(localized: "Apple Pay")
        case .manual: String(localized: "Manual")
        case .receipt: String(localized: "Bon")
        case .importFile: String(localized: "Import")
        case .recurring: String(localized: "Abonament")
        case nil: raw
        }
    }

    static func statusLabel(_ raw: String) -> String {
        switch TransactionStatus(rawValue: raw) {
        case .pending: String(localized: "În așteptare")
        case .confirmed: String(localized: "Confirmată")
        case nil: raw
        }
    }

    static func export(context: ModelContext, interval: DateInterval? = nil,
                       timeZone: TimeZone = .current) throws -> Data {
        CSVExporter.export(try rows(from: context, interval: interval), timeZone: timeZone)
    }

    /// Export pe filtru (vezi `rows(from:matching:now:calendar:)`).
    static func export(context: ModelContext, matching filter: TransactionFilter,
                       now: Date = Date(), calendar: Calendar = .current,
                       timeZone: TimeZone = .current) throws -> Data {
        CSVExporter.export(try rows(from: context, matching: filter, now: now, calendar: calendar), timeZone: timeZone)
    }
}
