import BudgetCore
import Testing
@testable import Budget

@Suite("BudgetAccessibility")
struct BudgetAccessibilityTests {
    @Test func remainingValue() {
        let text = BudgetAccessibility.value(progress: 0.65, remaining: Money(minorUnits: 35_000))
        #expect(text == "65% din buget, rămas 350,00 lei")
    }

    @Test func overspentValue() {
        let text = BudgetAccessibility.value(progress: 1.12, remaining: Money(minorUnits: -12_000))
        #expect(text == "112% din buget, depășit cu 120,00 lei")
    }

    @Test func invalidProgressIsZero() {
        #expect(BudgetAccessibility.percent(.nan) == 0)
        #expect(BudgetAccessibility.percent(.infinity) == 0)
        #expect(BudgetAccessibility.percent(-0.4) == 0)
        #expect(BudgetAccessibility.percent(0.5) == 50)
    }
}
