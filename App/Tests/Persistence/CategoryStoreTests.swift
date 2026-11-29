import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("CategoryStore")
struct CategoryStoreTests {
    private func makeStack() throws -> (container: ModelContainer, context: ModelContext, store: CategoryStore) {
        // makeContainer NU rulează seeder-ul: store-ul pornește gol.
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        return (container, context, CategoryStore(context: context))
    }

    private func insertTransaction(_ ctx: ModelContext, in category: BudgetCategory?, minor: Int64 = 1_000) -> BudgetTransaction {
        let tx = BudgetTransaction(amountMinor: minor)
        ctx.insert(tx)
        tx.category = category
        return tx
    }

    @Test func createSetsFieldsAndAppendsSortOrder() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let a = try store.create(name: "  Alimente Test  ", icon: "cart", colorHex: "#112233", parentID: nil)
        let b = try store.create(name: "Transport Test", icon: "car", colorHex: "#445566", parentID: nil)
        let child = try store.create(name: "Fructe Test", icon: "leaf", colorHex: "#778899", parentID: a.id)
        #expect(a.name == "Alimente Test")
        #expect(a.isSystem == false)
        #expect(a.sortOrder == 0)
        #expect(b.sortOrder == 1)
        #expect(child.sortOrder == 0)
        #expect(child.parent?.id == a.id)
        #expect(try ctx.fetch(FetchDescriptor<BudgetCategory>()).count == 3)
    }

    @Test func createRejectsInvalidNameAndLeavesStoreUnchanged() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        #expect(throws: (any Error).self) {
            try store.create(name: "   ", icon: "cart", colorHex: "#112233", parentID: nil)
        }
        #expect(try ctx.fetch(FetchDescriptor<BudgetCategory>()).isEmpty)
    }

    @Test func createWithUnknownParentThrows() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        #expect(throws: (any Error).self) {
            try store.create(name: "Orfană Test", icon: "cart", colorHex: "#112233", parentID: UUID())
        }
        #expect(try ctx.fetch(FetchDescriptor<BudgetCategory>()).isEmpty)
    }

    @Test func updateEditsSystemCategoryAndMovesParent() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let root = try store.create(name: "Rădăcină Test", icon: "cart", colorHex: "#112233", parentID: nil)
        let sys = BudgetCategory(name: "Sistem Test", sortOrder: 5, isSystem: true)
        ctx.insert(sys)
        try ctx.save()
        try store.update(sys, name: "Redenumită Test", icon: "star", colorHex: "#AABBCC", parentID: root.id)
        #expect(sys.name == "Redenumită Test")
        #expect(sys.icon == "star")
        #expect(sys.colorHex == "#AABBCC")
        #expect(sys.isSystem == true)
        #expect(sys.parent?.id == root.id)
        #expect(sys.sortOrder == 0)
    }

    @Test func updateRejectsOwnParentAndRollsBack() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let c = try store.create(name: "Una Test", icon: "cart", colorHex: "#112233", parentID: nil)
        #expect(throws: (any Error).self) {
            try store.update(c, name: "Schimbată Test", icon: "star", colorHex: "#000000", parentID: c.id)
        }
        #expect(c.name == "Una Test")
        #expect(c.parent == nil)
        _ = ctx
    }

    @Test func deleteReassignsEverythingAndPromotesChildren() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let doomed = try store.create(name: "Ștearsă Test", icon: "cart", colorHex: "#112233", parentID: nil)
        let kid = try store.create(name: "Copil Test", icon: "cart", colorHex: "#112233", parentID: doomed.id)
        let target = try store.create(name: "Țintă Test", icon: "cart", colorHex: "#112233", parentID: nil)

        let txA = insertTransaction(ctx, in: doomed)
        let txB = insertTransaction(ctx, in: kid)
        let split = BudgetTransactionSplit(amountMinor: 100)
        ctx.insert(split); split.category = doomed
        let item = BudgetReceiptItem(rawText: "produs test")
        ctx.insert(item); item.category = doomed
        let kidSplit = BudgetTransactionSplit(amountMinor: 200)
        ctx.insert(kidSplit); kidSplit.category = kid
        let kidProduct = BudgetProduct(canonicalName: "Produs Copil Test")
        ctx.insert(kidProduct); kidProduct.category = kid
        let kidMerchant = BudgetMerchant(canonicalName: "Magazin Copil Test")
        ctx.insert(kidMerchant); kidMerchant.defaultCategory = kid
        let product = BudgetProduct(canonicalName: "Produs Test")
        ctx.insert(product); product.category = doomed
        let merchant = BudgetMerchant(canonicalName: "Magazin Test")
        ctx.insert(merchant); merchant.defaultCategory = doomed
        let rule = StoredCategorizationRule(pattern: "test")
        ctx.insert(rule); rule.category = doomed
        let budget = BudgetLimit(scope: .category, limitMinor: 50_000)
        ctx.insert(budget); budget.category = doomed
        try ctx.save()

        let impact = try store.deletionImpact(of: doomed)
        #expect(impact == CategoryDeletionImpact(transactions: 1, children: 1, rules: 1, budgets: 1))

        let result = try store.delete(doomed, reassignTo: target)
        #expect(result == impact)
        #expect(txA.category?.id == target.id)
        // Copilul devine rădăcină și își păstrează tot ce are.
        #expect(txB.category?.id == kid.id)
        #expect(kidSplit.category?.id == kid.id)
        #expect(kidProduct.category?.id == kid.id)
        #expect(kidMerchant.defaultCategory?.id == kid.id)
        #expect(split.category?.id == target.id)
        #expect(item.category?.id == target.id)
        #expect(product.category?.id == target.id)
        #expect(merchant.defaultCategory?.id == target.id)
        #expect(kid.parent == nil)
        #expect(kid.sortOrder == 2) // după rădăcinile existente (doomed=0, target=1)
        let categories = try ctx.fetch(FetchDescriptor<BudgetCategory>())
        #expect(categories.count == 2)
        #expect(try ctx.fetch(FetchDescriptor<StoredCategorizationRule>()).isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<BudgetLimit>()).isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<BudgetTransaction>()).count == 2)
    }

    @Test func deleteWithoutTargetClearsCategory() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let doomed = try store.create(name: "Ștearsă Test", icon: "cart", colorHex: "#112233", parentID: nil)
        let tx = insertTransaction(ctx, in: doomed)
        try ctx.save()
        try store.delete(doomed, reassignTo: nil)
        #expect(tx.category == nil)
        #expect(try ctx.fetch(FetchDescriptor<BudgetCategory>()).isEmpty)
    }

    @Test func deleteRejectsSelfAsTargetAndRollsBack() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let parent = try store.create(name: "Părinte Test", icon: "cart", colorHex: "#112233", parentID: nil)
        let kid = try store.create(name: "Copil Test", icon: "cart", colorHex: "#112233", parentID: parent.id)
        let tx = insertTransaction(ctx, in: parent)
        try ctx.save()
        #expect(throws: CategoryStoreError.invalidReassignmentTarget) {
            try store.delete(parent, reassignTo: parent)
        }
        #expect(tx.category?.id == parent.id)
        #expect(kid.parent?.id == parent.id)
        #expect(try ctx.fetch(FetchDescriptor<BudgetCategory>()).count == 2)
    }

    @Test func deleteAllowsChildAsTarget() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let parent = try store.create(name: "Părinte Test", icon: "cart", colorHex: "#112233", parentID: nil)
        let kid = try store.create(name: "Copil Test", icon: "cart", colorHex: "#112233", parentID: parent.id)
        let txParent = insertTransaction(ctx, in: parent)
        let txKid = insertTransaction(ctx, in: kid)
        try ctx.save()
        try store.delete(parent, reassignTo: kid)
        #expect(txParent.category?.id == kid.id)
        #expect(txKid.category?.id == kid.id)
        #expect(kid.parent == nil)
        #expect(try ctx.fetch(FetchDescriptor<BudgetCategory>()).count == 1)
    }

    @Test func deletedSystemCategoryIsNotReseeded() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let defaults = try #require(UserDefaults(suiteName: "CategoryStoreTests.\(UUID().uuidString)"))
        let seeder = CategorySeeder(defaults: defaults)
        try seeder.seedIfNeeded(in: ctx)
        let all = try ctx.fetch(FetchDescriptor<BudgetCategory>())
        let victim = try #require(all.first { $0.isSystem && $0.parent == nil })
        let victimID = victim.id
        try store.delete(victim, reassignTo: nil)
        try seeder.seedIfNeeded(in: ctx)
        let after = try ctx.fetch(FetchDescriptor<BudgetCategory>())
        #expect(after.contains { $0.id == victimID } == false)
    }

    @Test func moveRewritesSortOrderAmongSiblings() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let a = try store.create(name: "A Test", icon: "cart", colorHex: "#112233", parentID: nil)
        let b = try store.create(name: "B Test", icon: "cart", colorHex: "#112233", parentID: nil)
        let c = try store.create(name: "C Test", icon: "cart", colorHex: "#112233", parentID: nil)
        let other = try store.create(name: "Copil Test", icon: "cart", colorHex: "#112233", parentID: a.id)
        try store.move(c, toIndex: 0)
        #expect(c.sortOrder == 0)
        #expect(a.sortOrder == 1)
        #expect(b.sortOrder == 2)
        #expect(other.sortOrder == 0)
        try store.move(c, toIndex: 99)
        #expect(a.sortOrder == 0)
        #expect(b.sortOrder == 1)
        #expect(c.sortOrder == 2)
        _ = ctx
    }
}
