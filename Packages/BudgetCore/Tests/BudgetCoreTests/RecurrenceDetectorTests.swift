import Testing
import Foundation
@testable import BudgetCore

@Suite("RecurrenceDetector")
struct RecurrenceDetectorTests {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: 9))!
    }

    static func obs(_ key: String, _ minor: Int64, _ date: Date,
                    name: String? = nil, currency: Currency = .ron) -> RecurrenceObservation {
        RecurrenceObservation(transactionID: UUID(), merchantKey: key, merchantName: name ?? key,
                              amount: Money(minorUnits: minor, currency: currency), date: date)
    }

    static func detect(_ o: [RecurrenceObservation], asOf: Date) -> [RecurrenceCandidate] {
        RecurrenceDetector.detect(o, asOf: asOf, calendar: cal)
    }

    @Test func emptyInput() {
        #expect(Self.detect([], asOf: Self.d(2026, 1, 1)).isEmpty)
    }

    @Test func perfectMonthly() throws {
        let o = [(1, 15), (2, 15), (3, 15), (4, 15)].map { Self.obs("serviciu streaming a", 4999, Self.d(2026, $0.0, $0.1), name: "Serviciu Streaming A") }
        let r = Self.detect(o, asOf: Self.d(2026, 4, 20))
        let c = try #require(r.first)
        #expect(r.count == 1)
        #expect(c.cadence == .monthly)
        #expect(c.typicalAmount == Money(minorUnits: 4999))
        #expect(!c.amountVaries)
        #expect(c.occurrences == 4)
        #expect(c.confidence == 1)
        #expect(c.nextDate == Self.d(2026, 5, 15))
        #expect(c.lastDate == Self.d(2026, 4, 15))
        #expect(c.id == "serviciu streaming a|monthly")
    }

    @Test func monthlyWithJitter() throws {
        let dates = [Self.d(2026, 1, 15), Self.d(2026, 2, 17), Self.d(2026, 3, 14), Self.d(2026, 4, 16)]
        let r = Self.detect(dates.map { Self.obs("sala sport b", 12000, $0) }, asOf: Self.d(2026, 4, 25))
        #expect(try #require(r.first).cadence == .monthly)
    }

    @Test func weekly() throws {
        let start = Self.d(2026, 3, 2)
        let o = (0..<5).map { Self.obs("abonament w", 2500, Self.cal.date(byAdding: .day, value: 7 * $0, to: start)!) }
        let c = try #require(Self.detect(o, asOf: Self.d(2026, 4, 2)).first)
        #expect(c.cadence == .weekly)
        #expect(c.nextDate == Self.d(2026, 4, 6))
    }

    @Test func yearlyWithTwoOccurrences() throws {
        let o = [Self.obs("asigurare y", 90000, Self.d(2024, 3, 10)), Self.obs("asigurare y", 90000, Self.d(2025, 3, 10))]
        let c = try #require(Self.detect(o, asOf: Self.d(2025, 6, 1)).first)
        #expect(c.cadence == .yearly)
        #expect(c.nextDate == Self.d(2026, 3, 10))
        #expect(c.occurrences == 2)
    }

    @Test func variableAmountSetsFlag() throws {
        let amounts: [Int64] = [1000, 1200, 1500, 1100]
        let o = amounts.enumerated().map { Self.obs("utilitati v", $0.element, Self.d(2026, $0.offset + 1, 5)) }
        let c = try #require(Self.detect(o, asOf: Self.d(2026, 4, 10)).first)
        #expect(c.amountVaries)
        #expect(c.typicalAmount.minorUnits == 1150)
    }

    @Test func stoppedSubscriptionRejected() {
        let o = (1...4).map { Self.obs("vechi", 3000, Self.d(2025, $0, 15)) }
        #expect(Self.detect(o, asOf: Self.d(2025, 5, 1)).count == 1)
        #expect(Self.detect(o, asOf: Self.d(2025, 8, 1)).isEmpty)
    }

    @Test func irregularRejected() {
        let dates = [Self.d(2026, 1, 3), Self.d(2026, 1, 20), Self.d(2026, 3, 9), Self.d(2026, 3, 11), Self.d(2026, 5, 30)]
        #expect(Self.detect(dates.map { Self.obs("magazin test 0001", 5000, $0) }, asOf: Self.d(2026, 6, 1)).isEmpty)
    }

    @Test func tooFewOccurrencesRejected() {
        let o = [Self.obs("doua", 1000, Self.d(2026, 1, 10)), Self.obs("doua", 1000, Self.d(2026, 2, 10))]
        #expect(Self.detect(o, asOf: Self.d(2026, 2, 15)).isEmpty)
    }

    @Test func anchorOn31AndFebruary() throws {
        let dates = [Self.d(2025, 10, 31), Self.d(2025, 11, 30), Self.d(2025, 12, 31), Self.d(2026, 1, 31)]
        let c = try #require(Self.detect(dates.map { Self.obs("chirie z", 100000, $0) }, asOf: Self.d(2026, 2, 1)).first)
        #expect(c.nextDate == Self.d(2026, 2, 28))
        #expect(c.anchorDay == 31)
        let up = RecurrenceDetector.upcoming([c], from: Self.d(2026, 2, 1), to: Self.d(2026, 5, 1), calendar: Self.cal)
        #expect(up.map(\.date) == [Self.d(2026, 2, 28), Self.d(2026, 3, 31), Self.d(2026, 4, 30)])
    }

    @Test func leapFebruary() throws {
        let dates = [Self.d(2023, 10, 31), Self.d(2023, 11, 30), Self.d(2023, 12, 31), Self.d(2024, 1, 31)]
        let c = try #require(Self.detect(dates.map { Self.obs("leap", 500, $0) }, asOf: Self.d(2024, 2, 1)).first)
        #expect(c.nextDate == Self.d(2024, 2, 29))
    }

    @Test func upcomingOverOneMonth() {
        let monthly = RecurrenceCandidate(merchantKey: "b", merchantName: nil, cadence: .monthly,
            typicalAmount: Money(minorUnits: 5000), amountVaries: false, lastDate: Self.d(2026, 2, 12),
            nextDate: Self.d(2026, 3, 12), occurrences: 4, confidence: 1)
        let weekly = RecurrenceCandidate(merchantKey: "a", merchantName: nil, cadence: .weekly,
            typicalAmount: Money(minorUnits: 1000), amountVaries: false, lastDate: Self.d(2026, 2, 26),
            nextDate: Self.d(2026, 3, 5), occurrences: 5, confidence: 1)
        let up = RecurrenceDetector.upcoming([monthly, weekly], from: Self.d(2026, 3, 1), to: Self.d(2026, 4, 1), calendar: Self.cal)
        #expect(up.map(\.date) == [Self.d(2026, 3, 5), Self.d(2026, 3, 12), Self.d(2026, 3, 12), Self.d(2026, 3, 19), Self.d(2026, 3, 26)].sorted())
        #expect(up.count == 5)
        #expect(up[1].merchantKey == "a" && up[2].merchantKey == "b")
        #expect(RecurrenceDetector.upcoming([weekly], from: Self.d(2026, 4, 1), to: Self.d(2026, 3, 1), calendar: Self.cal).isEmpty)
    }

    @Test func combinedMonthlyCost() {
        func cand(_ cadence: Cadence, _ minor: Int64, currency: Currency = .ron) -> RecurrenceCandidate {
            RecurrenceCandidate(merchantKey: cadence.rawValue, merchantName: nil, cadence: cadence,
                typicalAmount: Money(minorUnits: minor, currency: currency), amountVaries: false,
                lastDate: Self.d(2026, 1, 1), nextDate: Self.d(2026, 2, 1), occurrences: 4, confidence: 1)
        }
        let all = [cand(.monthly, 5000), cand(.quarterly, 3000), cand(.yearly, 12000), cand(.weekly, 1000), cand(.biweekly, 2400)]
        // 5000 + 1000 + 1000 + 4333.33 + 5200 = 16533.33
        #expect(RecurrenceDetector.monthlyCost(all) == Money(minorUnits: 16533))
        #expect(RecurrenceDetector.monthlyCost([]) == .zero)
        #expect(RecurrenceDetector.monthlyCost(all + [cand(.monthly, 999, currency: .eur)]).minorUnits == 16533)
    }

    @Test func otherCurrencyIgnored() throws {
        var o = (1...4).map { Self.obs("mix", 2000, Self.d(2026, $0, 8)) }
        o += (1...4).map { Self.obs("doar eur", 2000, Self.d(2026, $0, 8), currency: .eur) }
        let r = Self.detect(o, asOf: Self.d(2026, 4, 12))
        #expect(r.map(\.merchantKey) == ["mix"])
        let eur = RecurrenceDetector.detect(o, asOf: Self.d(2026, 4, 12), calendar: Self.cal, currency: .eur)
        #expect(eur.map(\.merchantKey) == ["doar eur"])
        #expect(eur[0].typicalAmount.currency == .eur)
    }

    @Test func sameDayDuplicatesCollapse() throws {
        var o = (1...3).map { Self.obs("dup", 1000, Self.d(2026, $0, 10)) }
        o.append(Self.obs("dup", 500, Self.d(2026, 3, 10)))
        let c = try #require(Self.detect(o, asOf: Self.d(2026, 3, 15)).first)
        #expect(c.occurrences == 3)
        #expect(c.typicalAmount.minorUnits == 1000)
        // Doar două zile distincte (cu duplicate) nu ajung la 3 apariții.
        let two = [Self.obs("d2", 100, Self.d(2026, 1, 1)), Self.obs("d2", 100, Self.d(2026, 1, 1)),
                   Self.obs("d2", 100, Self.d(2026, 2, 1))]
        #expect(Self.detect(two, asOf: Self.d(2026, 2, 5)).isEmpty)
    }

    @Test func nonPositiveAmountsIgnored() {
        let o = (1...4).map { Self.obs("ramburs", -1000, Self.d(2026, $0, 10)) }
        #expect(Self.detect(o, asOf: Self.d(2026, 4, 12)).isEmpty)
    }

    @Test func deterministicOrder() {
        var o: [RecurrenceObservation] = []
        for (key, day) in [("zeta", 20), ("alfa", 20), ("mid", 5)] {
            o += (1...4).map { Self.obs(key, 1000, Self.d(2026, $0, day)) }
        }
        let r1 = Self.detect(o, asOf: Self.d(2026, 4, 25))
        let r2 = Self.detect(o.reversed(), asOf: Self.d(2026, 4, 25))
        #expect(r1.map(\.merchantKey) == ["mid", "alfa", "zeta"])
        #expect(r1 == r2)
    }

    @Test func advanceHelper() {
        let cal = Self.cal
        let feb = RecurrenceDetector.advance(Self.d(2026, 1, 31), cadence: .monthly, steps: 1, calendar: cal)
        #expect(feb == Self.d(2026, 2, 28))
        let mar = RecurrenceDetector.advance(feb, cadence: .monthly, steps: 1, calendar: cal)
        #expect(mar == Self.d(2026, 3, 31))
        #expect(RecurrenceDetector.advance(Self.d(2026, 1, 15), cadence: .monthly, steps: 1, calendar: cal) == Self.d(2026, 2, 15))
        #expect(RecurrenceDetector.advance(Self.d(2026, 1, 15), cadence: .quarterly, steps: 2, calendar: cal) == Self.d(2026, 7, 15))
        #expect(RecurrenceDetector.advance(Self.d(2026, 2, 28), cadence: .monthly, steps: 1, calendar: cal, anchorDay: 28) == Self.d(2026, 3, 28))
        #expect(RecurrenceDetector.advance(Self.d(2026, 3, 2), cadence: .weekly, steps: 3, calendar: cal) == Self.d(2026, 3, 23))
        #expect(RecurrenceDetector.advance(Self.d(2026, 3, 2), cadence: .biweekly, steps: 1, calendar: cal) == Self.d(2026, 3, 16))
        #expect(RecurrenceDetector.advance(Self.d(2024, 2, 29), cadence: .yearly, steps: 1, calendar: cal) == Self.d(2025, 2, 28))
        #expect(RecurrenceDetector.advance(Self.d(2026, 3, 2), cadence: .weekly, steps: 0, calendar: cal) == Self.d(2026, 3, 2))
    }

    @Test func upcomingIDIncludesCadence() {
        let a = UpcomingPayment(merchantKey: "k", merchantName: nil, cadence: .weekly, date: Self.d(2026, 3, 1), amount: .zero)
        let b = UpcomingPayment(merchantKey: "k", merchantName: nil, cadence: .monthly, date: Self.d(2026, 3, 1), amount: .zero)
        #expect(a.id != b.id)
    }
}
