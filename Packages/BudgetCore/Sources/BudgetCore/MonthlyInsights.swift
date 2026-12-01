import Foundation

/// O observație determinista despre luna curentă (date, nu text: fraza o produce stratul de UI).
public struct Insight: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        /// Categorie în creștere față de luna trecută (până la aceeași zi). `percent` > 0.
        case categoryIncrease(categoryID: UUID?, current: Money, previous: Money, percent: Int)
        /// Categorie în scădere față de luna trecută. `percent` > 0 (mărimea scăderii).
        case categoryDecrease(categoryID: UUID?, current: Money, previous: Money, percent: Int)
        /// Proiecția la sfârșit de lună depășește bugetul.
        case projectedOverBudget(projected: Money, limit: Money)
        /// Proiecția la sfârșit de lună încape în buget.
        case projectedUnderBudget(projected: Money, limit: Money)
        /// Comerciantul cu cel mai mare total în lună.
        case topMerchant(merchantID: UUID, name: String?, total: Money, count: Int)
        /// Cea mai mare cheltuială individuală din lună.
        case biggestExpense(amount: Money, date: Date, categoryID: UUID?, merchantName: String?)
        /// Pondere neobișnuit de mare a cheltuielilor din weekend.
        case weekendShare(percent: Int)
        /// Totalul lunii vs. luna trecută (până la aceeași zi).
        case totalChange(current: Money, previous: Money, percent: Int)
    }

    public var kind: Kind
    /// Relevanță (mai mare = mai important).
    public var score: Int
    /// Stabil, derivat din `kind`.
    public var id: String

    public init(kind: Kind, score: Int) {
        self.kind = kind
        self.score = score
        self.id = Insight.makeID(kind)
    }

    private static func makeID(_ kind: Kind) -> String {
        switch kind {
        case let .categoryIncrease(c, _, _, _): return "categoryIncrease:" + (c?.uuidString ?? "none")
        case let .categoryDecrease(c, _, _, _): return "categoryDecrease:" + (c?.uuidString ?? "none")
        case .projectedOverBudget: return "projectedOverBudget"
        case .projectedUnderBudget: return "projectedUnderBudget"
        case let .topMerchant(m, _, _, _): return "topMerchant:" + m.uuidString
        case .biggestExpense:
            return "biggestExpense"
        case .weekendShare: return "weekendShare"
        case .totalChange: return "totalChange"
        }
    }
}

/// Insight-uri lunare calculate pur, determinist, din `SpendRecord`-uri (doar moneda de bază).
public enum MonthlyInsights {
    /// Schimbarea minimă relativă (procente) pentru categorii și total.
    public static let minChangePercent = 20
    /// Pragul absolut minim al unei categorii (unități majore, ex. 50 RON), ca să nu raportăm 5 → 10 lei.
    public static let minCategoryDeltaMajor: Int64 = 50
    /// Pragul absolut minim pentru schimbarea totalului (unități majore).
    public static let minTotalDeltaMajor: Int64 = 100
    /// Zile scurse minime (inclusiv ziua curentă) pentru proiecția de buget.
    public static let minDaysForProjection = BudgetMath.projectionMinimumDays
    /// Zile scurse minime (inclusiv ziua curentă) pentru comparația cu luna trecută.
    public static let minDaysForComparison = 5
    /// Zile scurse minime pentru insight-ul de weekend.
    public static let minDaysForWeekend = 14
    /// Pondere weekend (Sâmbătă+Duminică) de la care raportăm; uniform ar fi ~29%.
    public static let weekendSharePercentThreshold = 45
    /// Total minim în lună (unități majore) și număr minim de cheltuieli pentru weekend.
    public static let weekendMinTotalMajor: Int64 = 200
    public static let weekendMinCount = 5
    /// Comerciant de top: minim 2 tranzacții și total minim (unități majore).
    public static let topMerchantMinCount = 2
    public static let topMerchantMinTotalMajor: Int64 = 100
    /// Cea mai mare cheltuială: minim (unități majore).
    public static let biggestExpenseMinMajor: Int64 = 100

    /// Maxim `limit` insight-uri pentru luna care conține `date`, ordonate după `score` desc, apoi `id`.
    /// Cheltuielile viitoare (după ziua `date`) sunt ignorate; lună fără date → `[]`.
    public static func compute(
        records: [SpendRecord], budgetLimit: Money?, currency: Currency = .ron,
        asOf date: Date, calendar: Calendar, limit: Int = 5
    ) -> [Insight] {
        guard limit > 0 else { return [] }
        let period = MonthPeriod(containing: date, calendar: calendar)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? period.end
        let end = min(period.end, dayEnd)
        let scale = currency.minorUnitScale
        func minor(_ major: Int64) -> Int64 { major * scale }

        let monthRecords = records.filter {
            $0.amount.currency == currency && $0.date >= period.start && $0.date < end
        }
        guard !monthRecords.isEmpty else { return [] }
        let daysElapsed = period.daysElapsed(asOf: date)

        var out: [Insight] = []

        // Comparație cu luna trecută — doar dacă există date acolo.
        let mom = StatsAggregator.monthOverMonth(records, asOf: date, calendar: calendar, currency: currency)
        let spent = mom.current.minorUnits
        if daysElapsed >= minDaysForComparison, mom.previous.minorUnits > 0 {
            if let p = percent(mom.delta.minorUnits, of: mom.previous.minorUnits),
               abs(p) >= minChangePercent, mom.delta.minorUnits.magnitude >= UInt64(minor(minTotalDeltaMajor)) {
                out.append(Insight(
                    kind: .totalChange(current: mom.current, previous: mom.previous, percent: abs(p)),
                    score: 60 + min(abs(p), 100) / 4))
            }
            for d in mom.byCategory where d.previous.minorUnits > 0 {
                guard let p = percent(d.delta.minorUnits, of: d.previous.minorUnits),
                      abs(p) >= minChangePercent,
                      d.delta.minorUnits.magnitude >= UInt64(minor(minCategoryDeltaMajor)) else { continue }
                let score = 50 + min(abs(p), 100) / 4
                if p > 0 {
                    out.append(Insight(
                        kind: .categoryIncrease(categoryID: d.categoryID, current: d.current, previous: d.previous, percent: p),
                        score: score + 5))
                } else {
                    out.append(Insight(
                        kind: .categoryDecrease(categoryID: d.categoryID, current: d.current, previous: d.previous, percent: -p),
                        score: score))
                }
            }
        }

        // Proiecția de buget.
        if let budget = budgetLimit, budget.currency == currency, budget.minorUnits > 0,
           daysElapsed >= minDaysForProjection {
            let fixed = monthRecords.filter(\.isRecurring).reduce(into: Int64(0)) { acc, r in
                acc = saturatingAdd(acc, r.amount.minorUnits)
            }
            if let projected = BudgetMath.projectedMonthEnd(
                spent: Money(minorUnits: spent, currency: currency),
                fixedSpent: Money(minorUnits: fixed, currency: currency), asOf: date, period: period) {
                if projected > budget {
                    out.append(Insight(kind: .projectedOverBudget(projected: projected, limit: budget), score: 100))
                } else if projected.minorUnits > 0 {
                    out.append(Insight(kind: .projectedUnderBudget(projected: projected, limit: budget), score: 40))
                }
            }
        }

        // Comerciant de top (după ID; doar cheltuieli pozitive).
        var merchants: [UUID: (total: Int64, count: Int, name: String?, latest: Date)] = [:]
        for r in monthRecords where r.amount.minorUnits > 0 {
            guard let id = r.merchantID else { continue }
            var m = merchants[id] ?? (0, 0, nil, .distantPast)
            m.total = saturatingAdd(m.total, r.amount.minorUnits)
            m.count += 1
            if let n = r.merchantName?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty, r.date >= m.latest {
                m.name = n
                m.latest = r.date
            }
            merchants[id] = m
        }
        if let top = merchants.max(by: { a, b in
            a.value.total != b.value.total ? a.value.total < b.value.total : a.key.uuidString > b.key.uuidString
        }), top.value.count >= topMerchantMinCount, top.value.total >= minor(topMerchantMinTotalMajor) {
            out.append(Insight(
                kind: .topMerchant(
                    merchantID: top.key, name: top.value.name,
                    total: Money(minorUnits: top.value.total, currency: currency), count: top.value.count),
                score: 45))
        }

        // Cea mai mare cheltuială (la egalitate: cea mai recentă, apoi comerciantul).
        if let big = monthRecords.filter({ $0.amount.minorUnits > 0 }).max(by: { a, b in
            if a.amount.minorUnits != b.amount.minorUnits { return a.amount.minorUnits < b.amount.minorUnits }
            if a.date != b.date { return a.date < b.date }
            if a.merchantName != b.merchantName { return (a.merchantName ?? "") < (b.merchantName ?? "") }
            return (a.categoryID?.uuidString ?? "") < (b.categoryID?.uuidString ?? "")
        }), big.amount.minorUnits >= minor(biggestExpenseMinMajor) {
            out.append(Insight(
                kind: .biggestExpense(
                    amount: big.amount, date: big.date, categoryID: big.categoryID, merchantName: big.merchantName),
                score: 35))
        }

        // Pondere weekend.
        let positives = monthRecords.filter { $0.amount.minorUnits > 0 }
        let positiveTotal = positives.reduce(into: Int64(0)) { $0 = saturatingAdd($0, $1.amount.minorUnits) }
        if daysElapsed >= minDaysForWeekend, positives.count >= weekendMinCount, positiveTotal >= minor(weekendMinTotalMajor) {
            let weekend = positives.filter { [1, 7].contains(calendar.component(.weekday, from: $0.date)) }
                .reduce(into: Int64(0)) { $0 = saturatingAdd($0, $1.amount.minorUnits) }
            if let p = percent(weekend, of: positiveTotal), p >= weekendSharePercentThreshold {
                out.append(Insight(kind: .weekendShare(percent: p), score: 30 + (p - weekendSharePercentThreshold) / 5))
            }
        }

        out.sort { $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id }
        return Array(out.prefix(limit))
    }

    /// `part / whole * 100`, rotunjit bancar la întreg (Decimal); `nil` dacă `whole ≤ 0`.
    static func percent(_ part: Int64, of whole: Int64) -> Int? {
        guard whole > 0 else { return nil }
        var value = Decimal(part) * 100 / Decimal(whole)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .bankers)
        if rounded >= Decimal(Int.max) { return Int.max }
        if rounded <= Decimal(Int.min) { return Int.min }
        return NSDecimalNumber(decimal: rounded).intValue
    }

    private static func saturatingAdd(_ a: Int64, _ b: Int64) -> Int64 {
        let (s, o) = a.addingReportingOverflow(b)
        return o ? (b > 0 ? Int64.max : Int64.min) : s
    }
}
