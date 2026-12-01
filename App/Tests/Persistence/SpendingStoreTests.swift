import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("SpendingStore")
struct SpendingStoreTests {
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        Self.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }

    private func makeStack() throws -> (container: ModelContainer, context: ModelContext, store: SpendingStore) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        return (container, context, SpendingStore(context: context))
    }

    private func march() -> MonthPeriod {
        MonthPeriod(containing: date(2026, 3, 15), calendar: Self.calendar)
    }

    @Test func excludesPendingTransactions() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        ctx.insert(BudgetTransaction(amountMinor: 1_000, date: date(2026, 3, 5)))
        ctx.insert(BudgetTransaction(amountMinor: 2_000, date: date(2026, 3, 6), status: .pending))
        try ctx.save()
        let records = try store.records(in: march())
        #expect(records.map(\.amount.minorUnits) == [1_000])
    }

    @Test func periodBoundariesAreStartInclusiveEndExclusive() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let period = march()
        ctx.insert(BudgetTransaction(amountMinor: 1, date: period.start))
        ctx.insert(BudgetTransaction(amountMinor: 2, date: period.end))
        ctx.insert(BudgetTransaction(amountMinor: 4, date: period.start.addingTimeInterval(-1)))
        ctx.insert(BudgetTransaction(amountMinor: 8, date: period.end.addingTimeInterval(-1)))
        try ctx.save()
        let records = try store.records(in: period)
        #expect(records.map(\.amount.minorUnits) == [1, 8])
    }

    @Test func rangeBoundariesAreStartInclusiveEndExclusiveAndExcludePending() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let start = date(2026, 2, 1, hour: 0)
        let end = date(2026, 4, 1, hour: 0)
        ctx.insert(BudgetTransaction(amountMinor: 1, date: start))
        ctx.insert(BudgetTransaction(amountMinor: 2, date: end))
        ctx.insert(BudgetTransaction(amountMinor: 4, date: start.addingTimeInterval(-1)))
        ctx.insert(BudgetTransaction(amountMinor: 8, date: end.addingTimeInterval(-1)))
        ctx.insert(BudgetTransaction(amountMinor: 16, date: date(2026, 3, 1), status: .pending))
        try ctx.save()
        let records = try store.records(from: start, to: end)
        #expect(records.map(\.amount.minorUnits) == [1, 8])
    }

    @Test func lastThreeMonthsCoversJanuaryThroughMarch() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        ctx.insert(BudgetTransaction(amountMinor: 1, date: date(2025, 12, 31, hour: 23)))
        ctx.insert(BudgetTransaction(amountMinor: 2, date: date(2026, 1, 1, hour: 0)))
        ctx.insert(BudgetTransaction(amountMinor: 4, date: date(2026, 3, 31, hour: 23)))
        ctx.insert(BudgetTransaction(amountMinor: 8, date: date(2026, 4, 1, hour: 0)))
        try ctx.save()
        let records = try store.records(lastMonths: 3, asOf: date(2026, 3, 15), calendar: Self.calendar)
        #expect(records.map(\.amount.minorUnits) == [2, 4])
    }

    @Test func lastMonthsWithZeroCountReturnsEmpty() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        ctx.insert(BudgetTransaction(amountMinor: 1, date: date(2026, 3, 5)))
        try ctx.save()
        let records = try store.records(lastMonths: 0, asOf: date(2026, 3, 15), calendar: Self.calendar)
        #expect(records.isEmpty)
    }

    @Test func mapsCategoryMerchantAndName() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let category = BudgetCategory(name: "Alimente")
        let merchant = BudgetMerchant(canonicalName: "Magazin Test")
        ctx.insert(category)
        ctx.insert(merchant)
        let tx = BudgetTransaction(amountMinor: 5_000, date: date(2026, 3, 10))
        ctx.insert(tx)
        tx.category = category
        tx.merchant = merchant
        try ctx.save()
        let records = try store.records(in: march())
        #expect(records.count == 1)
        #expect(records.first?.categoryID == category.id)
        #expect(records.first?.merchantID == merchant.id)
        #expect(records.first?.merchantName == "Magazin Test")
        #expect(records.first?.date == date(2026, 3, 10))
    }

    @Test func transactionWithoutCategoryAndMerchantMapsToNil() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        ctx.insert(BudgetTransaction(amountMinor: 700, date: date(2026, 3, 3)))
        try ctx.save()
        let records = try store.records(in: march())
        #expect(records.count == 1)
        #expect(records.first?.categoryID == nil)
        #expect(records.first?.merchantID == nil)
        #expect(records.first?.merchantName == nil)
    }

    @Test func usesBaseAmountInBaseCurrency() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        ctx.insert(BudgetTransaction(amountMinor: 1_000, currency: "EUR", amountBaseMinor: 5_000,
                                     date: date(2026, 3, 12)))
        try ctx.save()
        let records = try store.records(in: march())
        #expect(records.count == 1)
        #expect(records.first?.amount == Money(minorUnits: 5_000, currency: BudgetStore.baseCurrency))
    }

    @Test func categoryNodesCarryParentID() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let parent = BudgetCategory(name: "Mâncare", sortOrder: 0)
        let child = BudgetCategory(name: "Restaurante", sortOrder: 1)
        ctx.insert(parent)
        ctx.insert(child)
        child.parent = parent
        try ctx.save()
        let nodes = try store.categoryNodes()
        #expect(nodes.count == 2)
        #expect(nodes.first { $0.id == parent.id }?.parentID == nil)
        #expect(nodes.first { $0.id == child.id }?.parentID == parent.id)
        #expect(nodes.first { $0.id == child.id }?.sortOrder == 1)
        #expect(nodes.first { $0.id == child.id }?.name == "Restaurante")
    }

    @Test func marksRecurringOnlyForMerchantWithConfirmedRule() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let fixed = BudgetMerchant(canonicalName: "Abonament Demo")
        let draft = BudgetMerchant(canonicalName: "Magazin Test")
        for m in [fixed, draft] { ctx.insert(m) }
        let confirmedRule = BudgetRecurringRule(expectedAmountMinor: 4_000, isConfirmed: true)
        let draftRule = BudgetRecurringRule(expectedAmountMinor: 900, isConfirmed: false)
        ctx.insert(confirmedRule)
        ctx.insert(draftRule)
        confirmedRule.merchant = fixed
        draftRule.merchant = draft
        for (minor, merchant) in [(4_000, fixed), (900, draft)] as [(Int64, BudgetMerchant)] {
            let tx = BudgetTransaction(amountMinor: minor, date: date(2026, 3, 10))
            ctx.insert(tx)
            tx.merchant = merchant
        }
        ctx.insert(BudgetTransaction(amountMinor: 100, date: date(2026, 3, 11)))
        try ctx.save()
        let records = try store.records(in: march())
        #expect(records.count == 3)
        #expect(records.filter(\.isRecurring).map(\.amount.minorUnits) == [4_000])
    }
}
