import Testing
import Foundation
@testable import BudgetCore

@Suite("CategorySeed")
struct CategorySeedTests {
    private var every: [SeedCategory] { CategorySeed.flattened.map(\.category) }

    @Test func versionIsOne() {
        #expect(CategorySeed.version == 1)
    }

    @Test func idsAreUniqueAndFollowScheme() {
        let ids = every.map(\.id)
        #expect(Set(ids).count == ids.count)
        for id in ids {
            #expect(id.uuidString.hasPrefix("C0A7E600-0000-4000-8000-"))
            #expect(UUID(uuidString: id.uuidString) == id)
        }
    }

    @Test func namesUniquePerLevelAndTrimmed() {
        func check(_ list: [SeedCategory]) {
            let names = list.map(\.name)
            #expect(Set(names).count == names.count)
            for n in names {
                #expect(!n.isEmpty)
                #expect(n == n.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        check(CategorySeed.all)
        for root in CategorySeed.all { check(root.children) }
    }

    @Test func colorsAreValidHex() {
        for c in every {
            let h = Array(c.colorHex)
            #expect(h.count == 7 && h[0] == "#", "culoare invalidă: \(c.name)")
            #expect(h.dropFirst().allSatisfy { $0.isHexDigit && !$0.isLowercase }, "hex invalid: \(c.name)")
            #expect(!c.icon.isEmpty)
        }
    }

    @Test func flattenedStructure() {
        let flat = CategorySeed.flattened
        let total = CategorySeed.all.reduce(0) { $0 + 1 + $1.children.count }
        #expect(flat.count == total)
        var seen = Set<UUID>()
        for (cat, parentID) in flat {
            if let parentID {
                #expect(seen.contains(parentID), "părinte după copil: \(cat.name)")
                #expect(CategorySeed.category(id: parentID)?.children.contains(where: { $0.id == cat.id }) == true)
            }
            seen.insert(cat.id)
        }
        #expect(flat.filter { $0.parentID == nil }.count == CategorySeed.all.count)
    }

    @Test func sortOrderUniquePerLevelAndRootsOrdered() {
        let rootOrders = CategorySeed.all.map(\.sortOrder)
        #expect(rootOrders == rootOrders.sorted())
        #expect(Set(rootOrders).count == rootOrders.count)
        for root in CategorySeed.all {
            let o = root.children.map(\.sortOrder)
            #expect(Set(o).count == o.count)
        }
    }

    @Test func lookupFindsRootsAndChildren() {
        for (cat, _) in CategorySeed.flattened {
            #expect(CategorySeed.category(id: cat.id) == cat)
        }
        #expect(CategorySeed.category(id: UUID()) == nil)
    }

    @Test func frozenIDs() {
        let first = CategorySeed.all[0]
        #expect(first.name == "Alimente")
        #expect(first.id.uuidString == "C0A7E600-0000-4000-8000-000000000100")
        #expect(first.children[0].name == "Supermarket")
        #expect(first.children[0].id.uuidString == "C0A7E600-0000-4000-8000-000000000101")
    }

    @Test func romanianDiacriticsPresent() {
        let names = Set(every.map(\.name))
        #expect(names.contains("Piață"))
        #expect(names.contains("Locuință"))
        #expect(names.contains("Educație"))
    }
}
