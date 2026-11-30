// fixtures: mărci reale permise — testează recunoașterea lanțurilor reale (euristică/normalizare comercianți)
import Foundation
import Testing
@testable import BudgetCore

@Suite("MerchantSuggester")
struct MerchantSuggesterTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func days(_ n: Double) -> Date { now.addingTimeInterval(-n * 86_400) }
    func c(_ name: String, uses: Int = 1, ago: Double? = 1, aliases: [String] = [], cat: UUID? = nil) -> MerchantCandidate {
        MerchantCandidate(name: name, aliases: aliases, useCount: uses, lastUsed: ago.map(days), defaultCategoryID: cat)
    }
    func names(_ r: [MerchantCandidate]) -> [String] { r.map(\.name) }

    @Test func emptyQueryRanksByFrequencyAndRecency() {
        let list = [c("Rar", uses: 2, ago: 1), c("Frecvent", uses: 50, ago: 2), c("Vechi", uses: 50, ago: 400), c("Nefolosit", uses: 0, ago: nil)]
        #expect(names(MerchantSuggester.suggest(query: "  ", candidates: list, now: now)) == ["Frecvent", "Vechi", "Rar", "Nefolosit"])
    }

    @Test func limitApplied() {
        let list = (0..<10).map { c("M\($0)", uses: $0) }
        #expect(MerchantSuggester.suggest(query: "", candidates: list, now: now, limit: 3).count == 3)
        #expect(MerchantSuggester.suggest(query: "", candidates: list, now: now, limit: 0).isEmpty)
    }

    @Test func matchClassesOrder() {
        let list = [c("Super Kaufland", uses: 100), c("Hipermarket Kauf", uses: 100), c("Kaufland", uses: 1), c("Lidl", uses: 100)]
        // prefix > început de cuvânt; „Hipermarket Kauf" nu conține „kaufland"
        #expect(names(MerchantSuggester.suggest(query: "kauf", candidates: list, now: now)) == ["Kaufland", "Hipermarket Kauf", "Super Kaufland"])
        #expect(names(MerchantSuggester.suggest(query: "land", candidates: list, now: now)) == ["Super Kaufland", "Kaufland"])
    }

    @Test func containsClass() {
        let list = [c("Mega Image"), c("Imagine")]
        #expect(names(MerchantSuggester.suggest(query: "mag", candidates: list, now: now)) == ["Imagine", "Mega Image"])
        #expect(MerchantSuggester.suggest(query: "zzz", candidates: list, now: now).isEmpty)
    }

    @Test func diacriticsInsensitive() {
        let list = [c("Ștefan Market"), c("Altceva")]
        #expect(names(MerchantSuggester.suggest(query: "stefan", candidates: list, now: now)) == ["Ștefan Market"])
        let plain = [c("Stefan Market")]
        #expect(names(MerchantSuggester.suggest(query: "Ștef", candidates: plain, now: now)) == ["Stefan Market"])
    }

    @Test func matchesAliasesAndRawNames() {
        let list = [c("Lidl", aliases: ["LIDL DISCOUNT SRL 0123 BUCURESTI"]), c("Kaufland 2341")]
        #expect(names(MerchantSuggester.suggest(query: "lidl disc", candidates: list, now: now)) == ["Lidl"])
        #expect(names(MerchantSuggester.suggest(query: "KAUFLAND", candidates: list, now: now)) == ["Kaufland 2341"])
    }

    @Test func deterministicOnTies() {
        let a = c("Beta", uses: 3), b = c("Alfa", uses: 3), d = c("Alfa", uses: 3)
        let r1 = MerchantSuggester.suggest(query: "", candidates: [a, b, d], now: now)
        let r2 = MerchantSuggester.suggest(query: "", candidates: [d, a, b], now: now)
        #expect(r1 == r2)
        #expect(names(r1) == ["Alfa", "Alfa", "Beta"])
    }

    @Test func categoryPrefersCandidateDefault() {
        let cand = UUID(), rule = UUID()
        let engine = RulesEngine(rules: [CategorizationRule(pattern: "kaufland", kind: .contains, categoryID: rule)])
        #expect(MerchantSuggester.suggestCategory(merchantName: "Kaufland 2341", candidate: c("Kaufland", cat: cand), rules: engine, amount: Money(minorUnits: 4599)) == cand)
        #expect(MerchantSuggester.suggestCategory(merchantName: "Kaufland 2341", candidate: c("Kaufland"), rules: engine, amount: nil) == rule)
        #expect(MerchantSuggester.suggestCategory(merchantName: "Kaufland 2341", candidate: nil, rules: engine, amount: nil) == rule)
        #expect(MerchantSuggester.suggestCategory(merchantName: "Necunoscut", candidate: nil, rules: engine, amount: nil) == nil)
    }
}
