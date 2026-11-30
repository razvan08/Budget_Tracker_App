// fixtures: mărci reale permise — testează recunoașterea lanțurilor reale (euristică/normalizare comercianți)
import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("PendingInboxStore")
struct PendingInboxStoreTests {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeStack() throws -> (container: ModelContainer, context: ModelContext, store: PendingInboxStore) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        return (container, context, PendingInboxStore(context: context))
    }

    @discardableResult
    private func addTx(_ ctx: ModelContext, amount: Int64, status: TransactionStatus = .pending,
                       offset: TimeInterval = 0, merchant: BudgetMerchant? = nil,
                       category: BudgetCategory? = nil) -> BudgetTransaction {
        let tx = BudgetTransaction(amountMinor: amount, date: base.addingTimeInterval(offset),
                                   source: .applePay, status: status)
        ctx.insert(tx)
        tx.merchant = merchant
        tx.category = category
        return tx
    }

    private func addCategory(_ ctx: ModelContext, _ name: String) -> BudgetCategory {
        let category = BudgetCategory(name: name)
        ctx.insert(category)
        return category
    }

    @Test func statusRawContractMatchesDescriptorLiteral() {
        #expect(TransactionStatus.pending.rawValue == "pending")
    }

    @Test func descriptorReturnsOnlyPendingNewestFirst() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let old = addTx(ctx, amount: 100, offset: 0)
        let new = addTx(ctx, amount: 200, offset: 100)
        addTx(ctx, amount: 300, status: .confirmed, offset: 50)
        try ctx.save()
        let result = try ctx.fetch(PendingInboxStore.pendingDescriptor)
        #expect(result.map(\.id) == [new.id, old.id])
        #expect(try store.pendingCount() == 2)
    }

    @Test func confirmSucceedsWhenReady() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let tx = addTx(ctx, amount: 500, category: addCategory(ctx, "Mâncare"))
        try ctx.save()
        #expect(store.canConfirm(tx))
        try store.confirm(tx)
        #expect(tx.status == .confirmed)
        #expect(try store.pendingCount() == 0)
    }

    @Test func confirmThrowsForMissingAmountOrCategory() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let noAmount = addTx(ctx, amount: 0, category: addCategory(ctx, "Mâncare"))
        let noCategory = addTx(ctx, amount: 500)
        try ctx.save()
        #expect(!store.canConfirm(noAmount))
        #expect(!store.canConfirm(noCategory))
        #expect(throws: PendingInboxError.missingAmount) { try store.confirm(noAmount) }
        #expect(throws: PendingInboxError.missingCategory) { try store.confirm(noCategory) }
        #expect(noAmount.status == .pending)
        #expect(noCategory.status == .pending)
    }

    @Test func assignCategoryWithLearnCreatesRuleAndDefaultOnce() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let category = addCategory(ctx, "Supermarket")
        let merchant = BudgetMerchant(canonicalName: "Lidl")
        ctx.insert(merchant)
        let first = addTx(ctx, amount: 500, merchant: merchant)
        let second = addTx(ctx, amount: 700, offset: 10, merchant: merchant)
        try ctx.save()

        try store.assignCategory(first, categoryID: category.id, learn: true, confirm: true)
        #expect(first.category?.id == category.id)
        #expect(first.status == .confirmed)
        #expect(merchant.defaultCategory?.id == category.id)
        var rules = try ctx.fetch(FetchDescriptor<StoredCategorizationRule>())
        #expect(rules.count == 1)
        #expect(rules[0].pattern == "lidl")
        #expect(rules[0].kindRaw == "exact")
        #expect(rules[0].isLearned)
        #expect(rules[0].category?.id == category.id)

        try store.assignCategory(second, categoryID: category.id, learn: true, confirm: false)
        rules = try ctx.fetch(FetchDescriptor<StoredCategorizationRule>())
        #expect(rules.count == 1)
        #expect(second.status == .pending)
        let engine = try ManualEntryStore(context: ctx).rulesEngine()
        #expect(engine.categorize(merchant: "LIDL", amount: nil)?.categoryID == category.id)
    }

    @Test func assignCategoryWithoutLearnOnlySetsCategory() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let category = addCategory(ctx, "Supermarket")
        let merchant = BudgetMerchant(canonicalName: "Lidl")
        ctx.insert(merchant)
        let tx = addTx(ctx, amount: 0, merchant: merchant)
        try ctx.save()
        try store.assignCategory(tx, categoryID: category.id, learn: false, confirm: true)
        #expect(tx.category?.id == category.id)
        #expect(tx.status == .pending)  // suma lipsește, deci nu se confirmă
        #expect(merchant.defaultCategory == nil)
        #expect(try ctx.fetch(FetchDescriptor<StoredCategorizationRule>()).isEmpty)
    }

    @Test func assignUnknownCategoryThrows() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let tx = addTx(ctx, amount: 500)
        try ctx.save()
        #expect(throws: PendingInboxError.categoryNotFound) {
            try store.assignCategory(tx, categoryID: UUID(), learn: true, confirm: true)
        }
        #expect(tx.category == nil)
    }

    @Test func assignCategoryUpdatesExistingLearnedRule() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let oldCategory = addCategory(ctx, "Supermarket")
        let newCategory = addCategory(ctx, "Casă")
        let merchant = BudgetMerchant(canonicalName: "Lidl")
        ctx.insert(merchant)
        let rule = StoredCategorizationRule(pattern: "lidl", kindRaw: "exact", isLearned: true)
        ctx.insert(rule)
        rule.category = oldCategory
        let tx = addTx(ctx, amount: 500, merchant: merchant)
        try ctx.save()

        try store.assignCategory(tx, categoryID: newCategory.id, learn: true, confirm: false)
        let rules = try ctx.fetch(FetchDescriptor<StoredCategorizationRule>())
        #expect(rules.count == 1)
        #expect(rules[0].id == rule.id)
        #expect(rules[0].category?.id == newCategory.id)
    }

    @Test func assignCategoryLeavesUserRuleUntouched() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let userCategory = addCategory(ctx, "Supermarket")
        let otherCategory = addCategory(ctx, "Casă")
        let merchant = BudgetMerchant(canonicalName: "Lidl")
        ctx.insert(merchant)
        let rule = StoredCategorizationRule(pattern: "lidl", kindRaw: "exact", isLearned: false)
        ctx.insert(rule)
        rule.category = userCategory
        let tx = addTx(ctx, amount: 500, merchant: merchant)
        try ctx.save()

        try store.assignCategory(tx, categoryID: otherCategory.id, learn: true, confirm: false)
        let rules = try ctx.fetch(FetchDescriptor<StoredCategorizationRule>())
        #expect(rules.count == 1)
        #expect(rules[0].id == rule.id)
        #expect(rules[0].category?.id == userCategory.id)
        #expect(!rules[0].isLearned)
        #expect(tx.category?.id == otherCategory.id)
    }

    @Test func assignUnknownCategoryLeavesTransactionUnchanged() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let existing = addCategory(ctx, "Mâncare")
        let tx = addTx(ctx, amount: 500, category: existing)
        try ctx.save()
        #expect(throws: PendingInboxError.categoryNotFound) {
            try store.assignCategory(tx, categoryID: UUID(), learn: true, confirm: true)
        }
        #expect(tx.category?.id == existing.id)
        #expect(tx.status == .pending)
        #expect(try ctx.fetch(FetchDescriptor<StoredCategorizationRule>()).isEmpty)
    }

    @Test func confirmAllReadyCountsOnlyReady() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let category = addCategory(ctx, "Mâncare")
        let ready1 = addTx(ctx, amount: 100, category: category)
        let ready2 = addTx(ctx, amount: 200, offset: 1, category: category)
        let noCategory = addTx(ctx, amount: 300, offset: 2)
        let noAmount = addTx(ctx, amount: 0, offset: 3, category: category)
        try ctx.save()
        #expect(try store.confirmAllReady() == 2)
        #expect(ready1.status == .confirmed)
        #expect(ready2.status == .confirmed)
        #expect(noCategory.status == .pending)
        #expect(noAmount.status == .pending)
        #expect(try store.confirmAllReady() == 0)
    }

    @Test func deleteRemovesTransaction() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let tx = addTx(ctx, amount: 100)
        try ctx.save()
        try store.delete(tx)
        #expect(try store.pendingCount() == 0)
    }

    @Test func updateExpenseConfirmsPendingTransaction() throws {
        let (container, ctx, _) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let category = addCategory(ctx, "Mâncare")
        let tx = addTx(ctx, amount: 0)
        tx.note = "abc"
        try ctx.save()
        let entries = ManualEntryStore(context: ctx)

        // Fără categorie rămâne pending.
        try entries.updateExpense(tx, with: ManualExpenseDraft(
            amount: Money(minorUnits: 1_200), merchantName: "Lidl", categoryID: nil, date: base, note: "abc"))
        #expect(tx.status == .pending)

        try entries.updateExpense(tx, with: ManualExpenseDraft(
            amount: Money(minorUnits: 1_200), merchantName: "Lidl", categoryID: category.id, date: base, note: "abc"))
        #expect(tx.status == .confirmed)
        #expect(tx.amountMinor == 1_200)
        #expect(tx.note == "abc")
    }
}
