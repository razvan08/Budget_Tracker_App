import Foundation

/// Proiecție simplă (pură) a unei tranzacții pentru listare, filtrare și grupare.
public struct TransactionRow: Sendable, Hashable, Identifiable {
    public var id: UUID
    public var amount: Money
    public var date: Date
    public var merchantName: String?
    public var rawMerchant: String?
    public var categoryID: UUID?
    public var categoryName: String?
    public var note: String?

    public init(
        id: UUID,
        amount: Money,
        date: Date,
        merchantName: String? = nil,
        rawMerchant: String? = nil,
        categoryID: UUID? = nil,
        categoryName: String? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.amount = amount
        self.date = date
        self.merchantName = merchantName
        self.rawMerchant = rawMerchant
        self.categoryID = categoryID
        self.categoryName = categoryName
        self.note = note
    }
}

/// Perioadă de timp pentru filtrarea tranzacțiilor.
public enum DatePeriod: Sendable, Hashable {
    case all
    case thisMonth
    case lastMonth
    /// Ultimele 30 de zile calendaristice, inclusiv azi (de la începutul zilei de acum 29 de zile până la sfârșitul zilei curente).
    case last30Days
    case custom(ClosedRange<Date>)

    /// Intervalul închis corespunzător, în calendarul dat; `nil` pentru `.all`.
    /// Luna merge de la începutul lunii până la ultimul instant al ei (exclusiv începutul lunii următoare).
    public func range(now: Date, calendar: Calendar) -> ClosedRange<Date>? {
        switch self {
        case .all:
            return nil
        case .custom(let range):
            return range
        case .thisMonth:
            return Self.monthRange(containing: now, calendar: calendar)
        case .lastMonth:
            guard let anchor = calendar.date(byAdding: .month, value: -1, to: now) else { return nil }
            return Self.monthRange(containing: anchor, calendar: calendar)
        case .last30Days:
            let today = calendar.startOfDay(for: now)
            guard let start = calendar.date(byAdding: .day, value: -29, to: today),
                  let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
            return start...Self.lastInstant(before: tomorrow)
        }
    }

    private static func monthRange(containing date: Date, calendar: Calendar) -> ClosedRange<Date>? {
        guard let interval = calendar.dateInterval(of: .month, for: date) else { return nil }
        return interval.start...lastInstant(before: interval.end)
    }

    private static func lastInstant(before date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.nextDown)
    }
}

/// Filtru combinat (toate condițiile active se aplică prin AND).
public struct TransactionFilter: Sendable, Hashable {
    public var query: String
    public var categoryIDs: Set<UUID>
    public var includeUncategorized: Bool
    public var period: DatePeriod
    public var minAmount: Money?
    public var maxAmount: Money?

    public init(
        query: String = "",
        categoryIDs: Set<UUID> = [],
        includeUncategorized: Bool = false,
        period: DatePeriod = .all,
        minAmount: Money? = nil,
        maxAmount: Money? = nil
    ) {
        self.query = query
        self.categoryIDs = categoryIDs
        self.includeUncategorized = includeUncategorized
        self.period = period
        self.minAmount = minAmount
        self.maxAmount = maxAmount
    }

    /// `true` dacă măcar o condiție restrânge rezultatele.
    public var isActive: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !categoryIDs.isEmpty
            || includeUncategorized
            || period != .all
            || minAmount != nil
            || maxAmount != nil
    }

    /// Dacă rândul respectă toate condițiile filtrului.
    ///
    /// - Text: „conține” pe comerciant, comerciant brut, categorie și notă, comparat prin
    ///   `MerchantNormalizer.normalize` (insensibil la diacritice/majuscule). Dacă textul se parsează
    ///   ca sumă (`AmountParser`), se potrivesc și tranzacțiile cu exact acea sumă (în valoare absolută).
    /// - Categorii: set gol și `includeUncategorized == false` înseamnă orice categorie.
    /// - Sume: comparate pe unități minore, capetele incluse. O limită (`minAmount`/`maxAmount`) se aplică
    ///   doar rândurilor cu aceeași monedă ca limita; rândurile în altă monedă nu sunt excluse de ea.
    public func matches(_ row: TransactionRow, now: Date, calendar: Calendar) -> Bool {
        if let range = period.range(now: now, calendar: calendar), !range.contains(row.date) {
            return false
        }
        if !categoryIDs.isEmpty || includeUncategorized {
            if let id = row.categoryID {
                if !categoryIDs.contains(id) { return false }
            } else if !includeUncategorized {
                return false
            }
        }
        if let minAmount, minAmount.currency == row.amount.currency, row.amount.minorUnits < minAmount.minorUnits { return false }
        if let maxAmount, maxAmount.currency == row.amount.currency, row.amount.minorUnits > maxAmount.minorUnits { return false }
        return matchesQuery(row)
    }

    private func matchesQuery(_ row: TransactionRow) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let needle = MerchantNormalizer.normalize(trimmed)
        if !needle.isEmpty {
            let fields = [row.merchantName, row.rawMerchant, row.categoryName, row.note]
            for field in fields {
                if let field, MerchantNormalizer.normalize(field).contains(needle) { return true }
            }
        }
        if let parsed = AmountParser.parse(trimmed, defaultCurrency: row.amount.currency),
           parsed.currency == row.amount.currency,
           abs(parsed.minorUnits) == abs(row.amount.minorUnits) {
            return true
        }
        return false
    }
}

/// Tranzacțiile unei zile.
public struct TransactionDaySection: Sendable, Hashable, Identifiable {
    /// Începutul zilei (în calendarul folosit la grupare).
    public var id: Date
    public var rows: [TransactionRow]
    public var total: Money

    public init(id: Date, rows: [TransactionRow], total: Money) {
        self.id = id
        self.rows = rows
        self.total = total
    }

    /// `true` dacă există rânduri într-o altă monedă decât cea a totalului (totalul le omite).
    public var hasMixedCurrencies: Bool {
        rows.contains { $0.amount.currency != total.currency }
    }
}

public enum TransactionGrouping {
    /// Grupează pe zile: zile descrescător, rânduri descrescător după dată (egalitate → `id.uuidString`).
    /// Totalul zilei presupune o singură monedă: dacă apar monede diferite, totalul rămâne în moneda
    /// primului rând al secțiunii (după sortare) și adună doar rândurile în aceeași monedă.
    public static func byDay(_ rows: [TransactionRow], calendar: Calendar) -> [TransactionDaySection] {
        let grouped = Dictionary(grouping: rows) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in
            let sorted = grouped[day, default: []].sorted {
                $0.date != $1.date ? $0.date > $1.date : $0.id.uuidString < $1.id.uuidString
            }
            let currency = sorted[0].amount.currency
            let sum = sorted.filter { $0.amount.currency == currency }.reduce(Int64(0)) { $0 + $1.amount.minorUnits }
            return TransactionDaySection(id: day, rows: sorted, total: Money(minorUnits: sum, currency: currency))
        }
    }
}
