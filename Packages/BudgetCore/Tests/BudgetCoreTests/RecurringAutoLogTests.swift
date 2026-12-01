import Testing
import Foundation
@testable import BudgetCore

@Suite("RecurringAutoLog")
struct RecurringAutoLogTests {
    static func makeCal(_ tz: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        return c
    }
    static let utc = makeCal("UTC")
    static let buc = makeCal("Europe/Bucharest")

    static func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 9, cal: Calendar = utc) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }
    static func ron(_ minor: Int64) -> Money { Money(minorUnits: minor) }

    static func rule(_ key: String = "streamix", minor: Int64 = 4599, cadence: Cadence = .monthly,
                     next: Date, anchor: Int? = nil, id: UUID = UUID()) -> PlannerRule {
        PlannerRule(id: id, merchantKey: key, cadence: cadence, expectedAmount: ron(minor), nextDate: next, anchorDay: anchor)
    }
    static func tx(_ minor: Int64, _ date: Date, key: String = "streamix",
                   source: TransactionSource = .applePay, currency: Currency = .ron,
                   id: UUID = UUID()) -> PlannerTransaction {
        PlannerTransaction(id: id, merchantKey: key, amount: Money(minorUnits: minor, currency: currency),
                           date: date, source: source)
    }
    static func plan(_ rules: [PlannerRule], _ existing: [PlannerTransaction] = [], now: Date,
                     since: Date = d(2020, 1, 1), cal: Calendar = utc) -> [PlannerOutput] {
        RecurringOccurrencePlanner.plan(rules: rules, existing: existing, now: now, since: since, calendar: cal)
    }

    // MARK: constante / enum

    @Test func constantsAndSource() {
        #expect(RecurringAutoLog.windowDays == 3)
        #expect(RecurringAutoLog.toleranceFraction == Decimal(string: "0.25")!)
        #expect(RecurringAutoLog.minToleranceMinor == 200)
        #expect(RecurringAutoLog.maxLookbackDays == 45)
        #expect(TransactionSource.recurring.rawValue == "recurring")
        #expect(TransactionSource(rawValue: "recurring") == .recurring)
    }

    // MARK: OccurrenceID

    @Test func occurrenceIDDeterministic() {
        let rid = UUID()
        let a = OccurrenceID.make(ruleID: rid, dueDay: Self.d(2026, 3, 5), calendar: Self.utc)
        let b = OccurrenceID.make(ruleID: rid, dueDay: Self.d(2026, 3, 5, 22), calendar: Self.utc)
        #expect(a == b)
        #expect(a != OccurrenceID.make(ruleID: rid, dueDay: Self.d(2026, 3, 6), calendar: Self.utc))
        #expect(a != OccurrenceID.make(ruleID: UUID(), dueDay: Self.d(2026, 3, 5), calendar: Self.utc))
    }

    @Test func occurrenceIDVersionAndVariant() {
        let id = OccurrenceID.make(ruleID: UUID(), dueDay: Self.d(2026, 1, 31), calendar: Self.utc)
        let u = id.uuid
        #expect(u.6 >> 4 == 8)
        #expect(u.8 >> 6 == 0b10)
        #expect(id.uuidString.count == 36)
    }

    @Test func occurrenceIDStableKnownValue() {
        let rid = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let a = OccurrenceID.make(ruleID: rid, dueDay: Self.d(2026, 1, 31), calendar: Self.utc)
        let b = OccurrenceID.make(ruleID: rid, dueDay: Self.d(2026, 1, 31), calendar: Self.buc)
        #expect(a == b)  // aceeași zi calendaristică 2026-01-31 în ambele calendare (09:00 UTC / 11:00 București)
    }

    @Test func occurrenceIDUsesCalendarDay() {
        // 23:30 UTC pe 5 martie = 01:30 pe 6 martie la București.
        let instant = Self.d(2026, 3, 5, 23, cal: Self.utc).addingTimeInterval(1800)
        let rid = UUID()
        let inUTC = OccurrenceID.make(ruleID: rid, dueDay: instant, calendar: Self.utc)
        let inBuc = OccurrenceID.make(ruleID: rid, dueDay: instant, calendar: Self.buc)
        #expect(inUTC != inBuc)
        #expect(inBuc == OccurrenceID.make(ruleID: rid, dueDay: Self.d(2026, 3, 6, 12, cal: Self.buc), calendar: Self.buc))
    }

    // MARK: planner

    @Test func createsPendingOnDueDay() {
        let r = Self.rule(next: Self.d(2026, 3, 10))
        let out = Self.plan([r], now: Self.d(2026, 3, 10, 18))
        #expect(out.count == 1)
        guard case .create(let occ, let amount, let due) = out[0].actions[0] else { Issue.record("așteptat create"); return }
        #expect(out[0].actions.count == 1)
        #expect(occ == OccurrenceID.make(ruleID: r.id, dueDay: due, calendar: Self.utc))
        #expect(amount == Self.ron(4599))
        #expect(out[0].newNextDate == Self.d(2026, 4, 10))
    }

    @Test func futureDueProducesNothing() {
        let out = Self.plan([Self.rule(next: Self.d(2026, 3, 20))], now: Self.d(2026, 3, 10))
        #expect(out[0].actions.isEmpty)
        #expect(out[0].newNextDate == Self.d(2026, 3, 20))
    }

    @Test func endOfMonthAnchorKept() {
        let r = Self.rule(next: Self.d(2026, 1, 31))
        let out = Self.plan([r], now: Self.d(2026, 3, 31, 20))
        // 31 ian e la 59 de zile de azi → stale; 28 feb și 31 mar se creează (ancora 31 se păstrează).
        #expect(out[0].actions[0] == .skipStale(due: Self.d(2026, 1, 31)))
        let dues = out[0].actions.compactMap { a -> Date? in
            if case .create(_, _, let due) = a { return due } else { return nil }
        }
        #expect(dues == [Self.d(2026, 2, 28), Self.d(2026, 3, 31)])
        #expect(out[0].newNextDate == Self.d(2026, 4, 30))
    }

    @Test func dstSpringForwardKeepsOneOccurrencePerDay() {
        // Europe/Bucharest: tranziția DST 2026-03-29. Scadență săptămânală, ora locală 00:30.
        let cal = Self.buc
        let start = Self.d(2026, 3, 22, 0, cal: cal).addingTimeInterval(1800)
        let r = Self.rule(cadence: .weekly, next: start)
        let now = Self.d(2026, 4, 5, 12, cal: cal)
        let out = Self.plan([r], now: now, cal: cal)
        let creates = out[0].actions.compactMap { a -> (UUID, Date)? in
            if case .create(let id, _, let due) = a { return (id, due) } else { return nil }
        }
        #expect(creates.count == 3)  // 22 mar, 29 mar, 5 apr
        let days = creates.map { cal.dateComponents([.month, .day], from: $0.1) }
        #expect(days.map(\.day) == [22, 29, 5])
        #expect(Set(creates.map(\.0)).count == 3)
        #expect(out[0].newNextDate == Self.d(2026, 4, 12, 0, cal: cal).addingTimeInterval(1800))
    }

    @Test func dstDayDistanceIsWholeDays() {
        let cal = Self.buc
        let a = Self.d(2026, 3, 28, 23, cal: cal)
        let b = Self.d(2026, 3, 29, 1, cal: cal)
        #expect(RecurringAutoLog.dayDistance(a, b, calendar: cal) == 1)
        #expect(RecurringAutoLog.dayDistance(Self.d(2026, 3, 28, 0, cal: cal), Self.d(2026, 3, 31, 23, cal: cal), calendar: cal) == 3)
    }

    @Test func sinceCutover() {
        let r = Self.rule(next: Self.d(2026, 3, 1))
        let out = Self.plan([r], now: Self.d(2026, 5, 2), since: Self.d(2026, 4, 1))
        let a = out[0].actions
        #expect(a.count == 3)
        #expect(a[0] == .skipStale(due: Self.d(2026, 3, 1)))
        guard case .create(_, _, let d1) = a[1], case .create(_, _, let d2) = a[2] else { Issue.record("create"); return }
        #expect(d1 == Self.d(2026, 4, 1))  // exact ziua `since`: nu e veche
        #expect(d2 == Self.d(2026, 5, 1))
    }

    @Test func multipleMissedAndStaleByLookback() {
        // Săptămânal; azi 20 mar; 45 de zile înapoi = 3 feb (inclusiv). 2 feb e stale.
        let r = Self.rule(cadence: .weekly, next: Self.d(2026, 1, 26))
        let out = Self.plan([r], now: Self.d(2026, 3, 20))
        var stale = 0, create = 0
        for a in out[0].actions {
            switch a {
            case .skipStale: stale += 1
            case .create: create += 1
            case .satisfied: Issue.record("neașteptat")
            }
        }
        // scadențe: 26 ian, 2 feb, 9 feb, 16 feb, 23 feb, 2 mar, 9 mar, 16 mar
        #expect(out[0].actions.count == 8)
        #expect(stale == 2)   // 26 ian (53 zile), 2 feb (46 zile)
        #expect(create == 6)  // 9 feb = 39 zile ... 16 mar
        #expect(out[0].newNextDate == Self.d(2026, 3, 23))
    }

    @Test func lookbackBoundaryIs45Days() {
        let now = Self.d(2026, 3, 20)
        let edge = Self.d(2026, 2, 3)   // exact 45 zile
        let over = Self.d(2026, 2, 2)   // 46 zile
        let o1 = Self.plan([Self.rule(cadence: .yearly, next: edge)], now: now)
        let o2 = Self.plan([Self.rule(cadence: .yearly, next: over)], now: now)
        if case .create = o1[0].actions[0] {} else { Issue.record("45 zile trebuie create") }
        #expect(o2[0].actions[0] == .skipStale(due: over))
    }

    @Test func satisfiedByPaymentInWindow() {
        let r = Self.rule(next: Self.d(2026, 3, 10))
        let p = Self.tx(4599, Self.d(2026, 3, 8))
        let out = Self.plan([r], [p], now: Self.d(2026, 3, 10))
        #expect(out[0].actions == [.satisfied(due: Self.d(2026, 3, 10), transactionID: p.id)])
        #expect(out[0].newNextDate == Self.d(2026, 4, 10))
    }

    @Test func windowBoundary() {
        let r = Self.rule(next: Self.d(2026, 3, 10))
        let inside = Self.tx(4599, Self.d(2026, 3, 13, 23))   // +3 zile
        let outside = Self.tx(4599, Self.d(2026, 3, 14, 1))   // +4 zile
        let now = Self.d(2026, 3, 15)
        #expect(Self.plan([r], [inside], now: now)[0].actions == [.satisfied(due: Self.d(2026, 3, 10), transactionID: inside.id)])
        if case .create = Self.plan([r], [outside], now: now)[0].actions[0] {} else { Issue.record("în afara ferestrei") }
    }

    @Test func toleranceBoundary() {
        // 4599: 25% = 1149.75 → |Δ| ≤ 1149.75, deci 1149 da, 1150 nu.
        let r = Self.rule(next: Self.d(2026, 3, 10))
        let ok = Self.tx(4599 + 1149, Self.d(2026, 3, 10))
        let no = Self.tx(4599 + 1150, Self.d(2026, 3, 10))
        #expect(RecurringAutoLog.amountMatches(ok.amount, expected: r.expectedAmount))
        #expect(!RecurringAutoLog.amountMatches(no.amount, expected: r.expectedAmount))
        if case .satisfied = Self.plan([r], [ok], now: Self.d(2026, 3, 10))[0].actions[0] {} else { Issue.record("ok") }
        if case .create = Self.plan([r], [no], now: Self.d(2026, 3, 10))[0].actions[0] {} else { Issue.record("no") }
    }

    @Test func minimumToleranceForSmallAmounts() {
        // 500 minor → 25% = 125 < 200 → toleranța e 200.
        let exp = Self.ron(500)
        #expect(RecurringAutoLog.amountMatches(Self.ron(700), expected: exp))
        #expect(RecurringAutoLog.amountMatches(Self.ron(300), expected: exp))
        #expect(!RecurringAutoLog.amountMatches(Self.ron(701), expected: exp))
    }

    @Test func differentCurrencyOrMerchantDoesNotMatch() {
        let r = Self.rule(next: Self.d(2026, 3, 10))
        let eur = Self.tx(4599, Self.d(2026, 3, 10), currency: .eur)
        let other = Self.tx(4599, Self.d(2026, 3, 10), key: "altceva")
        let out = Self.plan([r], [eur, other], now: Self.d(2026, 3, 10))
        if case .create = out[0].actions[0] {} else { Issue.record("trebuie create") }
    }

    @Test func recurringSourceNeverSatisfies() {
        let r = Self.rule(next: Self.d(2026, 3, 10))
        let pending = Self.tx(4599, Self.d(2026, 3, 10), source: .recurring)
        if case .create = Self.plan([r], [pending], now: Self.d(2026, 3, 10))[0].actions[0] {} else { Issue.record("create") }
    }

    @Test func closestPaymentWins() {
        let r = Self.rule(next: Self.d(2026, 3, 10))
        let far = Self.tx(4599, Self.d(2026, 3, 12))
        let near = Self.tx(4599, Self.d(2026, 3, 11))
        let out = Self.plan([r], [far, near], now: Self.d(2026, 3, 12))
        #expect(out[0].actions == [.satisfied(due: Self.d(2026, 3, 10), transactionID: near.id)])
    }

    @Test func onePaymentCoversOnlyOneOccurrence() {
        // Săptămânal: scadențe 10 și 13 mar; o singură plată pe 11 mar e în ±3 față de ambele.
        let r = Self.rule(cadence: .weekly, next: Self.d(2026, 3, 3))
        let p = Self.tx(4599, Self.d(2026, 3, 6))   // între 3 mar (+3) și 10 mar (-4) → doar prima
        let out = Self.plan([r], [p], now: Self.d(2026, 3, 10))
        let a = out[0].actions
        #expect(a.count == 2)
        #expect(a[0] == .satisfied(due: Self.d(2026, 3, 3), transactionID: p.id))
        if case .create = a[1] {} else { Issue.record("a doua ocurență trebuie create") }

        // Cadență de 2 zile simulată cu 2 reguli aceeași comerciant: plata se consumă o dată.
        let r1 = Self.rule(next: Self.d(2026, 3, 10))
        let r2 = Self.rule(next: Self.d(2026, 3, 11))
        let single = Self.tx(4599, Self.d(2026, 3, 10))
        let out2 = Self.plan([r1, r2], [single], now: Self.d(2026, 3, 11))
        if case .satisfied = out2[0].actions[0] {} else { Issue.record("prima satisfied") }
        if case .create = out2[1].actions[0] {} else { Issue.record("a doua create") }
    }

    @Test func lookaheadSatisfiedAdvancesCursor() {
        // Plată anticipată cu 2 zile: scadența 12 mar, azi 10 mar.
        let r = Self.rule(next: Self.d(2026, 3, 12))
        let p = Self.tx(4599, Self.d(2026, 3, 10))
        let out = Self.plan([r], [p], now: Self.d(2026, 3, 10))
        #expect(out[0].actions == [.satisfied(due: Self.d(2026, 3, 12), transactionID: p.id)])
        #expect(out[0].newNextDate == Self.d(2026, 4, 12))
    }

    @Test func lookaheadBeyondWindowNotConsumed() {
        let r = Self.rule(next: Self.d(2026, 3, 14))   // +4 zile
        let p = Self.tx(4599, Self.d(2026, 3, 11))
        let out = Self.plan([r], [p], now: Self.d(2026, 3, 10))
        #expect(out[0].actions.isEmpty)
        #expect(out[0].newNextDate == Self.d(2026, 3, 14))
    }

    @Test func lookaheadUncoveredNotCreated() {
        let r = Self.rule(next: Self.d(2026, 3, 12))
        let out = Self.plan([r], now: Self.d(2026, 3, 10))
        #expect(out[0].actions.isEmpty)
        #expect(out[0].newNextDate == Self.d(2026, 3, 12))
    }

    @Test func idempotentIDsAcrossRuns() {
        let r = Self.rule(next: Self.d(2026, 3, 10))
        let a = Self.plan([r], now: Self.d(2026, 3, 10, 8))
        let b = Self.plan([r], now: Self.d(2026, 3, 10, 21))
        #expect(a == b)
    }

    @Test func nonPositiveExpectedAmountOnlyAdvances() {
        for minor: Int64 in [0, -500] {
            let r = Self.rule(minor: minor, next: Self.d(2026, 2, 10))
            let p = Self.tx(minor, Self.d(2026, 3, 10))
            let out = Self.plan([r], [p], now: Self.d(2026, 3, 10))
            #expect(out[0].actions == [.skipStale(due: Self.d(2026, 2, 10)), .skipStale(due: Self.d(2026, 3, 10))])
            #expect(out[0].newNextDate == Self.d(2026, 4, 10))
        }
    }

    // MARK: RecurringMatch

    @Test func reconcilePicksClosestPending() {
        let pay = Self.tx(4599, Self.d(2026, 3, 11))
        let p1 = Self.tx(4599, Self.d(2026, 3, 9), source: .recurring)
        let p2 = Self.tx(4599, Self.d(2026, 3, 10), source: .recurring)
        #expect(RecurringMatch.reconcile(payment: pay, pendingRecurring: [p1, p2]) == p2.id)
    }

    @Test func reconcileRespectsWindowToleranceCurrencyMerchant() {
        let pay = Self.tx(4599, Self.d(2026, 3, 11))
        let tooFar = Self.tx(4599, Self.d(2026, 3, 7), source: .recurring)         // 4 zile
        let edge = Self.tx(4599, Self.d(2026, 3, 8), source: .recurring)           // 3 zile
        let wrongAmt = Self.tx(9999, Self.d(2026, 3, 11), source: .recurring)
        let wrongCur = Self.tx(4599, Self.d(2026, 3, 11), source: .recurring, currency: .eur)
        let wrongMerchant = Self.tx(4599, Self.d(2026, 3, 11), key: "altceva", source: .recurring)
        #expect(RecurringMatch.reconcile(payment: pay, pendingRecurring: [tooFar, wrongAmt, wrongCur, wrongMerchant]) == nil)
        #expect(RecurringMatch.reconcile(payment: pay, pendingRecurring: [tooFar, edge]) == edge.id)
        #expect(RecurringMatch.reconcile(payment: pay, pendingRecurring: []) == nil)
    }

    @Test func reconcileIgnoresNonRecurringCandidates() {
        let pay = Self.tx(4599, Self.d(2026, 3, 11))
        let manual = Self.tx(4599, Self.d(2026, 3, 11), source: .manual)
        #expect(RecurringMatch.reconcile(payment: pay, pendingRecurring: [manual]) == nil)
    }
}
