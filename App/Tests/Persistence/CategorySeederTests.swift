import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@Suite("CategorySeeder")
struct CategorySeederTests {
    private func makeDefaults() -> UserDefaults {
        let suite = "seeder-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    private func makeStack() throws -> (container: ModelContainer, context: ModelContext) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        return (container, ModelContext(container))
    }

    @Test func seedsAllCategoriesWithHierarchy() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let inserted = try CategorySeeder(defaults: makeDefaults()).seedIfNeeded(in: ctx)
        let all = try ctx.fetch(FetchDescriptor<BudgetCategory>())
        #expect(inserted == CategorySeed.flattened.count)
        #expect(all.count == inserted)
        #expect(all.allSatisfy { $0.isSystem })
        let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        for (seed, parentID) in CategorySeed.flattened {
            let stored = try #require(byID[seed.id])
            #expect(stored.name == seed.name)
            #expect(stored.parent?.id == parentID)
        }
    }

    @Test func seedingTwiceIsIdempotent() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let seeder = CategorySeeder(defaults: makeDefaults())
        try seeder.seedIfNeeded(in: ctx)
        let first = try ctx.fetchCount(FetchDescriptor<BudgetCategory>())
        #expect(try seeder.seedIfNeeded(in: ctx) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetCategory>()) == first)
    }

    @Test func idempotentEvenWithoutVersionMarker() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let defaults = makeDefaults()
        try CategorySeeder(defaults: defaults).seedIfNeeded(in: ctx)
        let first = try ctx.fetchCount(FetchDescriptor<BudgetCategory>())
        defaults.removeObject(forKey: CategorySeeder.versionKey)
        #expect(try CategorySeeder(defaults: defaults).seedIfNeeded(in: ctx) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetCategory>()) == first)
    }

    @Test func doesNotOverwriteRenamedCategory() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let defaults = makeDefaults()
        try CategorySeeder(defaults: defaults).seedIfNeeded(in: ctx)
        let target = try #require(CategorySeed.flattened.first).category.id
        let stored = try #require(try ctx.fetch(FetchDescriptor<BudgetCategory>()).first { $0.id == target })
        stored.name = "Redenumită de utilizator"
        try ctx.save()

        defaults.removeObject(forKey: CategorySeeder.versionKey)
        try CategorySeeder(defaults: defaults).seedIfNeeded(in: ctx)
        #expect(stored.name == "Redenumită de utilizator")
    }

    @Test func doesNotReaddDeletedCategory() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let defaults = makeDefaults()
        try CategorySeeder(defaults: defaults).seedIfNeeded(in: ctx)
        let all = try ctx.fetch(FetchDescriptor<BudgetCategory>())
        let victim = try #require(all.first { $0.parent != nil })
        let victimID = victim.id
        ctx.delete(victim)
        try ctx.save()

        // Cu și fără marker de versiune: ID-ul deja semănat nu revine.
        try CategorySeeder(defaults: defaults).seedIfNeeded(in: ctx)
        defaults.removeObject(forKey: CategorySeeder.versionKey)
        try CategorySeeder(defaults: defaults).seedIfNeeded(in: ctx)
        let ids = try ctx.fetch(FetchDescriptor<BudgetCategory>()).map(\.id)
        #expect(!ids.contains(victimID))
        #expect(ids.count == all.count - 1)
    }

    @Test func emptyStoreIgnoresStaleDefaults() throws {
        let defaults = makeDefaults()
        let (c1, ctx1) = try makeStack()
        try CategorySeeder(defaults: defaults).seedIfNeeded(in: ctx1)
        let (c2, fresh) = try makeStack()
        defer { withExtendedLifetime((c1, c2)) {} }
        let inserted = try CategorySeeder(defaults: defaults).seedIfNeeded(in: fresh)
        #expect(inserted == CategorySeed.flattened.count)
    }

    @Test func missingSeededIDsMarkerReaddsNothing() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let defaults = makeDefaults()
        try CategorySeeder(defaults: defaults).seedIfNeeded(in: ctx)
        let all = try ctx.fetch(FetchDescriptor<BudgetCategory>())
        ctx.delete(try #require(all.first { $0.parent != nil }))
        try ctx.save()
        let count = try ctx.fetchCount(FetchDescriptor<BudgetCategory>())

        defaults.removeObject(forKey: CategorySeeder.seededIDsKey)
        defaults.removeObject(forKey: CategorySeeder.versionKey)
        #expect(try CategorySeeder(defaults: defaults).seedIfNeeded(in: ctx) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetCategory>()) == count)
    }

    @Test func newChildOfDeletedParentIsNotCreated() throws {
        let (container, ctx) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let defaults = makeDefaults()
        try CategorySeeder(defaults: defaults).seedIfNeeded(in: ctx)

        // Simulăm un seed nou: copilul nu e „văzut”, iar părintele lui a fost șters de utilizator.
        let flat = CategorySeed.flattened
        let child = try #require(flat.first { $0.parentID != nil })
        let parentID = try #require(child.parentID)
        let all = try ctx.fetch(FetchDescriptor<BudgetCategory>())
        for c in all where c.id == child.category.id || c.id == parentID { ctx.delete(c) }
        try ctx.save()
        let count = try ctx.fetchCount(FetchDescriptor<BudgetCategory>())

        defaults.set(flat.map(\.category.id).filter { $0 != child.category.id }.map(\.uuidString),
                     forKey: CategorySeeder.seededIDsKey)
        defaults.removeObject(forKey: CategorySeeder.versionKey)
        #expect(try CategorySeeder(defaults: defaults).seedIfNeeded(in: ctx) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<BudgetCategory>()) == count)
    }
}
