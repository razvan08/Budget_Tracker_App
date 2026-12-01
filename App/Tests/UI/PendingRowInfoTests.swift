import BudgetCore
import Foundation
import SwiftData
import Testing

@testable import Budget

@MainActor
struct PendingRowInfoTests {
    @Test func recurringSourceIsSubscription() {
        let tx = BudgetTransaction(amountMinor: 4_599, source: .recurring, status: .pending)
        #expect(PendingRowInfo.isSubscription(tx))
        #expect(!PendingRowInfo.isSubscription(BudgetTransaction(amountMinor: 100, source: .applePay, status: .pending)))
    }

    @Test func noteShownOnlyWhenAmountReadAndNonEmpty() {
        let dup = BudgetTransaction(amountMinor: 4_599, status: .pending, note: " Posibilă dublură cu abonamentul ")
        #expect(PendingRowInfo.note(dup) == "Posibilă dublură cu abonamentul")
        #expect(PendingRowInfo.note(BudgetTransaction(amountMinor: 4_599, status: .pending, note: "  ")) == nil)
        #expect(PendingRowInfo.note(BudgetTransaction(amountMinor: 0, status: .pending, note: "12,50 EUR")) == nil)
    }
}
