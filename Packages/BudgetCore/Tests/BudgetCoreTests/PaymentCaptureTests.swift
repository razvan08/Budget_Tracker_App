// fixtures: mărci reale permise — testează recunoașterea lanțurilor reale (euristică/normalizare comercianți)
import Foundation
import Testing
@testable import BudgetCore

@Suite("PaymentCapture")
struct PaymentCaptureTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let groceries = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    let fuel = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!
    let none = RulesEngine(rules: [])

    var known: [KnownMerchant] {
        [KnownMerchant(canonicalName: "Lidl", aliases: ["LIDL DISCOUNT SRL"], defaultCategoryID: groceries),
         KnownMerchant(canonicalName: "Kaufland")]
    }

    func run(_ amount: String, _ merchant: String? = "Lidl", card: String? = nil,
             known: [KnownMerchant]? = nil, rules: RulesEngine? = nil,
             recent: [DedupCandidate] = []) -> CaptureOutcome {
        PaymentCapture.evaluate(amountText: amount, merchantText: merchant, card: card, now: now,
                                knownMerchants: known ?? self.known, rules: rules ?? none, recent: recent)
    }

    func payment(_ o: CaptureOutcome) -> CapturedPayment? {
        if case .log(let p) = o { return p }
        return nil
    }

    @Test(arguments: [
        ("45,99 RON", Int64(4599), Currency.ron), ("RON 45.99", 4599, .ron), ("45.99 lei", 4599, .ron),
        ("€12.50", 1250, .eur), ("12,50 €", 1250, .eur), ("1.234,56 RON", 123456, .ron),
        ("45,99\u{00A0}RON", 4599, .ron), ("  45,99   RON ", 4599, .ron),
    ])
    func amountFormats(text: String, minor: Int64, currency: Currency) {
        let p = payment(run(text))
        #expect(p?.amount == Money(minorUnits: minor, currency: currency))
        #expect(p?.rawAmountText == text.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespaces))
    }

    @Test func unparsableOrNonPositiveAmountIsPendingNoDedup() {
        let dup = DedupCandidate(id: UUID(), amount: Money(minorUnits: 0), merchantKey: "lidl", date: now, source: .manual)
        for text in ["", "   ", "abc", "0", "0,00 RON", "😀", String(repeating: "9", count: 60)] {
            let p = payment(run(text, recent: [dup]))
            #expect(p != nil)
            #expect(p?.amount == nil)
            #expect(p?.status == .pending)
        }
    }

    @Test func negativeAmountIsPending() {
        let p = payment(run("-45,99 RON"))
        #expect(p?.amount == nil)
        #expect(p?.status == .pending)
        #expect(p?.rawAmountText == "-45,99 RON")
    }

    @Test func emptyMerchant() {
        for m in [nil, "", "   "] {
            let p = payment(run("10 RON", m))
            #expect(p?.merchantName == nil)
            #expect(p?.merchantKey == nil)
            #expect(p?.rawMerchant == nil)
            #expect(p?.status == .pending)
            #expect(p?.isKnownMerchant == false)
        }
    }

    @Test func cardLabelTrimmedOrNil() {
        #expect(payment(run("10", card: nil))?.cardLabel == nil)
        #expect(payment(run("10", card: "  \n "))?.cardLabel == nil)
        #expect(payment(run("10", card: " Visa 1234 "))?.cardLabel == "Visa 1234")
    }

    @Test func knownMerchantByAliasWithDefaultCategory() {
        let p = payment(run("45,99 RON", "LIDL DISCOUNT SRL 0123 BUCURESTI"))
        #expect(p?.merchantName == "Lidl")
        #expect(p?.merchantKey == "lidl")
        #expect(p?.isKnownMerchant == true)
        #expect(p?.categoryID == groceries)
        #expect(p?.categorySource == .merchantDefault)
        #expect(p?.status == .confirmed)
    }

    @Test func unknownMerchantUsesDisplayName() {
        let p = payment(run("10", "MEGA IMAGE 77 CLUJ NAPOCA"))
        #expect(p?.merchantName == "Mega Image")
        #expect(p?.isKnownMerchant == false)
        #expect(p?.categoryID == nil)
        #expect(p?.categorySource == CategorySource.none)
        #expect(p?.status == .pending)
    }

    @Test func ruleBeatsMerchantDefault() {
        let rule = CategorizationRule(pattern: "lidl", kind: .contains, categoryID: fuel)
        let p = payment(run("45,99 RON", "Lidl", rules: RulesEngine(rules: [rule])))
        #expect(p?.categoryID == fuel)
        #expect(p?.categorySource == .rule(rule.id))
        #expect(p?.status == .confirmed)
    }

    @Test func ruleAppliesToUnknownMerchant() {
        let rule = CategorizationRule(pattern: "kaufland", kind: .prefix, categoryID: groceries)
        let p = payment(run("10", "KAUFLAND 2341", known: [], rules: RulesEngine(rules: [rule])))
        #expect(p?.merchantName == "Kaufland")
        #expect(p?.status == .confirmed)
    }

    @Test func duplicateWithinWindow() {
        let id = UUID()
        let existing = DedupCandidate(id: id, amount: Money(minorUnits: 4599), merchantKey: "lidl",
                                      date: now.addingTimeInterval(-540), source: .manual)
        #expect(run("45,99 RON", "Lidl", recent: [existing]) == .duplicate(of: id))
    }

    @Test func notDuplicateOutsideWindow() {
        let existing = DedupCandidate(id: UUID(), amount: Money(minorUnits: 4599), merchantKey: "lidl",
                                      date: now.addingTimeInterval(-601), source: .manual)
        #expect(payment(run("45,99 RON", "Lidl", recent: [existing])) != nil)
    }

    @Test func neverCrashesOnWeirdInput() {
        let long = String(repeating: "x", count: 100_000)
        for m in [long, "😀😀", "   ", "\u{0}"] as [String?] {
            _ = run(long, m, card: long)
            _ = run("😀", m, card: "😀")
        }
    }
}
