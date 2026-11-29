import Foundation

/// Totalul unei luni calendaristice (pentru graficul de trend).
public struct MonthTotal: Sendable, Hashable, Identifiable {
    /// Cheie "yyyy-MM".
    public var monthKey: String
    public var start: Date
    public var total: Money
    public var id: String { monthKey }

    public init(monthKey: String, start: Date, total: Money) {
        self.monthKey = monthKey
        self.start = start
        self.total = total
    }
}

/// Diferența pe categorie între luna curentă și cea anterioară (aceeași ziua din lună).
public struct CategoryDelta: Sendable, Hashable {
    public var categoryID: UUID?
    public var current: Money
    public var previous: Money
    public var delta: Money

    public init(categoryID: UUID?, current: Money, previous: Money, delta: Money) {
        self.categoryID = categoryID
        self.current = current
        self.previous = previous
        self.delta = delta
    }
}

/// Comparație lună-la-lună până la aceeași zi din lună.
public struct MonthOverMonth: Sendable, Equatable {
    /// Luna curentă până la `asOf` inclusiv (ziua X).
    public var current: Money
    /// Luna anterioară până la aceeași zi X (limitată la ultima zi a lunii anterioare).
    public var previous: Money
    /// `current - previous` (saturat).
    public var delta: Money
    /// `delta / previous`; `nil` dacă `previous ≤ 0`.
    public var ratio: Decimal?
    /// Sortat după |delta| descrescător, apoi `categoryID` (nil la final).
    public var byCategory: [CategoryDelta]

    public init(current: Money, previous: Money, delta: Money, ratio: Decimal?, byCategory: [CategoryDelta]) {
        self.current = current
        self.previous = previous
        self.delta = delta
        self.ratio = ratio
        self.byCategory = byCategory
    }
}

/// Total pe o zi calendaristică.
public struct DayTotal: Sendable, Hashable, Identifiable {
    /// `startOfDay` în calendarul injectat.
    public var day: Date
    public var total: Money
    public var id: Date { day }

    public init(day: Date, total: Money) {
        self.day = day
        self.total = total
    }
}

/// Celulă a heatmap-ului zi-a-săptămânii × oră.
public struct HourWeekdayCell: Sendable, Hashable {
    /// 1…7, ca în `Calendar.component(.weekday)`.
    public var weekday: Int
    /// 0…23.
    public var hour: Int
    public var total: Money
    public var count: Int

    public init(weekday: Int, hour: Int, total: Money, count: Int) {
        self.weekday = weekday
        self.hour = hour
        self.total = total
        self.count = count
    }
}

/// Statistici pure pentru trend, MoM, heatmap și distribuții. Doar înregistrările în `currency`
/// contribuie; rambursările (negative) scad; sumele sunt saturate la `Int64`.
public enum StatsAggregator {
    /// Ultimele `count` luni care se termină cu luna care conține `asOf`, în ordine cronologică;
    /// lunile fără cheltuieli au total 0. `count < 1` → `[]`.
    public static func monthlyTrend(
        _ records: [SpendRecord], months count: Int, asOf: Date, calendar: Calendar, currency: Currency = .ron
    ) -> [MonthTotal] {
        guard count >= 1 else { return [] }
        let current = MonthPeriod(containing: asOf, calendar: calendar)
        var periods: [MonthPeriod] = []
        for back in stride(from: count - 1, through: 0, by: -1) {
            guard let start = calendar.date(byAdding: .month, value: -back, to: current.start) else { continue }
            periods.append(MonthPeriod(containing: start, calendar: calendar))
        }
        var totals = [Int64](repeating: 0, count: periods.count)
        for record in records where record.amount.currency == currency {
            // Căutare binară: ultima lună cu start <= date.
            var lo = 0, hi = periods.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if periods[mid].start <= record.date { lo = mid + 1 } else { hi = mid }
            }
            let index = lo - 1
            guard index >= 0, record.date < periods[index].end else { continue }
            totals[index] = saturatingAdd(totals[index], record.amount.minorUnits)
        }
        return periods.indices.map {
            MonthTotal(
                monthKey: periods[$0].key, start: periods[$0].start,
                total: Money(minorUnits: totals[$0], currency: currency))
        }
    }

    /// Luna curentă până la `asOf` (inclusiv ziua lui) vs. luna anterioară până la aceeași zi
    /// (limitată la ultima ei zi), cu defalcare pe categorii.
    public static func monthOverMonth(
        _ records: [SpendRecord], asOf: Date, calendar: Calendar, currency: Currency = .ron
    ) -> MonthOverMonth {
        let currentPeriod = MonthPeriod(containing: asOf, calendar: calendar)
        let dayOfMonth = max(1, calendar.component(.day, from: asOf))
        let currentEnd = min(
            currentPeriod.end,
            calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: asOf)) ?? currentPeriod.end)

        let previousStartDate = calendar.date(byAdding: .month, value: -1, to: currentPeriod.start)
            ?? currentPeriod.start
        let previousPeriod = MonthPeriod(containing: previousStartDate, calendar: calendar)
        let previousDays = min(dayOfMonth, max(previousPeriod.numberOfDays(), 1))
        let previousEnd = min(
            previousPeriod.end,
            calendar.date(byAdding: .day, value: previousDays, to: previousPeriod.start) ?? previousPeriod.end)

        var current: Int64 = 0, previous: Int64 = 0
        var perCategory: [UUID?: (current: Int64, previous: Int64)] = [:]
        for record in records where record.amount.currency == currency {
            let value = record.amount.minorUnits
            if record.date >= currentPeriod.start && record.date < currentEnd {
                current = saturatingAdd(current, value)
                let old = perCategory[record.categoryID] ?? (0, 0)
                perCategory[record.categoryID] = (saturatingAdd(old.current, value), old.previous)
            } else if record.date >= previousPeriod.start && record.date < previousEnd {
                previous = saturatingAdd(previous, value)
                let old = perCategory[record.categoryID] ?? (0, 0)
                perCategory[record.categoryID] = (old.current, saturatingAdd(old.previous, value))
            }
        }

        let deltas: [CategoryDelta] = perCategory.compactMap { id, pair in
            guard pair.current != 0 || pair.previous != 0 else { return nil }
            return CategoryDelta(
                categoryID: id,
                current: Money(minorUnits: pair.current, currency: currency),
                previous: Money(minorUnits: pair.previous, currency: currency),
                delta: Money(minorUnits: saturatingSub(pair.current, pair.previous), currency: currency))
        }.sorted { a, b in
            let ma = a.delta.minorUnits.magnitude, mb = b.delta.minorUnits.magnitude
            if ma != mb { return ma > mb }
            switch (a.categoryID, b.categoryID) {
            case let (x?, y?): return x.uuidString < y.uuidString
            case (_?, nil): return true
            default: return false
            }
        }

        let delta = saturatingSub(current, previous)
        let ratio: Decimal? = previous > 0 ? Decimal(delta) / Decimal(previous) : nil
        return MonthOverMonth(
            current: Money(minorUnits: current, currency: currency),
            previous: Money(minorUnits: previous, currency: currency),
            delta: Money(minorUnits: delta, currency: currency),
            ratio: ratio, byCategory: deltas)
    }

    /// Câte un `DayTotal` pentru fiecare zi a lunii care conține `month` (inclusiv zile cu 0), cronologic.
    public static func dailyTotals(
        _ records: [SpendRecord], month: Date, calendar: Calendar, currency: Currency = .ron
    ) -> [DayTotal] {
        let period = MonthPeriod(containing: month, calendar: calendar)
        var days: [Date] = []
        var cursor = calendar.startOfDay(for: period.start)
        while cursor < period.end {
            days.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = calendar.startOfDay(for: next)
            if cursor <= days[days.count - 1] { break }
        }
        var totals: [Date: Int64] = [:]
        for record in records where record.amount.currency == currency {
            guard record.date >= period.start, record.date < period.end else { continue }
            let day = calendar.startOfDay(for: record.date)
            totals[day] = saturatingAdd(totals[day] ?? 0, record.amount.minorUnits)
        }
        return days.map { DayTotal(day: $0, total: Money(minorUnits: totals[$0] ?? 0, currency: currency)) }
    }

    /// Matrice completă 7×24 (168 celule, ordonate după `weekday`, apoi `hour`), doar din
    /// înregistrările date (filtrarea pe perioadă o face apelantul).
    public static func hourWeekdayHeatmap(
        _ records: [SpendRecord], calendar: Calendar, currency: Currency = .ron
    ) -> [HourWeekdayCell] {
        var totals = [Int64](repeating: 0, count: 168)
        var counts = [Int](repeating: 0, count: 168)
        for record in records where record.amount.currency == currency {
            let c = calendar.dateComponents([.weekday, .hour], from: record.date)
            guard let weekday = c.weekday, let hour = c.hour,
                (1...7).contains(weekday), (0...23).contains(hour) else { continue }
            let index = (weekday - 1) * 24 + hour
            totals[index] = saturatingAdd(totals[index], record.amount.minorUnits)
            counts[index] += 1
        }
        return (0..<168).map {
            HourWeekdayCell(
                weekday: $0 / 24 + 1, hour: $0 % 24,
                total: Money(minorUnits: totals[$0], currency: currency), count: counts[$0])
        }
    }

    /// Total pe zi a săptămânii (7 elemente, index 0 = `calendar.firstWeekday`).
    public static func weekdayTotals(
        _ records: [SpendRecord], calendar: Calendar, currency: Currency = .ron
    ) -> [(weekday: Int, total: Money)] {
        var totals = [Int64](repeating: 0, count: 7)
        for record in records where record.amount.currency == currency {
            let weekday = calendar.component(.weekday, from: record.date)
            guard (1...7).contains(weekday) else { continue }
            totals[weekday - 1] = saturatingAdd(totals[weekday - 1], record.amount.minorUnits)
        }
        let first = min(max(calendar.firstWeekday, 1), 7)
        return (0..<7).map { offset in
            let weekday = (first - 1 + offset) % 7 + 1
            return (weekday: weekday, total: Money(minorUnits: totals[weekday - 1], currency: currency))
        }
    }

    // MARK: - Intern

    private static func saturatingAdd(_ a: Int64, _ b: Int64) -> Int64 {
        let (sum, overflow) = a.addingReportingOverflow(b)
        return overflow ? (b > 0 ? Int64.max : Int64.min) : sum
    }

    private static func saturatingSub(_ a: Int64, _ b: Int64) -> Int64 {
        let (diff, overflow) = a.subtractingReportingOverflow(b)
        return overflow ? (b < 0 ? Int64.max : Int64.min) : diff
    }
}
