import Foundation
import Testing
@testable import BudgetCore

@Suite("ReceiptMatcher")
struct ReceiptMatcherTests {
    static let bucharest = TimeZone(identifier: "Europe/Bucharest")!

    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = bucharest
        return cal
    }

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        let comps = DateComponents(timeZone: bucharest, year: y, month: m, day: d, hour: h, minute: min)
        return calendar.date(from: comps)!
    }

    static func candidate(
        _ n: UInt8, _ minor: Int64, _ date: Date, _ merchant: String? = "MAGAZIN ALFA SRL 0123 BUCURESTI",
        currency: Currency = .ron
    ) -> TransactionCandidate {
        TransactionCandidate(
            id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, n)),
            amount: Money(minorUnits: minor, currency: currency), date: date, merchantName: merchant)
    }

    func match(
        _ candidates: [TransactionCandidate], total: Int64 = 4599, date: Date = ReceiptMatcherTests.date(2026, 3, 15),
        merchant: String? = "Magazin Alfa"
    ) -> ReceiptMatch? {
        ReceiptMatcher.match(
            total: Money(minorUnits: total), date: date, merchantName: merchant, candidates: candidates,
            calendar: Self.calendar)
    }

    func best(
        _ candidates: [TransactionCandidate], total: Int64 = 4599, date: Date = ReceiptMatcherTests.date(2026, 3, 15),
        merchant: String? = "Magazin Alfa"
    ) -> TransactionCandidate? {
        ReceiptMatcher.bestMatch(
            total: Money(minorUnits: total), date: date, merchantName: merchant, candidates: candidates,
            calendar: Self.calendar)
    }

    @Test func noCandidates() {
        #expect(best([]) == nil)
    }

    @Test func exactMatch() {
        let c = Self.candidate(1, 4599, Self.date(2026, 3, 15))
        #expect(best([c]) == c)
    }

    @Test func dayWindowAcrossMonthBoundary() {
        let receiptDate = Self.date(2026, 3, 31, 23, 30)
        let nextDay = Self.candidate(1, 4599, Self.date(2026, 4, 1, 0, 10))
        let twoDays = Self.candidate(2, 4599, Self.date(2026, 4, 2, 10))
        #expect(best([nextDay], date: receiptDate) == nextDay)
        #expect(best([twoDays], date: receiptDate) == nil)
        let prev = Self.candidate(3, 4599, Self.date(2026, 3, 30, 8))
        #expect(best([prev], date: receiptDate) == prev)
    }

    @Test func injectedTimeZoneDecidesTheDay() {
        let a = Self.date(2026, 4, 1, 0, 30)  // 31 mar 21:30 UTC
        let b = Self.date(2026, 4, 2, 3, 30)  // 2 apr 00:30 UTC
        let c = Self.candidate(1, 4599, b)
        #expect(best([c], date: a) == c)  // București: 1 apr vs 2 apr
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let result = ReceiptMatcher.bestMatch(
            total: Money(minorUnits: 4599), date: a, merchantName: "Magazin Alfa", candidates: [c], calendar: utc)
        #expect(result == nil)  // UTC: 31 mar vs 2 apr
    }

    @Test func toleranceExactlyAtLimit() {
        // total 100,00 → limita 2,00
        let atLimit = Self.candidate(1, 10200, Self.date(2026, 3, 15))
        let below = Self.candidate(2, 9800, Self.date(2026, 3, 15))
        let over = Self.candidate(3, 10201, Self.date(2026, 3, 15))
        let under = Self.candidate(4, 9799, Self.date(2026, 3, 15))
        #expect(best([atLimit], total: 10000) == atLimit)
        #expect(best([below], total: 10000) == below)
        #expect(best([over], total: 10000) == nil)
        #expect(best([under], total: 10000) == nil)
    }

    @Test func differentMerchantExcludedEqualPreferred() {
        let other = Self.candidate(1, 4599, Self.date(2026, 3, 15), "LANT BETA 2341")
        let same = Self.candidate(2, 4560, Self.date(2026, 3, 14), "MAGAZIN ALFA SRL 0123 BUCURESTI")
        #expect(best([other]) == nil)
        #expect(best([other, same]) == same)
    }

    @Test func equalMerchantBeatsCompatibleAndUnknown() {
        let unknown = Self.candidate(1, 4599, Self.date(2026, 3, 15), nil)
        let compatible = Self.candidate(2, 4599, Self.date(2026, 3, 15), "Magazin Alfa Express")
        let equal = Self.candidate(3, 4580, Self.date(2026, 3, 14), "MAGAZIN ALFA 0456")
        #expect(match([unknown, compatible])?.candidate.id == compatible.id)
        #expect(match([unknown, compatible])?.confidence == .medium)
        #expect(match([unknown, compatible, equal])?.candidate.id == equal.id)
        #expect(match([unknown, compatible, equal])?.confidence == .high)
        #expect(best([unknown, compatible, equal]) == equal)
    }

    @Test func missingMerchantIsLowConfidenceAndNotAutoLinked() {
        let c = Self.candidate(1, 4599, Self.date(2026, 3, 15), "LANT BETA 2341")
        #expect(match([c], merchant: nil)?.confidence == .low)
        #expect(match([c], merchant: nil)?.candidate == c)
        #expect(best([c], merchant: nil) == nil)
        let unknown = Self.candidate(2, 4599, Self.date(2026, 3, 15), nil)
        #expect(match([unknown])?.confidence == .low)
        #expect(best([unknown]) == nil)
    }

    @Test func compatibleOnlyIsNotAutoLinked() {
        let compatible = Self.candidate(1, 4599, Self.date(2026, 3, 15), "Magazin Alfa Express")
        #expect(match([compatible])?.confidence == .medium)
        #expect(best([compatible]) == nil)
    }

    @Test func shortPrefixIsNotCompatible() {
        let c = Self.candidate(1, 4599, Self.date(2026, 3, 15), "Casa Pizza X")
        #expect(match([c], merchant: "Casa") == nil)
        #expect(match([c], merchant: "Casa Pizza")?.confidence == .medium)
    }

    @Test func differentCurrencyExcluded() {
        let eur = Self.candidate(1, 4599, Self.date(2026, 3, 15), currency: .eur)
        let ron = Self.candidate(2, 4590, Self.date(2026, 3, 15))
        #expect(best([eur]) == nil)
        #expect(best([eur, ron]) == ron)
    }

    @Test func closerAmountWins() {
        let farAmount = Self.candidate(1, 4650, Self.date(2026, 3, 15))
        let nearAmount = Self.candidate(2, 4600, Self.date(2026, 3, 16))
        #expect(best([farAmount, nearAmount]) == nearAmount)
        #expect(best([nearAmount, farAmount]) == nearAmount)
    }

    @Test func sameScoreIsAmbiguous() {
        let a = Self.candidate(1, 4599, Self.date(2026, 3, 15))
        let b = Self.candidate(2, 4599, Self.date(2026, 3, 15))
        #expect(best([b, a]) == nil)
        #expect(best([a, b]) == nil)
        #expect(match([a, b]) == nil)
        // aceeași diferență în sens opus (±1) e tot ambiguu
        let up = Self.candidate(3, 4600, Self.date(2026, 3, 15))
        let down = Self.candidate(4, 4598, Self.date(2026, 3, 15))
        #expect(best([up, down]) == nil)
        // un al treilea, mai bun, rezolvă ambiguitatea
        #expect(best([a, b, up]) == nil)
        let exact = Self.candidate(5, 4599, Self.date(2026, 3, 15))
        #expect(best([up, down, exact]) == exact)
    }

    @Test func zeroTotalMatchesOnlyZero() {
        let zero = Self.candidate(1, 0, Self.date(2026, 3, 15))
        let one = Self.candidate(2, 1, Self.date(2026, 3, 15))
        #expect(best([one], total: 0) == nil)
        #expect(best([one, zero], total: 0) == zero)
    }
}
