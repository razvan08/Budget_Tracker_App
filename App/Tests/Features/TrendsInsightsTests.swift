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
}
