import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

/// Navigarea pe luni (selectorul din „Pe categorii” și „Tendințe”): înapoi schimbă luna și reîncarcă datele.
@MainActor
@Suite("Navigare pe luni")
struct MonthNavigationTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    private func seededContext() throws -> (ModelContainer, ModelContext) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        context.insert(BudgetTransaction(amountMinor: 1_000, date: date(2026, 5, 10)))
        context.insert(BudgetTransaction(amountMinor: 2_500, date: date(2026, 4, 10)))
        try context.save()
        return (container, context)
    }

    @Test func spendingModelGoesBackAndReloads() throws {
        let (container, context) = try seededContext()
        defer { withExtendedLifetime(container) {} }
        let model = SpendingModel(calendar: calendar, now: { date(2026, 5, 20) })
        model.load(context: context)
        #expect(model.period.key == "2026-05")
        #expect(model.canGoForward == false)

        model.shiftMonth(by: -1)
        #expect(model.period.key == "2026-04")
        #expect(model.canGoForward)
        #expect(model.loadError == nil)
        let total = model.rows(for: .root).reduce(Int64(0)) { $0 + $1.total.minorUnits }
        #expect(total == 2_500)

        model.shiftMonth(by: 1)
        #expect(model.period.key == "2026-05")
        model.shiftMonth(by: 1)
        #expect(model.period.key == "2026-05")
    }

    @Test func trendsModelGoesBackAcrossYearBoundary() throws {
        let (container, context) = try seededContext()
        defer { withExtendedLifetime(container) {} }
        let model = TrendsModel(calendar: calendar, now: { date(2026, 1, 15) })
        model.load(context: context)
        #expect(model.period.key == "2026-01")
        model.shiftMonth(by: -1)
        #expect(model.period.key == "2025-12")
        model.shiftMonth(by: -1)
        #expect(model.period.key == "2025-11")
        #expect(model.monthTitle.contains("2025"))
    }
}
