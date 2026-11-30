import Foundation

/// Nivelul de consum al bugetului lunar.
public enum BudgetLevel: Sendable, Equatable {
    /// Sub 80%.
    case ok
    /// Cel puțin 80%.
    case warning
    /// Cel puțin 100%.
    case over
}

/// Starea afișată de widget, derivată din snapshot-ul scris de aplicație.
public enum WidgetBudgetState: Sendable, Equatable {
    /// `monthKey` ≠ luna curentă sau monedă necunoscută: widget-ul afișează „Deschide aplicația”, fără sume.
    case stale
    /// Nu există buget setat; se afișează doar suma cheltuită.
    case noBudget(spent: Money)
    /// Buget setat, cu valorile derivate.
    case budget(spent: Money, limit: Money, remaining: Money, safeToday: Money, progress: Decimal, level: BudgetLevel)
}

/// Logica pură de prezentare a widget-ului de buget.
public enum WidgetBudgetPresenter {
    /// Calculează starea widget-ului la momentul `date`.
    public static func state(
        monthKey: String, currency: String, spentMinor: Int64, limitMinor: Int64?,
        at date: Date, calendar: Calendar
    ) -> WidgetBudgetState {
        let period = MonthPeriod(containing: date, calendar: calendar)
        guard period.key == monthKey, let code = Currency.from(symbolOrCode: currency) else { return .stale }
        let spent = Money(minorUnits: spentMinor, currency: code)
        guard let limitMinor else { return .noBudget(spent: spent) }
        let limit = Money(minorUnits: limitMinor, currency: code)
        let remaining = BudgetMath.remaining(spent: spent, limit: limit) ?? limit
        let safe = BudgetMath.safeToSpendToday(spent: spent, limit: limit, today: date, period: period)
            ?? Money(minorUnits: 0, currency: code)
        let progress = BudgetMath.progress(spent: spent, limit: limit) ?? 0
        return .budget(
            spent: spent, limit: limit, remaining: remaining, safeToday: safe,
            progress: progress, level: level(progress: progress))
    }

    /// `[date, începutul zilei următoare în calendar]` — intrările de timeline.
    public static func timelineDates(from date: Date, calendar: Calendar) -> [Date] {
        let startOfDay = calendar.startOfDay(for: date)
        let next = calendar.date(byAdding: .day, value: 1, to: startOfDay)
            ?? date.addingTimeInterval(86_400)
        return [date, next]
    }

    /// Nivelul din progres: ≥1 → `.over`, ≥0.8 → `.warning`, altfel `.ok`.
    public static func level(progress: Decimal) -> BudgetLevel {
        if progress >= 1 { return .over }
        if progress >= Decimal(string: "0.8")! { return .warning }
        return .ok
    }
}
