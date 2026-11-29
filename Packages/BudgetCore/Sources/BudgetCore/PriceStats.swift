import Foundation

/// O observație de preț unitar pentru un produs (dintr-o linie de bon) — fără SwiftData.
public struct PriceObservation: Sendable, Hashable {
    public var productID: UUID
    public var date: Date
    public var unitPrice: Money
    public var merchantID: UUID?
    public var merchantName: String?

    public init(productID: UUID, date: Date, unitPrice: Money, merchantID: UUID?, merchantName: String?) {
        self.productID = productID
        self.date = date
        self.unitPrice = unitPrice
        self.merchantID = merchantID
        self.merchantName = merchantName
    }
}

/// Statistici de preț pentru un produs.
public struct PriceSummary: Sendable, Equatable {
    public var productID: UUID
    public var count: Int
    /// Cea mai recentă observație (dată, apoi merchantID/UUID pentru tie-break).
    public var last: PriceObservation
    public var minimum: Money
    public var maximum: Money
    /// Media aritmetică, rotunjită bancar la unități minore.
    public var average: Money
    /// `last` − observația anterioară (cronologic); nil dacă `count == 1`.
    public var changeFromPrevious: Money?
    /// `change / previous`; nil dacă `previous ≤ 0` sau lipsește.
    public var changeRatio: Decimal?

    public init(
        productID: UUID, count: Int, last: PriceObservation, minimum: Money, maximum: Money,
        average: Money, changeFromPrevious: Money?, changeRatio: Decimal?
    ) {
        self.productID = productID
        self.count = count
        self.last = last
        self.minimum = minimum
        self.maximum = maximum
        self.average = average
        self.changeFromPrevious = changeFromPrevious
        self.changeRatio = changeRatio
    }
}

/// Prețul unui produs la un magazin (pentru comparație).
public struct StorePrice: Sendable, Hashable, Identifiable {
    /// nil = comerciant necunoscut.
    public var merchantID: UUID?
    /// Ultimul nume nenul.
    public var merchantName: String?
    public var lastPrice: Money
    public var lastDate: Date
    public var averagePrice: Money
    public var count: Int
    /// După `lastPrice`; la egalitate toate sunt `true`.
    public var isCheapest: Bool
    public var id: String

    public init(
        merchantID: UUID?, merchantName: String?, lastPrice: Money, lastDate: Date,
        averagePrice: Money, count: Int, isCheapest: Bool
    ) {
        self.merchantID = merchantID
        self.merchantName = merchantName
        self.lastPrice = lastPrice
        self.lastDate = lastDate
        self.averagePrice = averagePrice
        self.count = count
        self.isCheapest = isCheapest
        self.id = merchantID?.uuidString ?? "unknown"
    }
}

/// Cheltuiala pe un produs la un comerciant (drill-down comerciant → produs).
public struct ProductSpend: Sendable, Hashable, Identifiable {
    /// nil = linii fără produs.
    public var productID: UUID?
    /// canonicalName (+ " " + variant), dat de apelant.
    public var title: String?
    public var total: Money
    public var quantity: Decimal
    public var count: Int
    public var id: String

    public init(productID: UUID?, title: String?, total: Money, quantity: Decimal, count: Int) {
        self.productID = productID
        self.title = title
        self.total = total
        self.quantity = quantity
        self.count = count
        self.id = productID?.uuidString ?? "none"
    }
}

/// O linie de bon proiectată pentru drill-down.
public struct ProductLineRecord: Sendable, Hashable {
    public var productID: UUID?
    public var title: String?
    public var lineTotal: Money
    public var quantity: Decimal
    public var date: Date
    public var merchantID: UUID?

    public init(productID: UUID?, title: String?, lineTotal: Money, quantity: Decimal, date: Date, merchantID: UUID?) {
        self.productID = productID
        self.title = title
        self.lineTotal = lineTotal
        self.quantity = quantity
        self.date = date
        self.merchantID = merchantID
    }
}

/// Statistici de preț pe produs și comparație între magazine.
/// Doar înregistrările în `currency` contribuie; sumele sunt saturate la `Int64`.
public enum PriceStats {
    /// Doar observațiile produsului dat, în `currency`; nil dacă nu există niciuna.
    public static func summary(
        for productID: UUID, _ observations: [PriceObservation], currency: Currency = .ron
    ) -> PriceSummary? {
        let sorted = history(for: productID, observations, currency: currency)
        guard let last = sorted.last else { return nil }
        let values = sorted.map(\.unitPrice.minorUnits)

        var change: Money?
        var ratio: Decimal?
        if sorted.count >= 2 {
            let previous = sorted[sorted.count - 2].unitPrice.minorUnits
            let now = last.unitPrice.minorUnits
            let (diff, overflow) = now.subtractingReportingOverflow(previous)
            let delta = overflow ? (now > previous ? Int64.max : Int64.min) : diff
            change = Money(minorUnits: delta, currency: currency)
            if previous > 0 { ratio = Decimal(delta) / Decimal(previous) }
        }
        return PriceSummary(
            productID: productID, count: sorted.count, last: last,
            minimum: Money(minorUnits: values.min() ?? 0, currency: currency),
            maximum: Money(minorUnits: values.max() ?? 0, currency: currency),
            average: average(values, currency: currency),
            changeFromPrevious: change, changeRatio: ratio)
    }

    /// Istoric cronologic (dată asc, tie-break determinist) pentru chart.
    public static func history(
        for productID: UUID, _ observations: [PriceObservation], currency: Currency = .ron
    ) -> [PriceObservation] {
        observations
            .filter { $0.productID == productID && $0.unitPrice.currency == currency }
            .sorted(by: isChronological)
    }

    /// Comparație pe magazine pentru produs; sortat după lastPrice asc, apoi nume (nil la final), apoi id.
    public static func storeComparison(
        for productID: UUID, _ observations: [PriceObservation], currency: Currency = .ron
    ) -> [StorePrice] {
        let sorted = history(for: productID, observations, currency: currency)
        var groups: [UUID?: [PriceObservation]] = [:]
        for item in sorted { groups[item.merchantID, default: []].append(item) }

        var stores: [StorePrice] = []
        for (merchantID, items) in groups {
            guard let last = items.last else { continue }
            // `items` e cronologic: ultimul nume nenul = ultimul întâlnit.
            var name: String?
            for item in items {
                if let raw = item.merchantName {
                    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { name = trimmed }
                }
            }
            stores.append(StorePrice(
                merchantID: merchantID, merchantName: name, lastPrice: last.unitPrice, lastDate: last.date,
                averagePrice: average(items.map(\.unitPrice.minorUnits), currency: currency),
                count: items.count, isCheapest: false))
        }
        let cheapest = stores.map(\.lastPrice.minorUnits).min()
        for index in stores.indices { stores[index].isCheapest = stores[index].lastPrice.minorUnits == cheapest }
        return stores.sorted { a, b in
            if a.lastPrice.minorUnits != b.lastPrice.minorUnits { return a.lastPrice.minorUnits < b.lastPrice.minorUnits }
            switch (a.merchantName, b.merchantName) {
            case let (x?, y?) where x != y: return x < y
            case (nil, _?): return false
            case (_?, nil): return true
            default: break
            }
            return a.id < b.id
        }
    }

    /// Produse cumpărate la un comerciant (merchantID nil = toate liniile fără comerciant) în [start, end);
    /// sortat după total desc, apoi titlu, apoi id. Omite total == 0.
    public static func productsBought(
        at merchantID: UUID?, _ lines: [ProductLineRecord], in period: MonthPeriod, currency: Currency = .ron
    ) -> [ProductSpend] {
        struct Acc {
            var total: Int64 = 0
            var quantity = Decimal(0)
            var count = 0
            var title: (date: Date, text: String)?
        }
        var groups: [UUID?: Acc] = [:]
        for line in lines
        where line.lineTotal.currency == currency && line.merchantID == merchantID
            && line.date >= period.start && line.date < period.end {
            var acc = groups[line.productID] ?? Acc()
            let value = line.lineTotal.minorUnits
            let (sum, overflow) = acc.total.addingReportingOverflow(value)
            acc.total = overflow ? (value > 0 ? Int64.max : Int64.min) : sum
            acc.quantity += line.quantity
            acc.count += 1
            if let raw = line.title {
                let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    if let current = acc.title {
                        if line.date > current.date || (line.date == current.date && text > current.text) {
                            acc.title = (line.date, text)
                        }
                    } else {
                        acc.title = (line.date, text)
                    }
                }
            }
            groups[line.productID] = acc
        }
        return groups.compactMap { productID, acc -> ProductSpend? in
            guard acc.total != 0 else { return nil }
            return ProductSpend(
                productID: productID, title: acc.title?.text,
                total: Money(minorUnits: acc.total, currency: currency),
                quantity: acc.quantity, count: acc.count)
        }
        .sorted { a, b in
            if a.total.minorUnits != b.total.minorUnits { return a.total.minorUnits > b.total.minorUnits }
            switch (a.title, b.title) {
            case let (x?, y?) where x != y: return x < y
            case (nil, _?): return false
            case (_?, nil): return true
            default: break
            }
            return a.id < b.id
        }
    }

    // MARK: - Intern

    private static func isChronological(_ a: PriceObservation, _ b: PriceObservation) -> Bool {
        if a.date != b.date { return a.date < b.date }
        let ka = a.merchantID?.uuidString ?? "", kb = b.merchantID?.uuidString ?? ""
        if ka != kb { return ka < kb }
        if a.unitPrice.minorUnits != b.unitPrice.minorUnits { return a.unitPrice.minorUnits < b.unitPrice.minorUnits }
        return (a.merchantName ?? "") < (b.merchantName ?? "")
    }

    /// Media aritmetică în `Decimal` (fără overflow la sumare), rotunjire bancară, saturată la `Int64`.
    private static func average(_ values: [Int64], currency: Currency) -> Money {
        guard !values.isEmpty else { return Money(minorUnits: 0, currency: currency) }
        var sum = Decimal(0)
        for value in values { sum += Decimal(value) }
        var quotient = sum / Decimal(values.count)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &quotient, 0, .bankers)
        let minor: Int64
        if rounded >= Decimal(Int64.max) { minor = .max }
        else if rounded <= Decimal(Int64.min) { minor = .min }
        else { minor = NSDecimalNumber(decimal: rounded).int64Value }
        return Money(minorUnits: minor, currency: currency)
    }
}
