import Foundation
import Testing
@testable import BudgetCore

@Suite("MerchantNormalizer")
struct MerchantNormalizerTests {
    @Test(arguments: [
        ("LIDL DISCOUNT SRL 0123 BUCURESTI", "lidl discount"),
        ("KAUFLAND 2344", "kaufland"),
        ("SumUp *Cafeneaua Mea", "cafeneaua mea"),
        ("PAYPAL *NETFLIX.COM", "netflix"),
        ("Mega Image 0456", "mega image"),
        ("OMV PETROM 1234", "omv petrom"),
        ("Glovo*Order", "glovo order"),
        ("UBER *TRIP", "uber trip"),
        ("Șapte Ţară Îngheţată S.R.L. Cluj-Napoca", "sapte tara inghetata"),
        ("Farmacia Dona S.A. IASI", "farmacia dona"),
        ("ZETTLE_*Frizerie Ăla", "frizerie ala"),
        ("  eMAG.ro   ", "emag"),
        ("", ""),
    ])
    func normalizes(raw: String, expected: String) {
        #expect(MerchantNormalizer.normalize(raw) == expected)
    }

    @Test func idempotent() {
        let once = MerchantNormalizer.normalize("LIDL DISCOUNT SRL 0123 BUCURESTI")
        #expect(MerchantNormalizer.normalize(once) == once)
    }

    @Test(arguments: [("LIDL DISCOUNT SRL 0123", "Lidl Discount"), ("mega image 0456", "Mega Image"), ("", "")])
    func displayName(raw: String, expected: String) {
        #expect(MerchantNormalizer.displayName(raw) == expected)
    }

    @Test func matchesAliasesAndPrefix() {
        let known = [
            MerchantAlias(canonicalName: "Lidl", aliases: []),
            MerchantAlias(canonicalName: "Lidl Plus", aliases: ["lidl-plus app"]),
            MerchantAlias(canonicalName: "Kaufland", aliases: ["KAUFLAND ROMANIA SCS"]),
        ]
        #expect(MerchantNormalizer.match("LIDL DISCOUNT SRL 0123 BUCURESTI", in: known)?.canonicalName == "Lidl")
        #expect(MerchantNormalizer.match("LIDL PLUS 22", in: known)?.canonicalName == "Lidl Plus")
        #expect(MerchantNormalizer.match("KAUFLAND 2344", in: known)?.canonicalName == "Kaufland")
        #expect(MerchantNormalizer.match("Lidlx 1", in: known) == nil)
        #expect(MerchantNormalizer.match("", in: known) == nil)
        #expect(MerchantNormalizer.match("Penny", in: known) == nil)
    }

    @Test func matchIsDeterministic() {
        let a = MerchantAlias(canonicalName: "B", aliases: ["shop"])
        let b = MerchantAlias(canonicalName: "A", aliases: ["shop"])
        #expect(MerchantNormalizer.match("Shop 12", in: [a, b])?.canonicalName == "A")
        #expect(MerchantNormalizer.match("Shop 12", in: [b, a])?.canonicalName == "A")
    }
}
