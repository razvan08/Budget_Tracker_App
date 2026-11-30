// fixtures: mărci reale permise — testează recunoașterea lanțurilor reale (euristică/normalizare comercianți)
import Foundation
import Testing
@testable import BudgetCore

@Suite("MerchantCategoryHeuristics")
struct MerchantCategoryHeuristicsTests {
    private func id(_ suffix: String) -> UUID { UUID(uuidString: "C0A7E600-0000-4000-8000-" + String(repeating: "0", count: 12 - suffix.count) + suffix)! }

    @Test(arguments: [
        ("LIDL DISCOUNT SRL 0123 BUCURESTI", "101"), ("KAUFLAND 2341", "101"), ("Mega Image 0456", "101"),
        ("Starbucks", "202"), ("5 to go", "202"), ("McDonald's", "204"), ("KFC Baneasa", "204"),
        ("Glovo", "203"), ("BOLT FOOD", "203"), ("BOLT", "303"), ("Uber *trip", "303"), ("Free Now", "303"),
        ("OMV PETROM 123", "301"), ("Rompetrol", "301"), ("Metrorex", "302"), ("CFR Calatori", "802"),
        ("Dr. Max", "501"), ("Catena", "501"), ("eMAG", "602"), ("Altex", "602"),
        ("Dedeman", "603"), ("IKEA", "603"), ("Sephora", "604"), ("dm drogerie markt", "604"),
        ("Netflix.com", "701"), ("Apple.com/bill", "701"), ("Cinema City", "702"), ("iaBilet", "702"),
        ("Booking.com", "801"), ("Wizz Air", "802"), ("Orange Romania", "407"), ("Digi", "407"),
        ("Cărturești", "902"), ("Libris", "902"), ("Zooplus", "001100"),
    ])
    func brands(name: String, suffix: String) {
        let s = MerchantCategoryHeuristics.suggest(merchant: name, amount: nil)
        #expect(s?.categoryID == id(suffix))
        let ambiguous = ["dm drogerie markt", "BOLT", "Digi", "Orange Romania", "CFR Calatori"]
        #expect(s?.confidence == (ambiguous.contains(name) ? 0.85 : 0.9))
        #expect(s?.source == .heuristic)
    }

    @Test(arguments: [
        ("Farmacia Sanatatii", "501"), ("Benzinaria X", "301"), ("Parcare Centru", "304"),
        ("Pizzeria Roma", "201"), ("Cafe Central", "202"), ("Hotel Unirea", "801"),
    ])
    func generics(name: String, suffix: String) {
        let s = MerchantCategoryHeuristics.suggest(merchant: name, amount: nil)
        #expect(s?.categoryID == id(suffix))
        #expect(s?.confidence == 0.6)
    }

    @Test func ambiguousVsClearBrandConfidence() {
        #expect(MerchantCategoryHeuristics.suggest(merchant: "METRO")?.confidence == 0.85)
        #expect(MerchantCategoryHeuristics.suggest(merchant: "LIDL")?.confidence == 0.9)
        #expect(MerchantCategoryHeuristics.suggest(merchant: "BOLT FOOD")?.confidence == 0.9)
    }

    @Test func unknownAndEmpty() {
        #expect(MerchantCategoryHeuristics.suggest(merchant: "Xyzzy Plugh", amount: nil) == nil)
        #expect(MerchantCategoryHeuristics.suggest(merchant: "", amount: nil) == nil)
        #expect(MerchantCategoryHeuristics.suggest(merchant: "   ", amount: nil) == nil)
    }

    @Test func noFalsePositiveOnSubstring() {
        #expect(MerchantCategoryHeuristics.suggest(merchant: "Xomvax SRL", amount: nil) == nil)
        #expect(MerchantCategoryHeuristics.suggest(merchant: "momvx", amount: nil) == nil)
    }

    @Test func longInputDoesNotCrash() {
        let long = String(repeating: "abc ", count: 5000)
        #expect(MerchantCategoryHeuristics.suggest(merchant: long, amount: nil) == nil)
    }

    @Test func catalogMatch() {
        let a = CategoryCatalog.Entry(id: UUID(), name: "Cărți", parentName: "Educație")
        let b = CategoryCatalog.Entry(id: UUID(), name: "Supermarket", parentName: "Alimente")
        #expect(CategoryCatalog.match(name: "carti", in: [b, a]) == a)
        #expect(CategoryCatalog.match(name: " SUPERMARKET ", in: [a, b]) == b)
        #expect(CategoryCatalog.match(name: "Nimic", in: [a, b]) == nil)
        #expect(CategoryCatalog.match(name: "", in: [a, b]) == nil)
    }
}
