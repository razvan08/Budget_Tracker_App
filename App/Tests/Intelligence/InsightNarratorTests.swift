import BudgetCore
import Foundation
import Testing
@testable import Budget

@Suite struct InsightNarratorTests {
    private let food = UUID()
    private func ron(_ major: Int64) -> Money { Money(minorUnits: major * 100, currency: .ron) }
    private func narrate(_ kind: Insight.Kind, names: [UUID: String] = [:]) async -> NarratedInsight {
        let out = await TemplateInsightNarrator().narrate([Insight(kind: kind, score: 1)], categoryNames: names)
        return out[0]
    }

    @Test func categoryIncreaseIsWarning() async {
        let n = await narrate(.categoryIncrease(categoryID: food, current: ron(1350), previous: ron(1000), percent: 35), names: [food: "Mâncare"])
        #expect(n.title == "Mâncare +35%")
        #expect(n.tone == .warning)
        #expect(n.text.contains("1.350,00 lei") && n.text.contains("1.000,00 lei") && n.text.contains("35%"))
        #expect(n.id == "categoryIncrease:" + food.uuidString)
    }

    @Test func categoryDecreaseIsPositive() async {
        let n = await narrate(.categoryDecrease(categoryID: food, current: ron(700), previous: ron(1000), percent: 30), names: [food: "Mâncare"])
        #expect(n.title == "Mâncare -30%")
        #expect(n.tone == .positive)
    }

    @Test func missingCategoryFallsBack() async {
        let n = await narrate(.categoryIncrease(categoryID: nil, current: ron(300), previous: ron(200), percent: 50))
        let fallback = String(localized: "Fără categorie")  // localizat ca în app (simulatorul poate rula în engleză)
        #expect(n.title.hasPrefix(fallback))
        let unknown = await narrate(.categoryIncrease(categoryID: UUID(), current: ron(300), previous: ron(200), percent: 50))
        #expect(unknown.title.hasPrefix(fallback))
    }

    @Test func budgetProjections() async {
        let over = await narrate(.projectedOverBudget(projected: ron(2500), limit: ron(2000)))
        #expect(over.tone == .warning)
        #expect(over.text.contains("2.500,00 lei") && over.text.contains("2.000,00 lei"))
        let under = await narrate(.projectedUnderBudget(projected: ron(1500), limit: ron(2000)))
        #expect(under.tone == .positive)
    }

    @Test func topMerchantAndBiggestExpenseAreNeutral() async {
        let top = await narrate(.topMerchant(merchantID: UUID(), name: "Magazin Test", total: ron(400), count: 6))
        #expect(top.tone == .neutral)
        #expect(top.text.contains("Magazin Test") && top.text.contains("400,00 lei") && top.text.contains("6"))
        let big = await narrate(.biggestExpense(amount: ron(900), date: Date(timeIntervalSince1970: 0), categoryID: nil, merchantName: "Service Test"))
        #expect(big.tone == .neutral)
        #expect(big.text.contains("900,00 lei") && big.text.contains("Service Test"))
    }

    @Test func weekendShareIsNeutral() async {
        let n = await narrate(.weekendShare(percent: 52))
        #expect(n.tone == .neutral)
        #expect(n.title.contains("52") && n.text.contains("52%"))
    }

    @Test func totalChangeToneFollowsDirection() async {
        let up = await narrate(.totalChange(current: ron(1200), previous: ron(1000), percent: 20))
        #expect(up.tone == .warning)
        let down = await narrate(.totalChange(current: ron(800), previous: ron(1000), percent: 20))
        #expect(down.tone == .positive)
    }

    @Test func orderIsPreserved() async {
        let insights = [
            Insight(kind: .weekendShare(percent: 50), score: 1),
            Insight(kind: .projectedOverBudget(projected: ron(10), limit: ron(5)), score: 9),
            Insight(kind: .totalChange(current: ron(2), previous: ron(1), percent: 100), score: 5)
        ]
        let out = await TemplateInsightNarrator().narrate(insights, categoryNames: [:])
        #expect(out.map(\.id) == insights.map(\.id))
    }

    @Test func validatorAcceptsWhenNumbersPreserved() {
        let t = "Ai cheltuit 1.350,00 lei pe Mâncare, față de 1.000,00 lei luna trecută (+35%)."
        #expect(InsightTextValidator.accepts(rewritten: "Mâncarea a urcat cu 35%: 1.350,00 lei acum, 1.000,00 lei înainte.", template: t))
    }

    @Test func validatorRejectsChangedMissingOrBadText() {
        let t = "Ai cheltuit 1.350,00 lei pe Mâncare, față de 1.000,00 lei luna trecută (+35%)."
        #expect(!InsightTextValidator.accepts(rewritten: "Ai cheltuit 1.300,00 lei, cu 35% mai mult, față de 1.000,00 lei.", template: t))
        #expect(!InsightTextValidator.accepts(rewritten: "Cheltuieli mai mari la mâncare.", template: t))
        #expect(!InsightTextValidator.accepts(rewritten: "   ", template: t))
        #expect(!InsightTextValidator.accepts(rewritten: String(repeating: "a", count: 400), template: "Nimic"))
        // 135% nu înlocuiește 35%.
        #expect(!InsightTextValidator.accepts(rewritten: "1.350,00 lei și 1.000,00 lei, 135%.", template: t))
        // Un număr inventat de model (în plus față de șablon) → respins.
        #expect(!InsightTextValidator.accepts(rewritten: "Mâncarea a urcat cu 35%: 1.350,00 lei față de 1.000,00 lei, cam 50% din buget.", template: t))
    }

    @Test func numberTokenExtraction() {
        #expect(InsightTextValidator.numberTokens(in: "1.234,56 lei, 35% în 6 zile.") == ["1.234,56", "35", "6"])
    }
}
