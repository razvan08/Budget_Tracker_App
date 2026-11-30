// fixtures: mărci reale permise — testează recunoașterea lanțurilor reale (euristică/normalizare comercianți)
import Foundation
import Testing
@testable import BudgetCore

@Suite("RulesEngine")
struct RulesEngineTests {
    let groceries = UUID(), fuel = UUID(), other = UUID()

    func rule(_ p: String, _ k: CategorizationRule.Kind, _ c: UUID, prio: Int = 0,
              min: Money? = nil, max: Money? = nil, id: UUID = UUID()) -> CategorizationRule {
        CategorizationRule(id: id, pattern: p, kind: k, categoryID: c, priority: prio, minAmount: min, maxAmount: max)
    }

    @Test(arguments: [
        ("LIDL DISCOUNT SRL 0123 BUCURESTI", CategorizationRule.Kind.exact, "Lidl Discount"),
        ("KAUFLAND 2344", .prefix, "kauf"),
        ("OMV PETROM 1234", .contains, "petrom"),
        ("Mega Image 0456", .regex, "^mega\\s+image$"),
    ])
    func kindsMatch(merchant: String, kind: CategorizationRule.Kind, pattern: String) {
        let id = UUID()
        let engine = RulesEngine(rules: [rule(pattern, kind, id)])
        #expect(engine.categorize(merchant: merchant, amount: nil)?.categoryID == id)
    }

    @Test func noMatchAndInvalidRegexAndEmptyPattern() {
        let engine = RulesEngine(rules: [rule("([", .regex, other), rule("", .contains, other), rule("zzz", .exact, other)])
        #expect(engine.categorize(merchant: "Kaufland 12", amount: nil) == nil)
    }

    @Test func priorityThenSpecificityThenLength() {
        let low = rule("lidl", .exact, groceries, prio: 0)
        let high = rule("lidl", .contains, fuel, prio: 5)
        #expect(RulesEngine(rules: [low, high]).categorize(merchant: "Lidl 1", amount: nil)?.categoryID == fuel)
        let contains = rule("lid", .contains, fuel), exact = rule("lidl", .exact, groceries)
        #expect(RulesEngine(rules: [contains, exact]).categorize(merchant: "Lidl 1", amount: nil)?.categoryID == groceries)
        let short = rule("om", .contains, fuel), long = rule("omv", .contains, groceries)
        #expect(RulesEngine(rules: [short, long]).categorize(merchant: "OMV 9", amount: nil)?.categoryID == groceries)
    }

    @Test func deterministicByID() {
        let a = rule("shop", .exact, groceries, id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
        let b = rule("shop", .exact, fuel, id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!)
        #expect(RulesEngine(rules: [a, b]).categorize(merchant: "shop", amount: nil)?.rule.id == a.id)
        #expect(RulesEngine(rules: [b, a]).categorize(merchant: "shop", amount: nil)?.rule.id == a.id)
    }

    @Test func amountLimits() {
        let r = rule("lidl", .prefix, groceries, min: Money(minorUnits: 1000), max: Money(minorUnits: 5000))
        let engine = RulesEngine(rules: [r])
        #expect(engine.categorize(merchant: "Lidl", amount: Money(minorUnits: 1000)) != nil)
        #expect(engine.categorize(merchant: "Lidl", amount: Money(minorUnits: 5000)) != nil)
        #expect(engine.categorize(merchant: "Lidl", amount: Money(minorUnits: 999)) == nil)
        #expect(engine.categorize(merchant: "Lidl", amount: Money(minorUnits: 5001)) == nil)
        #expect(engine.categorize(merchant: "Lidl", amount: nil) == nil)
        #expect(engine.categorize(merchant: "Lidl", amount: Money(minorUnits: 2000, currency: .eur)) == nil)
    }

    @Test func fallsThroughToUnlimitedRule() {
        let limited = rule("lidl", .exact, fuel, prio: 5, min: Money(minorUnits: 10_000))
        let plain = rule("lidl", .exact, groceries)
        let engine = RulesEngine(rules: [limited, plain])
        #expect(engine.categorize(merchant: "Lidl", amount: Money(minorUnits: 4599))?.categoryID == groceries)
        #expect(engine.categorize(merchant: "Lidl", amount: Money(minorUnits: 20_000))?.categoryID == fuel)
    }

    @Test func learnedRule() throws {
        let learned = try #require(RulesEngine.learnedRule(merchant: "SumUp *Cafeneaua Mea", categoryID: other))
        #expect(learned.kind == .exact && learned.priority == 0 && learned.pattern == "cafeneaua mea")
        #expect(RulesEngine(rules: [learned]).categorize(merchant: "CAFENEAUA MEA 12", amount: nil)?.categoryID == other)
    }

    @Test func learnedRuleNilForEmptyKey() {
        #expect(RulesEngine.learnedRule(merchant: "", categoryID: other) == nil)
        #expect(RulesEngine.learnedRule(merchant: "  *** ", categoryID: other) == nil)
    }

    @Test func isValidRegexFlag() {
        #expect(rule("([", .regex, other).isValidRegex == false)
        #expect(rule("", .regex, other).isValidRegex == false)
        #expect(rule("^lidl", .regex, other).isValidRegex == true)
        #expect(rule("([", .contains, other).isValidRegex == true)
    }

    @Test func regexRunsOnNormalizedKey() {
        // cheia normalizată e fără diacritice și lowercase
        let engine = RulesEngine(rules: [rule("^frizerie ala$", .regex, other)])
        #expect(engine.categorize(merchant: "ZETTLE_*Frizerie Ăla", amount: nil)?.categoryID == other)
    }

    @Test func codableRoundTrip() throws {
        let r = rule("lidl", .regex, groceries, prio: 2, min: Money(minorUnits: 1))
        let data = try JSONEncoder().encode(r)
        #expect(try JSONDecoder().decode(CategorizationRule.self, from: data) == r)
    }
}
