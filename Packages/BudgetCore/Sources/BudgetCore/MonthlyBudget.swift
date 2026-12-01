import Foundation

/// Un buget total candidat pentru o lună (specific lunii sau recurent).
public struct BudgetLimitCandidate: Sendable, Hashable {
    public var id: UUID
    /// "yyyy-MM" sau `nil` = recurent (în fiecare lună).
    public var month: String?
    public var limit: Money
    public var alertThresholds: [Int]

    public init(id: UUID, month: String?, limit: Money, alertThresholds: [Int] = [80, 100]) {
        self.id = id
        self.month = month
        self.limit = limit
        self.alertThresholds = alertThresholds
    }
}

/// Rezolvă ce buget total se aplică unei luni.
public enum BudgetResolver {
    /// Bugetul total efectiv pentru luna `monthKey`: cel specific lunii are prioritate față de cel recurent;
    /// la mai mulți candidați de același fel, deterministic (cel cu `id.uuidString` minim). `nil` dacă nu există.
    public static func effective(_ candidates: [BudgetLimitCandidate], monthKey: String) -> BudgetLimitCandidate? {
        let specific = candidates.filter { $0.month == monthKey }
        if let pick = specific.min(by: { $0.id.uuidString < $1.id.uuidString }) { return pick }
        return candidates.filter { $0.month == nil }.min(by: { $0.id.uuidString < $1.id.uuidString })
    }
}

/// O cheltuială (sau rambursare) luată în calcul pentru rezumatul lunar.
public struct SpendEntry: Sendable, Hashable {
    /// Pozitiv = cheltuială, negativ = rambursare; în moneda bugetului.
    public var amount: Money
    public var date: Date
    /// Cheltuială fixă (comerciant cu regulă recurentă): nu se extrapolează în proiecție.
    public var isRecurring: Bool

    public init(amount: Money, date: Date, isRecurring: Bool = false) {
        self.amount = amount
        self.date = date
        self.isRecurring = isRecurring
    }
}

/// Rezumatul lunar al bugetului total (pentru inelul din Dashboard).
public struct MonthlyBudgetSummary: Sendable, Equatable {
    public var monthKey: String
    public var spent: Money
    public var limit: Money?
    /// `nil` fără limită.
    public var progress: Decimal?
    /// `nil` fără limită.
    public var remaining: Money?
    /// `nil` fără limită.
    public var safeToSpendToday: Money?
    /// `nil` dacă au trecut mai puțin de `BudgetMath.projectionMinimumDays` zile din lună.
    public var projectedMonthEnd: Money?
    /// max(0, proiecție - limită); `nil` fără limită, fără proiecție sau dacă e 0.
    public var projectedOverrun: Money?
    /// `[]` fără limită.
    public var crossedThresholds: [Int]
    public var daysRemaining: Int
    public var daysInMonth: Int
}

/// Calculatorul pur al rezumatului lunar.
public enum MonthlyBudgetCalculator {
    /// Rezumatul lunii care conține `today`. Se însumează doar intrările din perioadă
    /// (`start <= date < end`) și în `currency`; suma e saturată la `Int64`.
    /// Un buget în altă monedă decât `currency` se tratează ca „fără limită”.
    public static func summarize(
        entries: [SpendEntry], budget: BudgetLimitCandidate?, today: Date,
        calendar: Calendar, currency: Currency = .ron
    ) -> MonthlyBudgetSummary {
        let period = MonthPeriod(containing: today, calendar: calendar)

        var total: Int64 = 0
        var fixedTotal: Int64 = 0
        for entry in entries
        where entry.amount.currency == currency && entry.date >= period.start && entry.date < period.end {
            let (sum, overflow) = total.addingReportingOverflow(entry.amount.minorUnits)
            total = overflow ? (entry.amount.minorUnits > 0 ? Int64.max : Int64.min) : sum
            if entry.isRecurring {
                let (fsum, foverflow) = fixedTotal.addingReportingOverflow(entry.amount.minorUnits)
                fixedTotal = foverflow ? (entry.amount.minorUnits > 0 ? Int64.max : Int64.min) : fsum
            }
        }
        let spent = Money(minorUnits: total, currency: currency)
        let projected = BudgetMath.projectedMonthEnd(
            spent: Money(minorUnits: max(0, total), currency: currency),
            fixedSpent: Money(minorUnits: fixedTotal, currency: currency), asOf: today, period: period)
        let daysRemaining = period.daysRemaining(from: today)
        let daysInMonth = period.numberOfDays()

        guard let budget, budget.limit.currency == currency else {
            return MonthlyBudgetSummary(
                monthKey: period.key, spent: spent, limit: nil, progress: nil, remaining: nil,
                safeToSpendToday: nil, projectedMonthEnd: projected, projectedOverrun: nil,
                crossedThresholds: [], daysRemaining: daysRemaining, daysInMonth: daysInMonth)
        }

        let limit = budget.limit
        var overrun: Money?
        if let projected, limit.minorUnits > 0, projected.minorUnits > limit.minorUnits {
            let (diff, overflow) = projected.minorUnits.subtractingReportingOverflow(limit.minorUnits)
            overrun = Money(minorUnits: overflow ? Int64.max : diff, currency: currency)
        }
        return MonthlyBudgetSummary(
            monthKey: period.key, spent: spent, limit: limit,
            progress: BudgetMath.progress(spent: spent, limit: limit),
            remaining: BudgetMath.remaining(spent: spent, limit: limit),
            safeToSpendToday: BudgetMath.safeToSpendToday(spent: spent, limit: limit, today: today, period: period),
            projectedMonthEnd: projected, projectedOverrun: overrun,
            crossedThresholds: BudgetMath.crossedThresholds(
                spent: spent, limit: limit, thresholds: budget.alertThresholds) ?? [],
            daysRemaining: daysRemaining, daysInMonth: daysInMonth)
    }
}
