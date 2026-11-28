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
        let c = calendar.dateComponents([.year, .month], from: interval.start)
        let year = c.year ?? 0, month = c.month ?? 0
        let yearText = String(year)
        self.key = String(repeating: "0", count: max(0, 4 - yearText.count)) + yearText
            + "-" + (month < 10 ? "0" : "") + String(month)
    }

    /// Numărul de zile calendaristice din lună.
    public func numberOfDays() -> Int {
        calendar.dateComponents([.day], from: start, to: end).day ?? 0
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

/// Calcule pure de buget (aritmetică întreagă pe unități minore).
public enum BudgetMath {
    /// Raportul cheltuit / limită; 0 dacă limita ≤ 0. Poate depăși 1.
    public static func progress(spent: Money, limit: Money) -> Decimal {
        requireSame(spent, limit)
        guard limit.minorUnits > 0 else { return 0 }
        return Decimal(spent.minorUnits) / Decimal(limit.minorUnits)
    }

    /// Pragurile (în procente) atinse: `spent * 100 >= limit * prag`. Sortate, fără duplicate.
    public static func crossedThresholds(spent: Money, limit: Money, thresholds: [Int]) -> [Int] {
        requireSame(spent, limit)
        guard limit.minorUnits > 0 else { return [] }
        return Set(thresholds)
            .filter { spent.minorUnits.multipliedReportingOverflow(by: 100).partialValue
                >= limit.minorUnits.multipliedReportingOverflow(by: Int64($0)).partialValue }
            .sorted()
    }

    /// Cât a rămas din limită (negativ la depășire).
    public static func remaining(spent: Money, limit: Money) -> Money {
        limit - spent
    }

    /// Suma sigură pe zi: max(0, rămas) / zile rămase (inclusiv azi), rotunjit în jos.
    public static func safeToSpendToday(
        spent: Money, limit: Money, today: Date, period: MonthPeriod, calendar: Calendar
    ) -> Money {
        let left = remaining(spent: spent, limit: limit)
        let days = Int64(period.daysRemaining(from: today))
        guard days > 0, left.minorUnits > 0 else { return Money(minorUnits: 0, currency: left.currency) }
        return Money(minorUnits: left.minorUnits / days, currency: left.currency)
    }

    /// Proiecția la sfârșit de lună: cheltuit / zile scurse * zile totale, rotunjit bancar.
    public static func projectedMonthEnd(
        spent: Money, asOf: Date, period: MonthPeriod, calendar: Calendar
    ) -> Money {
        let elapsed = Int64(period.daysElapsed(asOf: asOf))
        let total = Int64(max(period.numberOfDays(), 1))
        let minor = bankersDivide(spent.minorUnits * total, elapsed)
        return Money(minorUnits: minor, currency: spent.currency)
    }

    /// Împărțire întreagă cu rotunjire la cel mai apropiat, egalitățile la par.
    static func bankersDivide(_ numerator: Int64, _ denominator: Int64) -> Int64 {
        let q = numerator / denominator
        let r = numerator % denominator
        guard r != 0 else { return q }
        let twice = abs(r) * 2
        let step: Int64 = (numerator < 0) != (denominator < 0) ? -1 : 1
        if twice > abs(denominator) || (twice == abs(denominator) && q % 2 != 0) { return q + step }
        return q
    }

    private static func requireSame(_ a: Money, _ b: Money) {
        precondition(a.currency == b.currency, "Operație între monede diferite")
    }
}
