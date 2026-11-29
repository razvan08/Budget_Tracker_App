import Foundation
import Testing
@testable import BudgetCore

@Suite("ProductNormalizer")
struct ProductNormalizerTests {
    struct Case: Sendable {
        let raw: String
        let canonical: String
        let variant: String?
    }

    static let cases: [Case] = [
        Case(raw: "LAPTE BRAND A 1.5% 1L", canonical: "Lapte", variant: "Brand A 1,5% 1L"),
        Case(raw: "PAINE ALBA BRAND B 500G", canonical: "Pâine", variant: "Alba Brand B 500G"),
        Case(raw: "IAU GRECESC 2% 4X125G", canonical: "Iaurt", variant: "Grecesc 2% 4x125G"),
        Case(raw: "APA PLATA 6X0.5L", canonical: "Apă", variant: "Plata 6x0,5L"),
        Case(raw: "BRANZA TELEMEA BRAND C 0,5 KG", canonical: "Brânză", variant: "Telemea Brand C 0,5KG"),
        Case(raw: "CAS. AFUMAT BRAND B 300G", canonical: "Cașcaval", variant: "Afumat Brand B 300G"),
        Case(raw: "OUA M 10BUC", canonical: "Ouă", variant: "M 10BUC"),
        Case(raw: "BANANE", canonical: "Banane", variant: nil),
        Case(raw: "ZAHAR BRAND B 1KG", canonical: "Zahăr", variant: "Brand B 1KG"),
        Case(raw: "ULEI FLOARE SOARELUI BRAND A 1L", canonical: "Ulei", variant: "Floare Soarelui Brand A 1L"),
        Case(raw: "HARTIE IGIENICA 3 STRATURI 8BUC", canonical: "Hârtie igienică", variant: "3 Straturi 8BUC"),
        Case(raw: "DET. RUFE BRAND A 2.5L", canonical: "Detergent", variant: "Rufe Brand A 2,5L"),
        Case(raw: "CARTOFI ALBI 2KG", canonical: "Cartofi", variant: "Albi 2KG"),
        Case(raw: "SMANTANA 20% 400G", canonical: "Smântână", variant: "20% 400G"),
        Case(raw: "XYZZY BISCUITI 200G", canonical: "Xyzzy", variant: "Biscuiti 200G"),
        Case(raw: "LAP BRAND A 3.5% 1L", canonical: "Lapte", variant: "Brand A 3,5% 1L"),
        Case(raw: "CAFEA MACINATA BRAND B 250G", canonical: "Cafea", variant: "Macinata Brand B 250G"),
        Case(raw: "SUC PORTOCALE 2L", canonical: "Suc", variant: "Portocale 2L"),
        Case(raw: "ROSII BRAND D 500 G", canonical: "Roșii", variant: "Brand D 500G"),
        Case(raw: "VIN ROSU BRAND B 0.75L", canonical: "Vin", variant: "Rosu Brand B 0,75L"),
        Case(raw: "PUI PIEPT 1.0KG", canonical: "Pui", variant: "Piept 1KG"),
        Case(raw: "BRAND C LAPTE 1L", canonical: "Lapte", variant: "Brand C 1L"),
    ]

    @Test(arguments: cases)
    func normalizes(_ c: Case) {
        let result = ProductNormalizer.normalize(c.raw)
        #expect(result.canonicalName == c.canonical)
        #expect(result.variant == c.variant)
    }

    /// Protejează formatul cheii (vezi `ProductNormalizer.keyVersion`).
    static let golden: [(raw: String, key: String)] = [
        ("LAPTE BRAND A 1.5% 1L", "lapte 1,5% 1000ml a brand"),
        ("lapte  brand a 1,5%  1 l", "lapte 1,5% 1000ml a brand"),
        ("PÂINE ALBĂ BRAND B 500G", "paine 500g alba b brand"),
        ("IAU GRECESC 2% 4X125G", "iaurt 2% 4x125g grecesc"),
        ("APA PLATA 6X0.5L", "apa 6x500ml plata"),
        ("BRANZA TELEMEA BRAND C 0,5 KG", "branza 500g brand c telemea"),
        ("CAS. AFUMAT BRAND B 300G", "cascaval 300g afumat b brand"),
        ("OUA M 10BUC", "oua 10buc m"),
        ("BANANE", "banane"),
        ("HARTIE IGIENICA 3 STRATURI 8BUC", "hartie igienica 3 8buc straturi"),
        ("DET ROSU", "det rosu"),
        ("BRAND A LAPTE 1L", "lapte 1000ml a brand"),
        ("500 ML", "produs 500ml"),
        ("", "produs"),
    ]

    @Test func goldenKeys() {
        for (raw, key) in Self.golden {
            #expect(ProductNormalizer.normalize(raw).key == key, "\(raw)")
        }
    }

    @Test func keyVersionIsOne() {
        #expect(ProductNormalizer.keyVersion == 1)
    }

    @Test func quantityUnitsAreCanonicalizedInKeyButNotInVariant() {
        let a = ProductNormalizer.normalize("LAPTE 1000 ML")
        let b = ProductNormalizer.normalize("LAPTE 1L")
        let c = ProductNormalizer.normalize("LAPTE 1,0L")
        #expect(a.key == b.key)
        #expect(b.key == c.key)
        #expect(a.variant == "1000ML")
        #expect(b.variant == "1L")
        #expect(ProductNormalizer.normalize("ZAHAR 500G").key == ProductNormalizer.normalize("ZAHAR 0,5 KG").key)
        #expect(ProductNormalizer.normalize("APA 6X500ML").key == ProductNormalizer.normalize("APA 6X0.5L").key)
        #expect(ProductNormalizer.normalize("APA 6X0.5L").variant == "6x0,5L")
    }

    @Test func keyIsOrderIndependentAndDeduplicated() {
        let a = ProductNormalizer.normalize("LAPTE BRAND A 1L")
        let b = ProductNormalizer.normalize("BRAND A LAPTE 1L")
        #expect(a.key == b.key)
        #expect(a.canonicalName == "Lapte")
        #expect(b.variant == "Brand A 1L")
        #expect(ProductNormalizer.normalize("LAPTE BRAND BRAND 1L").key == ProductNormalizer.normalize("LAPTE BRAND 1L").key)
    }

    @Test func dictionaryTermFoundAmongFirstThreeTokens() {
        #expect(ProductNormalizer.normalize("BRAND C LAPTE").canonicalName == "Lapte")
        // pe poziția a 4-a nu se mai caută
        #expect(ProductNormalizer.normalize("BRAND C X Y LAPTE").canonicalName == "Brand")
    }

    @Test func keyIsStableAcrossSpacingAndDiacritics() {
        let c = ProductNormalizer.normalize("PAINE ALBA")
        let d = ProductNormalizer.normalize("PÂINE ALBĂ")
        #expect(c.key == d.key)
        #expect(c.key == "paine alba")
    }

    @Test(arguments: ["DET ROSU", "CAS CALDA", "CART ALBI", "BR TELEMEA", "UL 1L", "CAF NEAGRA"])
    func ambiguousAbbreviationsAreNotExpanded(_ raw: String) {
        let canonical = ProductNormalizer.normalize(raw).canonicalName
        #expect(!["Detergent", "Cașcaval", "Cartofi", "Brânză", "Ulei", "Cafea"].contains(canonical))
    }

    @Test(arguments: ["DET. ROSU", "CAS. CALDA", "CART. ALBI", "CAF. NEAGRA"])
    func abbreviationWithDotIsExpanded(_ raw: String) {
        let canonical = ProductNormalizer.normalize(raw).canonicalName
        #expect(["Detergent", "Cașcaval", "Cartofi", "Cafea"].contains(canonical))
    }

    @Test func lenientAbbreviationBeforeDictionaryWordIsNotExpanded() {
        // „LAP” urmat de un cuvânt din dicționar rămâne cuvânt obișnuit
        #expect(ProductNormalizer.normalize("LAP APA").canonicalName == "Apă")
        #expect(ProductNormalizer.normalize("LAP. APA").canonicalName == "Lapte")
    }

    @Test func degenerateInputs() {
        for raw in ["", "   ", "%", "1L", "500 ML", "2%"] {
            let result = ProductNormalizer.normalize(raw)
            #expect(result.canonicalName == "Produs", "\(raw)")
        }
        let onlyQuantity = ProductNormalizer.normalize("1L")
        #expect(onlyQuantity.variant == "1L")
        #expect(onlyQuantity.key == "produs 1000ml")
        #expect(ProductNormalizer.normalize("").variant == nil)
        #expect(ProductNormalizer.normalize("").key == "produs")
    }

    @Test func matchByExactKey() {
        let existing = [
            ProductNormalizer.normalize("PAINE ALBA BRAND B 500G"),
            ProductNormalizer.normalize("LAPTE BRAND A 1.5% 1L"),
        ]
        let found = ProductNormalizer.match(ProductNormalizer.normalize("lapte  brand a 1,5% 1000 ml"), in: existing)
        #expect(found == existing[1])
    }

    @Test func matchBySimilarityAtThreshold() {
        let existing = [ProductNormalizer.normalize("LAPTE MIC BRAND A BIO 1.5% 1L")]  // 6 tokeni
        // 5 din 6 comuni = 0,83
        let near = ProductNormalizer.normalize("LAPTE BRAND A BIO 1.5% 1L")
        #expect(ProductNormalizer.match(near, in: existing) == existing[0])
        // 4 din 6 = 0,67
        let far = ProductNormalizer.normalize("LAPTE BRAND A 1.5% 1L")
        #expect(ProductNormalizer.match(far, in: existing) == nil)
    }

    @Test func matchRequiresSameCanonical() {
        let existing = [ProductNormalizer.normalize("IAURT BRAND A 1L")]
        #expect(ProductNormalizer.match(ProductNormalizer.normalize("LAPTE BRAND A 1L"), in: existing) == nil)
        #expect(ProductNormalizer.match(ProductNormalizer.normalize("LAPTE BRAND A 1L"), in: []) == nil)
    }
}
