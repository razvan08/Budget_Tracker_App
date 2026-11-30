import Foundation

/// Cadența unei plăți recurente. `rawValue` e identic cu `RecurrenceCadence` din app.
public enum Cadence: String, Sendable, Hashable, CaseIterable {
    case weekly, biweekly, monthly, quarterly, yearly
}

/// O apariție (tranzacție) a unui comerciant, proiectată pentru detecția recurenței.
public struct RecurrenceObservation: Sendable, Hashable {
    public var transactionID: UUID
    /// `MerchantNormalizer.normalize(nume)` sau `merchantID.uuidString`.
    public var merchantKey: String
    public var merchantName: String?
    public var amount: Money
    public var date: Date

    public init(transactionID: UUID, merchantKey: String, merchantName: String?, amount: Money, date: Date) {
        self.transactionID = transactionID
        self.merchantKey = merchantKey
        self.merchantName = merchantName
        self.amount = amount
        self.date = date
    }
}

/// Un abonament / o plată recurentă detectată.
public struct RecurrenceCandidate: Sendable, Hashable, Identifiable {
    public var merchantKey: String
    public var merchantName: String?
    public var cadence: Cadence
    /// Mediana sumelor.
    public var typicalAmount: Money
    /// `max − min` > 10% din mediană.
    public var amountVaries: Bool
    public var lastDate: Date
    public var nextDate: Date
    public var occurrences: Int
    /// 0…1: fracția intervalelor în toleranță × factor de număr (min(occ/4, 1); yearly: min(occ/2, 1)).
    public var confidence: Decimal
    /// Ziua lunii de ancorare pentru cadențe lunare/trimestriale (ex. 31); 0 = ziua din `nextDate`.
    public var anchorDay: Int
    public var id: String { merchantKey + "|" + cadence.rawValue }

    public init(
        merchantKey: String, merchantName: String?, cadence: Cadence, typicalAmount: Money,
        amountVaries: Bool, lastDate: Date, nextDate: Date, occurrences: Int, confidence: Decimal,
        anchorDay: Int = 0
    ) {
        self.merchantKey = merchantKey
        self.merchantName = merchantName
        self.cadence = cadence
        self.typicalAmount = typicalAmount
        self.amountVaries = amountVaries
        self.lastDate = lastDate
        self.nextDate = nextDate
        self.occurrences = occurrences
        self.confidence = confidence
        self.anchorDay = anchorDay
    }
}

/// O plată prevăzută în calendar.
public struct UpcomingPayment: Sendable, Hashable, Identifiable {
    public var merchantKey: String
    public var merchantName: String?
    public var cadence: Cadence
    public var date: Date
    public var amount: Money
    public var id: String { merchantKey + "|" + cadence.rawValue + "|" + String(Int(date.timeIntervalSince1970)) }

    public init(merchantKey: String, merchantName: String?, cadence: Cadence, date: Date, amount: Money) {
        self.merchantKey = merchantKey
        self.merchantName = merchantName
        self.cadence = cadence
        self.date = date
        self.amount = amount
    }
}

/// Detecția abonamentelor și a plăților recurente din istoric. Pur, determinist, calendar injectat.
public enum RecurrenceDetector {
    private struct Rule {
        let cadence: Cadence
        let range: ClosedRange<Int>
        let nominalDays: Int
        let minOccurrences: Int
    }

    private static let rules: [Rule] = [
        Rule(cadence: .weekly, range: 6...8, nominalDays: 7, minOccurrences: 3),
        Rule(cadence: .biweekly, range: 12...16, nominalDays: 14, minOccurrences: 3),
        Rule(cadence: .monthly, range: 25...34, nominalDays: 30, minOccurrences: 3),
        Rule(cadence: .quarterly, range: 84...97, nominalDays: 91, minOccurrences: 3),
        Rule(cadence: .yearly, range: 358...372, nominalDays: 365, minOccurrences: 2),
    ]

    /// Grupează pe `merchantKey` (doar sume pozitive în `currency`; aceeași zi = o singură apariție cu suma totală),
    /// cere ≥ 3 apariții (≥ 2 pentru yearly), alege cadența cu cele mai multe intervale în toleranță
    /// (egalitate → cadența mai scurtă), respinge sub `minConfidence` sau dacă ultima apariție e mai veche
    /// de 2 cadențe față de `asOf`. Sortat după `nextDate`, apoi `merchantKey`.
    public static func detect(
        _ observations: [RecurrenceObservation], asOf: Date, calendar: Calendar,
        currency: Currency = .ron, minConfidence: Decimal = Decimal(string: "0.6")!
    ) -> [RecurrenceCandidate] {
        var groups: [String: [RecurrenceObservation]] = [:]
        for o in observations where o.amount.currency == currency && o.amount.minorUnits > 0 {
            groups[o.merchantKey, default: []].append(o)
        }
        var result: [RecurrenceCandidate] = []
        for key in groups.keys.sorted() {
            if let c = candidate(key: key, group: groups[key] ?? [], asOf: asOf, calendar: calendar,
                                 currency: currency, minConfidence: minConfidence) {
                result.append(c)
            }
        }
        result.sort { a, b in
            if a.nextDate != b.nextDate { return a.nextDate < b.nextDate }
            if a.merchantKey != b.merchantKey { return a.merchantKey < b.merchantKey }
            return a.cadence.rawValue < b.cadence.rawValue
        }
        return result
    }

    /// Plățile prevăzute în `[from, to)`: proiectează din `nextDate` cu cadența. Sortat după dată, apoi `merchantKey`.
    /// O plată restantă (`nextDate < from`) nu apare ca atare; apar doar ocurențele proiectate care cad în interval.
    public static func upcoming(
        _ candidates: [RecurrenceCandidate], from: Date, to: Date, calendar: Calendar
    ) -> [UpcomingPayment] {
        guard from < to else { return [] }
        var result: [UpcomingPayment] = []
        for c in candidates {
            let anchor: Int? = c.anchorDay > 0 ? c.anchorDay : nil
            var step = 0
            while step < 5_000 {
                let date = advance(c.nextDate, cadence: c.cadence, steps: step, calendar: calendar, anchorDay: anchor)
                if date >= to { break }
                if date >= from {
                    result.append(UpcomingPayment(merchantKey: c.merchantKey, merchantName: c.merchantName,
                                                  cadence: c.cadence, date: date, amount: c.typicalAmount))
                }
                step += 1
            }
        }
        result.sort { a, b in
            if a.date != b.date { return a.date < b.date }
            return a.merchantKey < b.merchantKey
        }
        return result
    }

    /// Total lunar estimat (weekly ≈ 52/12, biweekly ≈ 26/12, monthly 1, quarterly 1/3, yearly 1/12),
    /// sumat în `Decimal` și rotunjit bancar o singură dată; saturat la `Int64`. Ignoră alte monede.
    public static func monthlyCost(_ candidates: [RecurrenceCandidate], currency: Currency = .ron) -> Money {
        var total = Decimal(0)
        for c in candidates where c.typicalAmount.currency == currency {
            let factor: Decimal
            switch c.cadence {
            case .weekly: factor = Decimal(52) / Decimal(12)
            case .biweekly: factor = Decimal(26) / Decimal(12)
            case .monthly: factor = 1
            case .quarterly: factor = Decimal(1) / Decimal(3)
            case .yearly: factor = Decimal(1) / Decimal(12)
            }
            total += Decimal(c.typicalAmount.minorUnits) * factor
        }
        var scaled = total
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .bankers)
        return Money(minorUnits: clamp(rounded), currency: currency)
    }

    // MARK: - Intern

    private struct DayPoint {
        var day: Date
        var amount: Int64
    }

    private static func candidate(
        key: String, group: [RecurrenceObservation], asOf: Date, calendar: Calendar,
        currency: Currency, minConfidence: Decimal
    ) -> RecurrenceCandidate? {
        let sorted = group.sorted { a, b in
            if a.date != b.date { return a.date < b.date }
            return a.transactionID.uuidString < b.transactionID.uuidString
        }
        var points: [DayPoint] = []
        var name: String?
        var lastExact = sorted[0].date
        for o in sorted {
            let day = calendar.startOfDay(for: o.date)
            if let last = points.last, last.day == day {
                points[points.count - 1].amount = saturatedAdd(last.amount, o.amount.minorUnits)
            } else {
                points.append(DayPoint(day: day, amount: o.amount.minorUnits))
            }
            if let n = o.merchantName, !n.isEmpty { name = n }
            lastExact = o.date
        }
        let count = points.count
        guard count >= 2 else { return nil }

        var intervals: [Int] = []
        for i in 1..<count {
            guard let d = calendar.dateComponents([.day], from: points[i - 1].day, to: points[i].day).day else { return nil }
            intervals.append(d)
        }

        var best: (rule: Rule, hits: Int)?
        for rule in rules where count >= rule.minOccurrences {
            let hits = intervals.filter { rule.range.contains($0) }.count
            if hits > (best?.hits ?? 0) { best = (rule, hits) }
        }
        guard let chosen = best else { return nil }

        let base = chosen.rule.cadence == .yearly ? 2 : 4
        let regularity = Decimal(chosen.hits) / Decimal(intervals.count)
        let countFactor = Decimal(min(count, base)) / Decimal(base)
        let confidence = regularity * countFactor
        guard confidence >= minConfidence else { return nil }

        // Abonament oprit: ultima apariție mai veche de 2 cadențe.
        let lastDay = points[count - 1].day
        if let since = calendar.dateComponents([.day], from: lastDay, to: calendar.startOfDay(for: asOf)).day,
           since > 2 * chosen.rule.nominalDays {
            return nil
        }

        let amounts = points.map(\.amount).sorted()
        let median = medianOf(amounts)
        let spread = Decimal(amounts[amounts.count - 1]) - Decimal(amounts[0])
        let varies = spread * 10 > Decimal(median)

        var anchor = 0
        if chosen.rule.cadence == .monthly || chosen.rule.cadence == .quarterly {
            let days = points.map { calendar.component(.day, from: $0.day) }
            let lastDayOfMonth = calendar.range(of: .day, in: .month, for: lastDay)?.count ?? 31
            let lastComponent = days[count - 1]
            anchor = lastComponent == lastDayOfMonth ? (days.max() ?? lastComponent) : lastComponent
        }
        let next = advance(lastExact, cadence: chosen.rule.cadence, steps: 1, calendar: calendar,
                           anchorDay: anchor > 0 ? anchor : nil)
        return RecurrenceCandidate(
            merchantKey: key, merchantName: name, cadence: chosen.rule.cadence,
            typicalAmount: Money(minorUnits: median, currency: currency), amountVaries: varies,
            lastDate: lastExact, nextDate: next, occurrences: count, confidence: confidence, anchorDay: anchor)
    }

    /// `date` avansată cu `steps` cadențe, calculat direct (fără buclă); `steps <= 0` întoarce `date`.
    /// Pentru `.monthly` / `.quarterly` ancora e `anchorDay` dacă e dat; altfel 31 dacă `date` cade în ultima zi a
    /// lunii, altfel ziua din `date`; ziua se limitează la lungimea lunii țintă (31 ian → 28 feb → 31 mar).
    /// Compromis: fără `anchorDay`, o ancoră reală de 28 februarie devine 31 din martie.
    /// `weekly`, `biweekly` și `yearly` adună direct (29 feb + 1 an → 28 feb).
    public static func advance(
        _ date: Date, cadence: Cadence, steps: Int, calendar: Calendar, anchorDay: Int? = nil
    ) -> Date {
        guard steps > 0 else { return date }
        switch cadence {
        case .weekly: return calendar.date(byAdding: .day, value: 7 * steps, to: date) ?? date
        case .biweekly: return calendar.date(byAdding: .day, value: 14 * steps, to: date) ?? date
        case .yearly: return calendar.date(byAdding: .year, value: steps, to: date) ?? date
        case .monthly, .quarterly:
            let months = (cadence == .monthly ? 1 : 3) * steps
            let day = calendar.component(.day, from: date)
            let currentLength = calendar.range(of: .day, in: .month, for: date)?.count ?? 31
            let anchor = anchorDay ?? (day == currentLength ? 31 : day)
            var parts = calendar.dateComponents([.year, .month, .hour, .minute, .second], from: date)
            parts.day = 1
            guard let first = calendar.date(from: parts),
                  let shifted = calendar.date(byAdding: .month, value: months, to: first),
                  let length = calendar.range(of: .day, in: .month, for: shifted)?.count else { return date }
            var target = calendar.dateComponents([.year, .month, .hour, .minute, .second], from: shifted)
            target.day = min(max(anchor, 1), length)
            return calendar.date(from: target) ?? date
        }
    }

    private static func medianOf(_ sorted: [Int64]) -> Int64 {
        let n = sorted.count
        if n % 2 == 1 { return sorted[n / 2] }
        let a = sorted[n / 2 - 1], b = sorted[n / 2]
        return a / 2 + b / 2 + (a % 2 + b % 2) / 2
    }

    private static func saturatedAdd(_ a: Int64, _ b: Int64) -> Int64 {
        let (sum, overflow) = a.addingReportingOverflow(b)
        return overflow ? (b > 0 ? Int64.max : Int64.min) : sum
    }

    private static func clamp(_ value: Decimal) -> Int64 {
        if value >= Decimal(Int64.max) { return Int64.max }
        if value <= Decimal(Int64.min) { return Int64.min }
        return NSDecimalNumber(decimal: value).int64Value
    }
}
