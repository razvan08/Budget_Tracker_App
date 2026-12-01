import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("CategoryBudgetStore")
struct CategoryBudgetStoreTests {
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Self.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private func makeStack() throws -> (container: ModelContainer, context: ModelContext, store: CategoryBudgetStore) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        return (container, context, CategoryBudgetStore(context: context))
    }

    private func addCategory(_ ctx: ModelContext, _ name: String, parent: BudgetCategory? = nil) -> BudgetCategory {
        let category = BudgetCategory(name: name)
        ctx.insert(category)
        category.parent = parent
        return category
    }

    @Test func recurringUpsertDoesNotDuplicate() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let food = addCategory(ctx, "Alimente")
        try ctx.save()
        try store.setRecurring(Money(minorUnits: 100_000), categoryID: food.id)
        try store.setRecurring(Money(minorUnits: 120_000), categoryID: food.id)
        let all = try ctx.fetch(FetchDescriptor<BudgetLimit>())
        #expect(all.count == 1)
        #expect(all.first?.limitMinor == 120_000)
        #expect(all.first?.month == nil)
        #expect(all.first?.scopeRaw == BudgetScope.category.rawValue)
        #expect(try store.candidates().count == 1)
    }

    @Test func monthOverrideTakesPriority() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let food = addCategory(ctx, "Alimente")
        try ctx.save()
        try store.setRecurring(Money(minorUnits: 100_000), categoryID: food.id)
        try store.setMonth(Money(minorUnits: 200_000), categoryID: food.id, monthKey: "2026-03")
        let march = try store.statuses(today: date(2026, 3, 10), calendar: Self.calendar)
        #expect(march.count == 1)
        #expect(march.first?.limit.minorUnits == 200_000)
        let april = try store.statuses(today: date(2026, 4, 10), calendar: Self.calendar)
        #expect(april.first?.limit.minorUnits == 100_000)
    }

    @Test func rejectsInvalidInput() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let food = addCategory(ctx, "Alimente")
        try ctx.save()
        #expect(throws: CategoryBudgetStoreError.invalidLimit) {
            try store.setRecurring(Money(minorUnits: 0), categoryID: food.id)
        }
        #expect(throws: CategoryBudgetStoreError.invalidLimit) {
            try store.setRecurring(Money(minorUnits: -5), categoryID: food.id)
        }
        #expect(throws: CategoryBudgetStoreError.unsupportedCurrency) {
            try store.setRecurring(Money(minorUnits: 1_000, currency: .eur), categoryID: food.id)
        }
        #expect(throws: CategoryBudgetStoreError.categoryNotFound) {
            try store.setRecurring(Money(minorUnits: 1_000), categoryID: UUID())
        }
        #expect(throws: CategoryBudgetStoreError.invalidMonth) {
            try store.setMonth(Money(minorUnits: 1_000), categoryID: food.id, monthKey: "")
        }
        #expect(try ctx.fetch(FetchDescriptor<BudgetLimit>()).isEmpty)
    }

    @Test func removeDeletesOnlyMatchingBudget() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let food = addCategory(ctx, "Alimente")
        let fun = addCategory(ctx, "Distracție")
        try ctx.save()
        try store.setRecurring(Money(minorUnits: 100_000), categoryID: food.id)
        try store.setMonth(Money(minorUnits: 200_000), categoryID: food.id, monthKey: "2026-03")
        try store.setRecurring(Money(minorUnits: 50_000), categoryID: fun.id)
        try store.remove(categoryID: food.id, monthKey: "2026-03")
        #expect(try store.candidates().count == 2)
        try store.remove(categoryID: food.id, monthKey: nil)
        let left = try store.candidates()
        #expect(left.count == 1)
        #expect(left.first?.categoryID == fun.id)
    }

    @Test func statusesRollUpSubcategories() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let food = addCategory(ctx, "Alimente")
        let groceries = addCategory(ctx, "Supermarket", parent: food)
        let fun = addCategory(ctx, "Distracție")
        let march5 = date(2026, 3, 5)
        let tx1 = BudgetTransaction(amountMinor: 30_000, date: march5)
        let tx2 = BudgetTransaction(amountMinor: 20_000, date: march5)
        let tx3 = BudgetTransaction(amountMinor: 7_000, date: march5)
        let tx4 = BudgetTransaction(amountMinor: 99_000, date: date(2026, 2, 20))
        let tx5 = BudgetTransaction(amountMinor: 11_000, date: march5, status: .pending)
        for tx in [tx1, tx2, tx3, tx4, tx5] { ctx.insert(tx) }
        tx1.category = food
        tx2.category = groceries
        tx3.category = fun
        tx4.category = groceries
        tx5.category = groceries
        try ctx.save()
        try store.setRecurring(Money(minorUnits: 100_000), categoryID: food.id)
        try store.setRecurring(Money(minorUnits: 10_000), categoryID: fun.id)

        let result = try store.statuses(today: date(2026, 3, 10), calendar: Self.calendar)
        #expect(result.count == 2)
        let foodStatus = result.first { $0.categoryID == food.id }
        let funStatus = result.first { $0.categoryID == fun.id }
        #expect(foodStatus?.spent.minorUnits == 50_000)
        #expect(foodStatus?.crossedThresholds == [])
        #expect(funStatus?.spent.minorUnits == 7_000)
        #expect(funStatus?.monthKey == "2026-03")
    }

    @Test func recurringMerchantSpendIsNotExtrapolated() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let home = addCategory(ctx, "Locuință")
        let merchant = BudgetMerchant(canonicalName: "Chirie Demo")
        ctx.insert(merchant)
        let rule = BudgetRecurringRule(expectedAmountMinor: 100_000, isConfirmed: true)
        ctx.insert(rule)
        rule.merchant = merchant
        let tx = BudgetTransaction(amountMinor: 100_000, date: date(2026, 3, 1))
        ctx.insert(tx)
        tx.category = home
        tx.merchant = merchant
        try ctx.save()
        try store.setRecurring(Money(minorUnits: 150_000), categoryID: home.id)
        let result = try store.statuses(today: date(2026, 3, 10), calendar: Self.calendar)
        #expect(result.first?.projectedMonthEnd?.minorUnits == 100_000)
        let early = try store.statuses(today: date(2026, 3, 3), calendar: Self.calendar)
        #expect(early.first?.projectedMonthEnd == nil)
    }
}
