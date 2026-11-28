import Foundation

/// O sumă de bani stocată în unități minore (ex. bani pentru RON) — fără erori de virgulă mobilă.
public struct Money: Hashable, Sendable, Codable, Comparable {
    public var minorUnits: Int64
    public var currency: Currency

    public init(minorUnits: Int64, currency: Currency = .ron) {
        self.minorUnits = minorUnits
        self.currency = currency
    }

    /// Creează din valoare zecimală, rotunjind „bancar” la numărul de zecimale al monedei.
    public init(decimal: Decimal, currency: Currency = .ron) {
        var scaled = decimal * Decimal(currency.minorUnitScale)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .bankers)
        self.minorUnits = NSDecimalNumber(decimal: rounded).int64Value
        self.currency = currency
    }

    public var decimal: Decimal {
        Decimal(minorUnits) / Decimal(currency.minorUnitScale)
    }

    public static let zero = Money(minorUnits: 0)

    public static func < (lhs: Money, rhs: Money) -> Bool {
        precondition(lhs.currency == rhs.currency, "Comparație între monede diferite")
        return lhs.minorUnits < rhs.minorUnits
    }

    public static func + (lhs: Money, rhs: Money) -> Money {
        precondition(lhs.currency == rhs.currency, "Adunare între monede diferite")
        return Money(minorUnits: lhs.minorUnits + rhs.minorUnits, currency: lhs.currency)
    }

    public static func - (lhs: Money, rhs: Money) -> Money {
        precondition(lhs.currency == rhs.currency, "Scădere între monede diferite")
        return Money(minorUnits: lhs.minorUnits - rhs.minorUnits, currency: lhs.currency)
    }

    /// Conversie cu un curs dat (1 unitate `self.currency` = `rate` unități `target`).
    public func converted(to target: Currency, rate: Decimal) -> Money {
        if target == currency { return self }
        return Money(decimal: decimal * rate, currency: target)
    }
}

public struct Currency: Hashable, Sendable, Codable, RawRepresentable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue.uppercased() }
    public init(stringLiteral value: String) { self.init(rawValue: value) }

    public static let ron: Currency = "RON"
    public static let eur: Currency = "EUR"
    public static let usd: Currency = "USD"
    public static let gbp: Currency = "GBP"
    public static let huf: Currency = "HUF"

    /// Monede fără subdiviziuni folosite uzual.
    private static let zeroDecimal: Set<String> = ["JPY", "KRW", "HUF"]

    public var minorUnitScale: Int64 { Currency.zeroDecimal.contains(rawValue) ? 1 : 100 }

    /// Simboluri / aliasuri întâlnite în notificări și pe bonuri.
    static let aliases: [String: Currency] = [
        "RON": .ron, "LEI": .ron, "LEU": .ron,
        "EUR": .eur, "€": .eur,
        "USD": .usd, "$": .usd,
        "GBP": .gbp, "£": .gbp,
        "HUF": .huf, "FT": .huf,
    ]

    public static func from(symbolOrCode raw: String) -> Currency? {
        let key = raw.trimmingCharacters(in: .whitespaces).uppercased()
        if let known = aliases[key] { return known }
        if key.count == 3, key.allSatisfy({ $0.isLetter && $0.isASCII }) { return Currency(rawValue: key) }
        return nil
    }
}
