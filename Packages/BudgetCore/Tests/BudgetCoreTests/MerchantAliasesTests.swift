// fixtures: mărci reale permise — testează recunoașterea lanțurilor reale (euristică/normalizare comercianți)
import Testing
@testable import BudgetCore

@Suite struct MerchantAliasesTests {
    @Test func mergesAndKeepsOrder() {
        let r = MerchantAliases.merged(canonical: "Lidl", existing: ["LIDL DISCOUNT SRL 0123 BUCURESTI"], adding: ["Kaufland 2341", "Profi"])
        // "lidl discount" ≠ "lidl" după normalizare, deci rămâne
        #expect(r == ["LIDL DISCOUNT SRL 0123 BUCURESTI", "Kaufland 2341", "Profi"])
    }

    @Test func dropsEmptyAndWhitespace() {
        #expect(MerchantAliases.merged(canonical: "Lidl", existing: ["", "  "], adding: ["\n", "Profi"]) == ["Profi"])
    }

    @Test func dropsDuplicatesByNormalization() {
        let r = MerchantAliases.merged(canonical: "Mega Image", existing: ["KAUFLAND 2341"], adding: ["kaufland", "Kaufland SRL", "Șt. Țară"])
        #expect(r == ["KAUFLAND 2341", "Șt. Țară"])
    }

    @Test func dropsAliasEqualToCanonical() {
        #expect(MerchantAliases.merged(canonical: "Lidl", existing: [], adding: ["LIDL 0123", "lidl"]) == [])
    }

    @Test func diacriticsEqualCanonical() {
        #expect(MerchantAliases.merged(canonical: "Cofetăria Ștefan", existing: [], adding: ["COFETARIA STEFAN"]) == [])
    }

    @Test func firstOccurrenceWinsAcrossExistingAndAdding() {
        let r = MerchantAliases.merged(canonical: "X", existing: ["Profi 12"], adding: ["PROFI"])
        #expect(r == ["Profi 12"])
    }

    @Test(arguments: [("Lidl", true), ("", false), ("   ", false), (String(repeating: "a", count: 60), true), (String(repeating: "a", count: 61), false), ("  Lidl  ", true)])
    func validateName(_ name: String, _ expected: Bool) {
        #expect(MerchantAliases.validateName(name) == expected)
    }
}
