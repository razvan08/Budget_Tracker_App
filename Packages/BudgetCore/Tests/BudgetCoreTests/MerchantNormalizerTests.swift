// fixtures: mărci reale permise — testează recunoașterea lanțurilor reale (euristică/normalizare comercianți)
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
        ("Farmacia Exemplu S.A. IASI", "farmacia exemplu"),
        ("SC Exemplu Market SRL", "exemplu market"),
        ("Banca Exemplu SA", "banca exemplu"),
        ("S&A Group", "s a group"),
        ("MCDONALD’S 123", "mcdonalds"),
        ("Domino's Pizza", "dominos pizza"),
        ("3M", "3m"),
        ("O2 0123", "o2 0123"),
        ("ZETTLE_*Frizerie Ăla", "frizerie ala"),
        ("  eMAG.ro   ", "emag"),
        ("", ""),
    ])
    func normalizes(raw: String, expected: String) {
        #expect(MerchantNormalizer.normalize(raw) == expected)
    }

    @Test func apostropheVariantsShareKey() {
        let keys = ["McDonald's", "McDonalds", "MCDONALD’S 123", "McDonald`s"].map(MerchantNormalizer.normalize)
        #expect(Set(keys) == ["mcdonalds"])
        #expect(MerchantNormalizer.normalize("Domino's") == "dominos")
    }

    @Test func legalSequencesOnlyAtEnd() {
        #expect(MerchantNormalizer.normalize("S&A Group") != "group")
        #expect(MerchantNormalizer.normalize("Sa Mi Place") == "sa mi place")
    }

    @Test(arguments: ["3M", "O2", "7 Eleven 12"])
    func digitOnlyTokensKept(raw: String) {
        #expect(!MerchantNormalizer.normalize(raw).isEmpty)
        #expect(!MerchantNormalizer.displayName(raw).isEmpty)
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
