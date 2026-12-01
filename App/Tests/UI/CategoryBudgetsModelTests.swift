import BudgetCore
import Foundation
import SwiftUI
import Testing
@testable import Budget

@MainActor
@Suite("Bugete pe categorii (model)")
struct CategoryBudgetsModelTests {
    private func option(_ name: String) -> CategoryOption {
        CategoryOption(id: UUID(), name: name, parentName: nil, icon: "tag", color: Neon.cyan)
    }

    @Test func levelFollowsProgressThresholds() {
        #expect(BudgetLevel(progress: 0) == .ok)
        #expect(BudgetLevel(progress: Decimal(79) / Decimal(100)) == .ok)
        #expect(BudgetLevel(progress: Decimal(8) / Decimal(10)) == .warning)
        #expect(BudgetLevel(progress: Decimal(99) / Decimal(100)) == .warning)
        #expect(BudgetLevel(progress: 1) == .over)
        #expect(BudgetLevel(progress: Decimal(15) / Decimal(10)) == .over)
    }

    @Test func ratioIsNeverNegative() {
        #expect(BudgetLevel.ratio(Decimal(-1)) == 0)
        #expect(BudgetLevel.ratio(Decimal(1) / Decimal(2)) == 0.5)
    }

    @Test func pickerExcludesCategoriesWithBudget() {
        let food = option("Mâncare")
        let transport = option("Transport")
        let fun = option("Distracție")
        let available = CategoryOption.available([food, transport, fun], excluding: [food.id, fun.id])
        #expect(available.map(\.id) == [transport.id])
        #expect(CategoryOption.available([food], excluding: []).count == 1)
        #expect(CategoryOption.available([food], excluding: [food.id]).isEmpty)
    }

    @Test func rowTextsReflectOverrun() {
        let status = CategoryBudgetStatus(
            budgetID: UUID(), categoryID: UUID(), monthKey: "2026-11",
            spent: Money(minorUnits: 12_000), limit: Money(minorUnits: 10_000),
            progress: Decimal(12) / Decimal(10), remaining: Money(minorUnits: -2_000),
            crossedThresholds: [80, 100], projectedMonthEnd: Money(minorUnits: 20_000))
        let row = CategoryBudgetRow(status: status, option: option("Transport"))
        #expect(row.isOver)
        #expect(row.level == .over)
        #expect(row.percentText == "120%")
        #expect(row.projectionExceedsLimit)
        #expect(row.projectionText != nil)
    }

    @Test func projectionRowHiddenWhenUnavailable() {
        let status = CategoryBudgetStatus(
            budgetID: UUID(), categoryID: UUID(), monthKey: "2026-12",
            spent: Money(minorUnits: 12_000), limit: Money(minorUnits: 10_000),
            progress: Decimal(12) / Decimal(10), remaining: Money(minorUnits: -2_000),
            crossedThresholds: [80, 100], projectedMonthEnd: nil)
        let row = CategoryBudgetRow(status: status, option: option("Transport"))
        #expect(row.projectionText == nil)
        #expect(!row.projectionExceedsLimit)
    }

    @Test func percentIsRoundedDown() {
        func row(_ progress: Decimal) -> CategoryBudgetRow {
            let status = CategoryBudgetStatus(
                budgetID: UUID(), categoryID: UUID(), monthKey: "2026-11",
                spent: Money(minorUnits: 0), limit: Money(minorUnits: 10_000), progress: progress,
                remaining: Money(minorUnits: 0), crossedThresholds: [], projectedMonthEnd: Money(minorUnits: 0))
            return CategoryBudgetRow(status: status, option: option("Test"))
        }
        #expect(row(Decimal(796) / Decimal(1000)).percentText == "79%")
        #expect(row(Decimal(29) / Decimal(100)).percentText == "29%")
        #expect(row(1).percentText == "100%")
    }
}
