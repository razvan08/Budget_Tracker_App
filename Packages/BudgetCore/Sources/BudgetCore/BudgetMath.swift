import Foundation

/// O lună calendaristică (început inclusiv, sfârșit exclusiv) într-un calendar injectat.
public struct MonthPeriod: Sendable, Hashable {
    public let start: Date
    /// Începutul lunii următoare (exclusiv).
    public let end: Date
    /// Cheie de forma "yyyy-MM".
    public let key: String
    let calendar: Calendar

    public init(containing date: Date, calendar: Calendar) {
        let interval = calendar.dateInterval(of: .month, for: date)
            ?? DateInterval(start: calendar.startOfDay(for: date), duration: 86_400)
        self.start = interval.start
        self.end = interval.end
        self.calendar = calendar
        // Cheia e mereu gregoriană (an/lună calendaristice), în același fus orar ca `calendar`.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let c = gregorian.dateComponents([.year, .month], from: interval.start)
        let year = c.year ?? 0, month = c.month ?? 0
        let yearText = String(year)
        self.key = String(repeating: "0", count: max(0, 4 - yearText.count)) + yearText
            + "-" + (month < 10 ? "0" : "") + String(month)
    }

    /// Numărul de zile calendaristice din lună.
    public func numberOfDays() -> Int {
        calendar.range(of: .day, in: .month, for: start)?.count
            ?? calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    /// Zile rămase din lună, incluzând ziua curentă (0 dacă `date` e după lună).
    public func daysRemaining(from date: Date) -> Int {
        let total = numberOfDays()
        let day = calendar.startOfDay(for: date)
        if day < start { return total }
        if day >= end { return 0 }
        let days = calendar.dateComponents([.day], from: day, to: end).day ?? 0
        return min(max(days, 0), total)
    }

    /// Zile scurse din lună, incluzând ziua curentă (între 1 și `numberOfDays`).
    func daysElapsed(asOf date: Date) -> Int {
        let day = calendar.startOfDay(for: date)
        let days = (calendar.dateComponents([.day], from: start, to: day).day ?? 0) + 1
        return min(max(days, 1), max(numberOfDays(), 1))
    }
}

/// Calcule pure de buget (aritmetică pe unități minore, sigură la overflow, fără crash).
///
/// Funcțiile care primesc două sume (`spent`, `limit`) returnează `nil` dacă monedele diferă:
/// apelantul convertește în moneda bugetului; `nil` = monede diferite.
public enum BudgetMath {
    /// Raportul cheltuit / limită; 0 dacă limita ≤ 0. Poate depăși 1.
    /// `nil` dacă monedele diferă (apelantul convertește în moneda bugetului).
    public static func progress(spent: Money, limit: Money) -> Decimal? {
        guard spent.currency == limit.currency else { return nil }
        guard limit.minorUnits > 0 else { return 0 }
        return Decimal(spent.minorUnits) / Decimal(limit.minorUnits)
    }

    /// Pragurile (în procente) atinse: `spent * 100 >= limit * prag`, calculat în `Decimal`
    /// (fără overflow). Sortate, fără duplicate; goale dacă limita ≤ 0.
    /// `nil` dacă monedele diferă (apelantul convertește în moneda bugetului).
    public static func crossedThresholds(spent: Money, limit: Money, thresholds: [Int]) -> [Int]? {
        guard spent.currency == limit.currency else { return nil }
        guard limit.minorUnits > 0 else { return [] }
        let scaledSpent = Decimal(spent.minorUnits) * 100
        let limitDecimal = Decimal(limit.minorUnits)
        return Set(thresholds)
            .filter { scaledSpent >= limitDecimal * Decimal($0) }
            .sorted()
    }

    /// Cât a rămas din limită (negativ la depășire; saturat la limitele `Int64`).
    /// `nil` dacă monedele diferă (apelantul convertește în moneda bugetului).
    public static func remaining(spent: Money, limit: Money) -> Money? {
        guard spent.currency == limit.currency else { return nil }
        let (value, overflow) = limit.minorUnits.subtractingReportingOverflow(spent.minorUnits)
        let result = overflow ? (spent.minorUnits > 0 ? Int64.min : Int64.max) : value
        return Money(minorUnits: result, currency: limit.currency)
    }

    /// Suma sigură pe zi: max(0, rămas) / zile rămase (inclusiv azi), rotunjit în jos.
    /// `nil` dacă monedele diferă (apelantul convertește în moneda bugetului).
    public static func safeToSpendToday(
        spent: Money, limit: Money, today: Date, period: MonthPeriod
    ) -> Money? {
        guard let left = remaining(spent: spent, limit: limit) else { return nil }
        let days = Int64(period.daysRemaining(from: today))
        guard days > 0, left.minorUnits > 0 else { return Money(minorUnits: 0, currency: left.currency) }
        return Money(minorUnits: left.minorUnits / days, currency: left.currency)
    }

    /// Zile minime scurse din lună (inclusiv ziua curentă) înainte să se afișeze o proiecție.
    /// Înainte de acest prag extrapolarea e zgomot (ex. o chirie din ziua 1 înmulțită cu 31).
    public static let projectionMinimumDays = 7

    /// Proiecția la sfârșit de lună: `fixe + variabile / zile scurse * zile totale`, rotunjit bancar.
    /// - `fixedSpent`: partea din `spent` care vine din cheltuieli fixe (recurente); nu se extrapolează.
    /// - `nil` dacă au trecut mai puțin de `projectionMinimumDays` zile din lună.
    /// - Pentru o lună încheiată (`asOf >= period.end`) proiecția = `spent` (fără extrapolare).
    /// Calculat în `Decimal`, rezultatul saturat la limitele `Int64`.
    public static func projectedMonthEnd(
        spent: Money, fixedSpent: Money? = nil, asOf: Date, period: MonthPeriod
    ) -> Money? {
        if asOf >= period.end { return spent }
        let days = period.daysElapsed(asOf: asOf)
        guard days >= projectionMinimumDays else { return nil }
        let fixedMinor = min(max(0, fixedSpent?.minorUnits ?? 0), max(0, spent.minorUnits))
        let (variableMinor, overflow) = spent.minorUnits.subtractingReportingOverflow(fixedMinor)
        let variable = overflow ? Int64.max : variableMinor
        let total = Decimal(max(period.numberOfDays(), 1))
        var quotient = Decimal(variable) * total / Decimal(days) + Decimal(fixedMinor)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &quotient, 0, .bankers)
        return Money(minorUnits: clampToInt64(rounded), currency: spent.currency)
    }

    static func clampToInt64(_ value: Decimal) -> Int64 {
        if value >= Decimal(Int64.max) { return Int64.max }
        if value <= Decimal(Int64.min) { return Int64.min }
        return NSDecimalNumber(decimal: value).int64Value
    }
}
