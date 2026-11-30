// fixtures: mărci reale permise — testează recunoașterea lanțurilor reale (euristică/normalizare comercianți)
import Testing
@testable import BudgetCore

@Suite struct MerchantInitialsTests {
    @Test(arguments: [
        ("Lidl", "L"),
        ("Mega Image", "MI"),
        ("  kaufland  romania srl", "KR"),
        ("KAUFLAND 2341", "K"),
        ("LIDL DISCOUNT SRL 0123 BUCURESTI", "LD"),
        ("7-Eleven", "E"),
        ("Coca-Cola", "CC"),
        ("Ștefan Țăran", "ȘȚ"),
        ("ștefan", "Ș"),
        ("ßtore", "S"),
        ("123 456", "14"),
        ("123", "1"),
        ("", "?"),
        ("   ", "?"),
        ("--- &&", "?"),
    ])
    func cases(name: String, expected: String) {
        #expect(MerchantInitials.initials(for: name) == expected)
    }

    @Test func eachInitialIsOneCharacter() {
        #expect(MerchantInitials.initials(for: "ßa ßb").count == 2)
    }
}
