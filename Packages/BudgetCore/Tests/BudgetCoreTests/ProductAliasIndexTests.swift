import Testing
import Foundation
@testable import BudgetCore

private typealias Index = ProductAliasIndex<UUID>
private typealias Entry = ProductAliasIndex<UUID>.Entry

private func uid(_ n: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))!
}

@Suite struct ProductAliasIndexTests {
    @Test func resolvesByOwnKey() {
        let index = Index([Entry(id: uid(1), canonicalName: "Lapte", variant: "Brand Test 1L")])
        #expect(index.resolve(rawName: "LAPTE BRAND TEST 1L") == uid(1))
        #expect(index.resolve(rawName: "lapte 1 l brand test") == uid(1))
        #expect(index.resolve(rawName: "PAINE ALBA") == nil)
    }

    @Test func resolvesByAlias() {
        let index = Index([Entry(id: uid(1), canonicalName: "Lapte", variant: "Nou 1L", aliases: ["Lapte Brand Test 1L"])])
        #expect(index.resolve(rawName: "LAPTE BRAND TEST 1L") == uid(1))
        #expect(index.resolve(rawName: "LAPTE NOU 1L") == uid(1))
    }

    @Test func ownKeyBeatsAliasOfAnotherProduct() {
        let index = Index([
            Entry(id: uid(1), canonicalName: "Lapte", variant: "Alfa 1L", aliases: ["Lapte Beta 1L"]),
            Entry(id: uid(2), canonicalName: "Lapte", variant: "Beta 1L"),
        ])
        #expect(index.resolve(rawName: "LAPTE BETA 1L") == uid(2))
        #expect(index.owner(ofKey: ProductNormalizer.normalize("Lapte Alfa 1L").key) == uid(1))
    }

    @Test func duplicateKeysPickSmallestIdRegardlessOfOrder() {
        let a = Entry(id: uid(7), canonicalName: "Lapte", variant: "Alfa 1L")
        let b = Entry(id: uid(3), canonicalName: "LAPTE", variant: "alfa 1l")
        #expect(Index([a, b]).resolve(rawName: "Lapte Alfa 1L") == uid(3))
        #expect(Index([b, a]).resolve(rawName: "Lapte Alfa 1L") == uid(3))
        let c = Entry(id: uid(9), canonicalName: "Pâine", variant: nil, aliases: ["Lapte Alfa 1L"])
        let d = Entry(id: uid(4), canonicalName: "Unt", variant: nil, aliases: ["Lapte Alfa 1L"])
        #expect(Index([c, d]).resolve(rawName: "Lapte Alfa 1L") == uid(4))
    }

    @Test func addedEntryIsResolvable() {
        var index = Index([])
        index.add(Entry(id: uid(5), canonicalName: "Iaurt", variant: "Demo 125G"))
        #expect(index.resolve(rawName: "IAURT DEMO 125G") == uid(5))
    }

    @Test func diacriticsAndRomanianNames() {
        let index = Index([Entry(id: uid(1), canonicalName: "Brânză", variant: "Telemea Test 200G")])
        #expect(index.resolve(rawName: "BRANZA TELEMEA TEST 200 G") == uid(1))
    }

    @Test func normalizeIsIdempotentOnTitle() {
        for raw in ["LAPTE BRAND TEST 1.5% 1L", "PAINE ALBA 500G", "Șampon Demo 400ML", "MAGAZIN TEST A 2341"] {
            let n = ProductNormalizer.normalize(raw)
            let title = Index.title(canonicalName: n.canonicalName, variant: n.variant)
            #expect(ProductNormalizer.normalize(title).key == n.key)
        }
    }

    @Test func mergedAliasesDedupAndExcludeOwnKey() {
        let target = Entry(id: uid(1), canonicalName: "Lapte", variant: "Alfa 1L", aliases: ["Lapte Beta 1L"])
        let s1 = Entry(id: uid(2), canonicalName: "Lapte", variant: "Beta 1L", aliases: ["Lapte Gama 1L"])
        let s2 = Entry(id: uid(3), canonicalName: "LAPTE", variant: "alfa 1l", aliases: ["Lapte Delta 1L"])
        let merged = Index.mergedAliases(target: target, sources: [s1, s2])
        let keys = merged.map(Index.key(forTitle:))
        #expect(Set(keys).count == keys.count)
        #expect(!keys.contains(target.key))
        #expect(merged.count == 3)
        #expect(merged == Index.mergedAliases(target: target, sources: [s2, s1]))
        #expect(merged == keys.enumerated().sorted { $0.element < $1.element }.map { merged[$0.offset] })
    }

    @Test func renameAddsOldTitleAsAlias() {
        let old = Entry(id: uid(1), canonicalName: "Lapte", variant: "Alfa 1L", aliases: ["Lapte Zeta 1L"])
        let result = Index.renamedAliases(old: old, newCanonical: "Lapte", newVariant: "Beta 1L")
        #expect(result == ["Lapte Alfa 1L", "Lapte Zeta 1L"])
    }

    @Test func renameWithSameKeyAddsNothing() {
        let old = Entry(id: uid(1), canonicalName: "Lapte", variant: "Alfa 1L")
        #expect(Index.renamedAliases(old: old, newCanonical: "LAPTE", newVariant: "alfa 1l").isEmpty)
    }

    @Test func renameBackRemovesAliasMatchingNewName() {
        let old = Entry(id: uid(1), canonicalName: "Lapte", variant: "Beta 1L", aliases: ["Lapte Alfa 1L"])
        let result = Index.renamedAliases(old: old, newCanonical: "Lapte", newVariant: "Alfa 1L")
        #expect(result == ["Lapte Beta 1L"])
    }

    @Test func scanAfterRenameDoesNotDuplicate() {
        let old = Entry(id: uid(1), canonicalName: "Lapte", variant: "Alfa 1L")
        let aliases = Index.renamedAliases(old: old, newCanonical: "Lapte", newVariant: "Beta 1L")
        let renamed = Entry(id: uid(1), canonicalName: "Lapte", variant: "Beta 1L", aliases: aliases)
        let index = Index([renamed])
        #expect(index.resolve(rawName: "LAPTE ALFA 1L") == uid(1))
        #expect(index.resolve(rawName: "LAPTE BETA 1L") == uid(1))
    }

    @Test func emptyKeysAreIgnored() {
        let index = Index([
            Entry(id: uid(1), canonicalName: "***", variant: nil, aliases: ["###", "Lapte Alfa 1L"]),
        ])
        #expect(index.resolve(rawName: "") == nil)
        #expect(index.resolve(rawName: "***") == nil)
        #expect(index.owner(ofKey: "") == nil)
        #expect(index.resolve(rawName: "Lapte Alfa 1L") == uid(1))
        let target = Entry(id: uid(2), canonicalName: "Pâine", variant: nil)
        let src = Entry(id: uid(3), canonicalName: "***", variant: nil, aliases: ["", "Pâine Neagră"])
        #expect(Index.mergedAliases(target: target, sources: [src]) == ["Pâine Neagră"])
        let old = Entry(id: uid(4), canonicalName: "---", variant: nil)
        #expect(Index.renamedAliases(old: old, newCanonical: "Unt", newVariant: nil).isEmpty)
    }
}
