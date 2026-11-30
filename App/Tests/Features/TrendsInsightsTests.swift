import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

private struct StubNarrator: InsightNarrating {
    func narrate(_ insights: [Insight], categoryNames: [UUID: String]) async -> [NarratedInsight] {
        insights.map {
            NarratedInsight(id: $0.id, symbol: "sparkles", title: "Titlu Test", text: "Text Test", tone: .neutral)
        }
    }
}

@MainActor
@Suite("Tendințe (insights)")
struct TrendsInsightsTests {
    @Test func insightsArePopulatedFromNarrator() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12)))
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        // O cheltuială mare, sintetică → „cea mai mare cheltuială” (≥ 100 lei).
        context.insert(BudgetTransaction(amountMinor: 50_000, date: today.addingTimeInterval(-86_400)))
        try context.save()

        let model = TrendsModel(calendar: calendar, now: { today }, narrator: StubNarrator())
        model.load(context: context)
        #expect(model.isNarrating)
        await model.waitForInsights()

        #expect(!model.isNarrating)
        #expect(!model.insights.isEmpty)
        #expect(model.insights.allSatisfy { $0.title == "Titlu Test" })
    }

    /// Fetch-ul unic trebuie să dea aceleași totaluri ca fetch-urile separate (6 luni / luna aleasă).
    @Test func singleFetchMatchesSeparateRanges() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12)))
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        // Câte o cheltuială în fiecare din ultimele 7 luni (cea mai veche iese din fereastra de 6 luni).
        for back in 0..<7 {
            let date = try #require(calendar.date(byAdding: .month, value: -back, to: today))
            context.insert(BudgetTransaction(amountMinor: Int64(10_000 * (back + 1)), date: date))
        }
        try context.save()

        let model = TrendsModel(calendar: calendar, now: { today }, narrator: StubNarrator())
        model.load(context: context)

        let store = SpendingStore(context: context)
        let expectedMonth = try store.records(in: MonthPeriod(containing: today, calendar: calendar))
        let expectedSix = try store.records(lastMonths: 6, asOf: today, calendar: calendar)
        #expect(model.trend.count == 6)
        #expect(model.trend.map(\.total.minorUnits).reduce(0, +) == expectedSix.map(\.amount.minorUnits).reduce(0, +))
        #expect(model.monthHasData == !expectedMonth.isEmpty)
        #expect(model.comparison?.current.minorUnits == 10_000)
        #expect(model.comparison?.previous.minorUnits == 20_000)
    }
}
