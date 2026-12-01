import Foundation

/// Constante pentru înregistrarea automată a abonamentelor (tranzacții `pending` generate în ziua scadentă).
public enum RecurringAutoLog {
    /// Fereastra (zile calendaristice, ±) dintre scadență și plata reală care o acoperă.
    public static let windowDays = 3
    /// Toleranța relativă la sumă: 25% din suma așteptată.
    public static let toleranceFraction = Decimal(string: "0.25")!
    /// Toleranța minimă absolută, în unități minore (200 = 2 lei).
    public static let minToleranceMinor: Int64 = 200
    /// Scadențele mai vechi de atâtea zile față de azi nu se mai generează (`skipStale`).
    public static let maxLookbackDays = 45

    /// Toleranța maximă admisă (unități minore, `Decimal`) pentru o sumă așteptată.
    static func tolerance(expected: Money) -> Decimal {
        let magnitude = Decimal(expected.minorUnits) < 0 ? -Decimal(expected.minorUnits) : Decimal(expected.minorUnits)
        return max(magnitude * toleranceFraction, Decimal(minToleranceMinor))
    }

    /// `true` dacă `amount` e în toleranță față de `expected` (aceeași monedă obligatorie).
    static func amountMatches(_ amount: Money, expected: Money) -> Bool {
        guard amount.currency == expected.currency else { return false }
        let delta = Decimal(amount.minorUnits) - Decimal(expected.minorUnits)
        let absDelta = delta < 0 ? -delta : delta
        return absDelta <= tolerance(expected: expected)
    }

    /// Diferența în zile calendaristice (`b − a`), pe zile întregi în calendarul dat (sigură la DST).
    static func dayDistance(_ a: Date, _ b: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day ?? Int.max
    }

    /// Cea mai apropiată tranzacție din `candidates` care acoperă o scadență: aceeași cheie de comerciant,
    /// monedă și sumă în toleranță, dată în ±`windowDays`. Egalitate: zile, apoi diferență de sumă, apoi id.
    static func closest(
        to due: Date, expected: Money, merchantKey: String,
        among candidates: [PlannerTransaction], calendar: Calendar
    ) -> PlannerTransaction? {
        var best: (tx: PlannerTransaction, days: Int, delta: Decimal)?
        for tx in candidates where tx.merchantKey == merchantKey && amountMatches(tx.amount, expected: expected) {
            let days = abs(dayDistance(due, tx.date, calendar: calendar))
            guard days <= windowDays else { continue }
            let raw = Decimal(tx.amount.minorUnits) - Decimal(expected.minorUnits)
            let delta = raw < 0 ? -raw : raw
            if let b = best {
                let better = days != b.days ? days < b.days
                    : delta != b.delta ? delta < b.delta
                    : tx.id.uuidString < b.tx.id.uuidString
                if better { best = (tx, days, delta) }
            } else {
                best = (tx, days, delta)
            }
        }
        return best?.tx
    }
}

/// Identificator determinist al unei ocurențe (regulă + zi scadentă), ca materializarea să fie idempotentă.
public enum OccurrenceID {
    /// UUIDv8 determinist din (`ruleID`, ziua `yyyy-MM-dd` în `calendar`): FNV-1a 64-bit de două ori
    /// (seed-uri diferite) → 128 biți, cu biții de versiune (8) și variantă (RFC 4122) setați.
    ///
    /// Limitare: cheia zilei depinde de fusul orar al `calendar`; aceeași scadență sub alt fus poate da alt id.
    /// App-ul trebuie să paseze mereu `Calendar.current`.
    public static func make(ruleID: UUID, dueDay: Date, calendar: Calendar) -> UUID {
        let c = calendar.dateComponents([.year, .month, .day], from: dueDay)
        let day = pad(c.year ?? 0, 4) + "-" + pad(c.month ?? 0, 2) + "-" + pad(c.day ?? 0, 2)
        var input: [UInt8] = withUnsafeBytes(of: ruleID.uuid) { Array($0) }
        input.append(UInt8(ascii: ":"))
        input.append(contentsOf: Array(day.utf8))

        let h1 = fnv1a(input, seed: 0xcbf2_9ce4_8422_2325)
        let h2 = fnv1a(input, seed: 0x9e37_79b9_7f4a_7c15)
        var b = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            b[i] = UInt8(truncatingIfNeeded: h1 >> UInt64(56 - 8 * i))
            b[8 + i] = UInt8(truncatingIfNeeded: h2 >> UInt64(56 - 8 * i))
        }
        b[6] = (b[6] & 0x0F) | 0x80
        b[8] = (b[8] & 0x3F) | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                           b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    private static func fnv1a(_ bytes: [UInt8], seed: UInt64) -> UInt64 {
        var h = seed
        for byte in bytes {
            h ^= UInt64(byte)
            h = h &* 0x0000_0100_0000_01B3
        }
        return h
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let s = String(value)
        return s.count >= width ? s : String(repeating: "0", count: width - s.count) + s
    }
}

/// O regulă recurentă confirmată, proiectată pentru planificare.
public struct PlannerRule: Sendable, Hashable {
    public var id: UUID
    public var merchantKey: String
    public var cadence: Cadence
    public var expectedAmount: Money
    /// Prima scadență încă neprocesată.
    public var nextDate: Date
    /// Ancora zilei lunii (31 = sfârșit de lună) pentru cadențe lunare/trimestriale; `nil` = derivată din `nextDate`.
    public var anchorDay: Int?

    public init(id: UUID, merchantKey: String, cadence: Cadence, expectedAmount: Money,
                nextDate: Date, anchorDay: Int? = nil) {
        self.id = id
        self.merchantKey = merchantKey
        self.cadence = cadence
        self.expectedAmount = expectedAmount
        self.nextDate = nextDate
        self.anchorDay = anchorDay
    }
}

/// O tranzacție existentă, proiectată pentru potrivire.
public struct PlannerTransaction: Sendable, Hashable {
    public var id: UUID
    public var merchantKey: String
    public var amount: Money
    public var date: Date
    public var source: TransactionSource

    public init(id: UUID, merchantKey: String, amount: Money, date: Date, source: TransactionSource) {
        self.id = id
        self.merchantKey = merchantKey
        self.amount = amount
        self.date = date
        self.source = source
    }
}

/// Decizia pentru o scadență.
public enum PlannerAction: Sendable, Hashable {
    /// Scadență prea veche sau dinaintea `since`: nu se generează nimic.
    case skipStale(due: Date)
    /// Acoperită deja de o plată reală (tranzacția potrivită).
    case satisfied(due: Date, transactionID: UUID)
    /// Trebuie creată o tranzacție `pending` cu id-ul determinist `occurrenceID`.
    case create(occurrenceID: UUID, amount: Money, due: Date)
}

/// Rezultatul planificării pentru o regulă.
public struct PlannerOutput: Sendable, Hashable {
    public var ruleID: UUID
    /// Acțiunile în ordine cronologică.
    public var actions: [PlannerAction]
    /// Prima scadență > azi care nu e acoperită de o plată.
    public var newNextDate: Date

    public init(ruleID: UUID, actions: [PlannerAction], newNextDate: Date) {
        self.ruleID = ruleID
        self.actions = actions
        self.newNextDate = newNextDate
    }
}

/// Planifică ocurențele scadente ale regulilor recurente. Pur; `now` și `calendar` injectate.
public enum RecurringOccurrencePlanner {
    private static let maxSteps = 5_000

    /// Pentru fiecare regulă parcurge scadențele de la `nextDate` până azi (inclusiv): veche (> `maxLookbackDays`
    /// sau ziua < ziua lui `since`) → `.skipStale`; acoperită de o tranzacție non-`recurring` → `.satisfied`;
    /// altfel `.create`. O plată acoperă o singură ocurență (pe toate regulile). Scadențele din (azi, azi+`windowDays`]
    /// deja acoperite de o plată sunt `.satisfied` și cursorul avansează peste ele. `newNextDate` folosește
    /// `RecurrenceDetector.advance` din `nextDate` (păstrează ancora de final de lună).
    /// O regulă cu `expectedAmount.minorUnits <= 0` nu creează și nu potrivește nimic: doar avansează cursorul
    /// cu `.skipStale`. Sumele din `PlannerTransaction` trebuie proiectate de apelant în moneda de bază a regulii.
    public static func plan(
        rules: [PlannerRule], existing: [PlannerTransaction], now: Date, since: Date, calendar: Calendar
    ) -> [PlannerOutput] {
        let today = calendar.startOfDay(for: now)
        let sinceDay = calendar.startOfDay(for: since)
        let payments = existing.filter { $0.source != .recurring }
        var used = Set<UUID>()
        var outputs: [PlannerOutput] = []

        for rule in rules {
            var actions: [PlannerAction] = []
            let validAmount = rule.expectedAmount.minorUnits > 0
            var step = 0
            var nextDate = rule.nextDate
            while step < maxSteps {
                let due = RecurrenceDetector.advance(
                    rule.nextDate, cadence: rule.cadence, steps: step, calendar: calendar, anchorDay: rule.anchorDay)
                let ahead = RecurringAutoLog.dayDistance(today, due, calendar: calendar)
                func match() -> PlannerTransaction? {
                    guard validAmount else { return nil }
                    let available = payments.filter { !used.contains($0.id) }
                    return RecurringAutoLog.closest(to: due, expected: rule.expectedAmount, merchantKey: rule.merchantKey,
                                             among: available, calendar: calendar)
                }
                if ahead <= 0 {
                    let dueDay = calendar.startOfDay(for: due)
                    if !validAmount || dueDay < sinceDay || -ahead > RecurringAutoLog.maxLookbackDays {
                        actions.append(.skipStale(due: due))
                    } else if let tx = match() {
                        used.insert(tx.id)
                        actions.append(.satisfied(due: due, transactionID: tx.id))
                    } else {
                        let id = OccurrenceID.make(ruleID: rule.id, dueDay: due, calendar: calendar)
                        actions.append(.create(occurrenceID: id, amount: rule.expectedAmount, due: due))
                    }
                } else if ahead <= RecurringAutoLog.windowDays, let tx = match() {
                    used.insert(tx.id)
                    actions.append(.satisfied(due: due, transactionID: tx.id))
                } else {
                    nextDate = due
                    break
                }
                step += 1
                nextDate = due
            }
            outputs.append(PlannerOutput(ruleID: rule.id, actions: actions, newNextDate: nextDate))
        }
        return outputs
    }
}

/// Potrivirea unei plăți reale cu o tranzacție `recurring` aflată în așteptare.
public enum RecurringMatch {
    /// Alege tranzacția `recurring` potrivită: același comerciant și monedă, suma în toleranță față de suma
    /// pending, dată în ±`windowDays`; cea mai apropiată (apoi diferență de sumă, apoi id). Plățile `recurring`
    /// nu se reconciliază cu ele însele.
    public static func reconcile(
        payment: PlannerTransaction, pendingRecurring: [PlannerTransaction],
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> UUID? {
        guard payment.source != .recurring else { return nil }
        var best: (id: UUID, days: Int, delta: Decimal)?
        for p in pendingRecurring where p.source == .recurring && p.merchantKey == payment.merchantKey {
            guard RecurringAutoLog.amountMatches(payment.amount, expected: p.amount) else { continue }
            let days = abs(RecurringAutoLog.dayDistance(p.date, payment.date, calendar: calendar))
            guard days <= RecurringAutoLog.windowDays else { continue }
            let raw = Decimal(payment.amount.minorUnits) - Decimal(p.amount.minorUnits)
            let delta = raw < 0 ? -raw : raw
            if let b = best {
                let better = days != b.days ? days < b.days
                    : delta != b.delta ? delta < b.delta
                    : p.id.uuidString < b.id.uuidString
                if better { best = (p.id, days, delta) }
            } else {
                best = (p.id, days, delta)
            }
        }
        return best?.id
    }
}
