import Foundation

/// Un buget candidat pentru o categorie (specific lunii sau recurent).
public struct CategoryBudgetCandidate: Sendable, Hashable {
    public var id: UUID
    public var categoryID: UUID
    /// "yyyy-MM" sau `nil` = recurent (în fiecare lună).
    public var month: String?
    public var limit: Money
    public var alertThresholds: [Int]

    public init(id: UUID, categoryID: UUID, month: String?, limit: Money, alertThresholds: [Int] = [80, 100]) {
        self.id = id
        self.categoryID = categoryID
        self.month = month
        self.limit = limit
        self.alertThresholds = alertThresholds
    }
}

/// Starea unui buget de categorie în luna curentă.
public struct CategoryBudgetStatus: Sendable, Equatable, Identifiable {
    public var budgetID: UUID
    public var categoryID: UUID
    public var monthKey: String
    /// Cheltuielile din subarborele categoriei, în perioadă (rambursările scad).
    public var spent: Money
    public var limit: Money
    /// spent/limit; 0 dacă limita ≤ 0.
    public var progress: Decimal
    /// limit − spent (poate fi negativ), saturat.
    public var remaining: Money
    public var crossedThresholds: [Int]
    /// `nil` dacă au trecut mai puțin de `BudgetMath.projectionMinimumDays` zile din lună.
    public var projectedMonthEnd: Money?
    public var id: UUID { budgetID }

    public init(
        budgetID: UUID, categoryID: UUID, monthKey: String, spent: Money, limit: Money, progress: Decimal,
        remaining: Money, crossedThresholds: [Int], projectedMonthEnd: Money?
    ) {
        self.budgetID = budgetID
        self.categoryID = categoryID
        self.monthKey = monthKey
        self.spent = spent
        self.limit = limit
        self.progress = progress
        self.remaining = remaining
        self.crossedThresholds = crossedThresholds
        self.projectedMonthEnd = projectedMonthEnd
    }
}

/// O alertă de buget de trimis (o singură dată per `key`).
public struct BudgetAlert: Sendable, Hashable {
    /// Id-ul bugetului (total sau de categorie).
    public var budgetID: UUID
    /// `nil` = bugetul total.
    public var categoryID: UUID?
    public var monthKey: String
    public var threshold: Int
    /// Cheie de deduplicare: `"<categoryID.uuidString | total>|<monthKey>|<threshold>"`.
    /// Nu conține `budgetID` (un override de lună sau un buget recreat are alt id, dar nu trebuie să retrimită alerta),
    /// nici sume, nici nume. Un prag deja trimis nu se rearmează în aceeași lună, chiar dacă limita crește.
    public var key: String

    public init(budgetID: UUID, categoryID: UUID?, monthKey: String, threshold: Int) {
        self.budgetID = budgetID
        self.categoryID = categoryID
        self.monthKey = monthKey
        self.threshold = threshold
        self.key = BudgetAlert.makeKey(categoryID: categoryID, monthKey: monthKey, threshold: threshold)
    }

    static func makeKey(categoryID: UUID?, monthKey: String, threshold: Int) -> String {
        "\(categoryID?.uuidString ?? "total")|\(monthKey)|\(threshold)"
    }
}

/// Bugete pe categorii (rollup pe subarbore).
public enum CategoryBudgets {
    /// Pentru fiecare categorie: bugetul specific lunii are prioritate față de cel recurent;
    /// la duplicate, id minim (ca `BudgetResolver`). Rezultat sortat după `categoryID`.
    public static func effective(_ candidates: [CategoryBudgetCandidate], monthKey: String) -> [CategoryBudgetCandidate] {
        var byCategory: [UUID: [CategoryBudgetCandidate]] = [:]
        for candidate in candidates { byCategory[candidate.categoryID, default: []].append(candidate) }
        var result: [CategoryBudgetCandidate] = []
        for (_, group) in byCategory {
            let specific = group.filter { $0.month == monthKey }
            let pool = specific.isEmpty ? group.filter { $0.month == nil } : specific
            if let pick = pool.min(by: { $0.id.uuidString < $1.id.uuidString }) { result.append(pick) }
        }
        return result.sorted { $0.categoryID.uuidString < $1.categoryID.uuidString }
    }

    /// Status pentru fiecare buget efectiv; sortat după progress desc, apoi categoryID.
    /// Ignoră bugetele în altă monedă decât `currency` și categoriile inexistente.
    public static func statuses(
        _ candidates: [CategoryBudgetCandidate], records: [SpendRecord], categories: [CategoryNode],
        today: Date, calendar: Calendar, currency: Currency = .ron
    ) -> [CategoryBudgetStatus] {
        let period = MonthPeriod(containing: today, calendar: calendar)
        let index = SpendingBreakdown.nodeIndex(categories)
        let budgets = effective(candidates, monthKey: period.key)
            .filter { $0.limit.currency == currency && index[$0.categoryID] != nil }
        guard !budgets.isEmpty else { return [] }

        // Cheltuielile din perioadă, o singură dată pe înregistrare: lanțul de strămoși al categoriei.
        var totals: [UUID: Int64] = [:]
        var fixedTotals: [UUID: Int64] = [:]
        let wanted = Set(budgets.map(\.categoryID))
        for record in records
        where record.amount.currency == currency && record.date >= period.start && record.date < period.end {
            guard let cid = record.categoryID else { continue }
            for node in SpendingBreakdown.chain(from: cid, index: index) where wanted.contains(node.id) {
                let value = record.amount.minorUnits
                let (sum, overflow) = totals[node.id, default: 0].addingReportingOverflow(value)
                totals[node.id] = overflow ? (value > 0 ? Int64.max : Int64.min) : sum
                if record.isRecurring {
                    let (fsum, foverflow) = fixedTotals[node.id, default: 0].addingReportingOverflow(value)
                    fixedTotals[node.id] = foverflow ? (value > 0 ? Int64.max : Int64.min) : fsum
                }
            }
        }

        let result = budgets.map { budget -> CategoryBudgetStatus in
            let total = totals[budget.categoryID] ?? 0
            let spent = Money(minorUnits: total, currency: currency)
            let limit = budget.limit
            return CategoryBudgetStatus(
                budgetID: budget.id, categoryID: budget.categoryID, monthKey: period.key,
                spent: spent, limit: limit,
                progress: BudgetMath.progress(spent: spent, limit: limit) ?? 0,
                remaining: BudgetMath.remaining(spent: spent, limit: limit) ?? limit,
                crossedThresholds: BudgetMath.crossedThresholds(
                    spent: spent, limit: limit, thresholds: budget.alertThresholds) ?? [],
                projectedMonthEnd: BudgetMath.projectedMonthEnd(
                    spent: Money(minorUnits: max(0, total), currency: currency),
                    fixedSpent: Money(minorUnits: fixedTotals[budget.categoryID] ?? 0, currency: currency),
                    asOf: today, period: period))
        }
        return result.sorted {
            if $0.progress != $1.progress { return $0.progress > $1.progress }
            if $0.categoryID != $1.categoryID { return $0.categoryID.uuidString < $1.categoryID.uuidString }
            return $0.budgetID.uuidString < $1.budgetID.uuidString
        }
    }
}

/// Planificatorul alertelor de buget (80% / 100%), cu deduplicare prin chei deja trimise.
public enum BudgetAlertPlanner {
    /// Alertele NOI: pentru fiecare status (și opțional rezumatul total), pragurile atinse în luna curentă
    /// ale căror chei nu sunt în `alreadySent`. Doar pragul cel mai mare nou atins per buget produce alertă;
    /// pragurile mai mici noi se întorc în `alsoMarkSent` (de marcat ca trimise fără notificare).
    /// Alertele: bugetul total primul, apoi categoriile în ordinea intrării.
    public static func plan(
        categoryStatuses: [CategoryBudgetStatus], total: MonthlyBudgetSummary?, totalBudgetID: UUID?,
        alreadySent: Set<String>
    ) -> (alerts: [BudgetAlert], alsoMarkSent: Set<String>) {
        var alerts: [BudgetAlert] = []
        var implicit: Set<String> = []

        func consider(budgetID: UUID, categoryID: UUID?, monthKey: String, crossed: [Int]) {
            let fresh = Set(crossed).filter {
                !alreadySent.contains(BudgetAlert.makeKey(categoryID: categoryID, monthKey: monthKey, threshold: $0))
            }
            guard let top = fresh.max() else { return }
            alerts.append(BudgetAlert(budgetID: budgetID, categoryID: categoryID, monthKey: monthKey, threshold: top))
            for lower in fresh where lower != top {
                implicit.insert(BudgetAlert.makeKey(categoryID: categoryID, monthKey: monthKey, threshold: lower))
            }
        }

        if let total, let totalBudgetID, total.limit != nil {
            consider(budgetID: totalBudgetID, categoryID: nil, monthKey: total.monthKey, crossed: total.crossedThresholds)
        }
        for status in categoryStatuses {
            consider(budgetID: status.budgetID, categoryID: status.categoryID, monthKey: status.monthKey,
                     crossed: status.crossedThresholds)
        }
        return (alerts, implicit)
    }
}
