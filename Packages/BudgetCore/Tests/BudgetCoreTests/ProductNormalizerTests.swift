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
        Case(raw: "LAPTE ZUZEX 1.5% 1L", canonical: "Lapte", variant: "Zuzex 1,5% 1L"),
        Case(raw: "PAINE ALBA TESTA 500G", canonical: "Pâine", variant: "Alba Testa 500G"),
        Case(raw: "IAU GRECESC 2% 4X125G", canonical: "Iaurt", variant: "Grecesc 2% 4x125G"),
        Case(raw: "APA PLATA 6X0.5L", canonical: "Apă", variant: "Plata 6x0,5L"),
        Case(raw: "BR. TELEMEA MARCA X 0,5 KG", canonical: "Brânză", variant: "Telemea Marca X 0,5KG"),
        Case(raw: "CAS. AFUMAT TESTA 300G", canonical: "Cașcaval", variant: "Afumat Testa 300G"),
        Case(raw: "OUA M 10BUC", canonical: "Ouă", variant: "M 10BUC"),
        Case(raw: "BANANE", canonical: "Banane", variant: nil),
        Case(raw: "ZAHAR TESTA 1KG", canonical: "Zahăr", variant: "Testa 1KG"),
        Case(raw: "ULEI FLOARE SOARELUI ZUZEX 1L", canonical: "Ulei", variant: "Floare Soarelui Zuzex 1L"),
        Case(raw: "HARTIE IGIENICA 3 STRATURI 8BUC", canonical: "Hârtie igienică", variant: "3 Straturi 8BUC"),
        Case(raw: "DETERGENT RUFE ZUZEX 2.5L", canonical: "Detergent", variant: "Rufe Zuzex 2,5L"),
        Case(raw: "CARTOFI ALBI 2KG", canonical: "Cartofi", variant: "Albi 2KG"),
        Case(raw: "SMANTANA 20% 400G", canonical: "Smântână", variant: "20% 400G"),
        Case(raw: "XYZZY BISCUITI 200G", canonical: "Xyzzy", variant: "Biscuiti 200G"),
        Case(raw: "LAP ZUZEX 3.5% 1L", canonical: "Lapte", variant: "Zuzex 3,5% 1L"),
        Case(raw: "CAFEA MACINATA TESTA 250G", canonical: "Cafea", variant: "Macinata Testa 250G"),
        Case(raw: "SUC PORTOCALE 2L", canonical: "Suc", variant: "Portocale 2L"),
        Case(raw: "ROSII CHERRY 500 G", canonical: "Roșii", variant: "Cherry 500G"),
        Case(raw: "VIN ROSU TESTA 0.75L", canonical: "Vin", variant: "Rosu Testa 0,75L"),
        Case(raw: "PUI PIEPT 1.0KG", canonical: "Pui", variant: "Piept 1KG"),
    ]

    @Test(arguments: cases)
    func normalizes(_ c: Case) {
        let result = ProductNormalizer.normalize(c.raw)
        #expect(result.canonicalName == c.canonical)
        #expect(result.variant == c.variant)
    }

    @Test func keyIsStableAcrossSpacingAndDiacritics() {
        let a = ProductNormalizer.normalize("LAPTE ZUZEX 1.5% 1L")
        let b = ProductNormalizer.normalize("lapte   zuzex  1,5%   1 l")
        #expect(a.key == "lapte zuzex 1,5% 1l")
        #expect(a.key == b.key)
        let c = ProductNormalizer.normalize("PAINE ALBA")
        let d = ProductNormalizer.normalize("PÂINE ALBĂ")
        #expect(c.key == d.key)
        #expect(c.key == "paine alba")
    }

    @Test func keyWithoutVariantIsCanonicalOnly() {
        #expect(ProductNormalizer.normalize("BANANE").key == "banane")
    }

    @Test func emptyInput() {
        let result = ProductNormalizer.normalize("   ")
        #expect(result.canonicalName == "")
        #expect(result.variant == nil)
        #expect(result.key == "")
    }

    @Test func matchByExactKey() {
        let existing = [
            ProductNormalizer.normalize("PAINE ALBA TESTA 500G"),
            ProductNormalizer.normalize("LAPTE ZUZEX 1.5% 1L"),
        ]
        let found = ProductNormalizer.match(ProductNormalizer.normalize("lapte  zuzex 1,5% 1 L"), in: existing)
        #expect(found == existing[1])
    }

    @Test func matchBySimilarityAtThreshold() {
        let existing = [NormalizedProduct(canonicalName: "Lapte", variant: "Mic Zuzex Bio 1,5% 1L", key: "lapte mic zuzex bio 1,5% 1l")]
        // 4 din 5 token-uri comune = 0,8
        let near = ProductNormalizer.normalize("LAPTE ZUZEX BIO 1.5% 1L")
        #expect(ProductNormalizer.match(near, in: existing) == existing[0])
        // 3 din 5 = 0,6
        let far = ProductNormalizer.normalize("LAPTE ZUZEX 1.5% 1L")
        #expect(ProductNormalizer.match(far, in: existing) == nil)
    }

    @Test func matchRequiresSameCanonical() {
        let existing = [ProductNormalizer.normalize("IAURT ZUZEX 1L")]
        #expect(ProductNormalizer.match(ProductNormalizer.normalize("LAPTE ZUZEX 1L"), in: existing) == nil)
        #expect(ProductNormalizer.match(ProductNormalizer.normalize("LAPTE ZUZEX 1L"), in: []) == nil)
    }
}
