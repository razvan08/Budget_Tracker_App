import Foundation
import Testing
@testable import Budget

@Suite("NotificationTap")
struct NotificationTapTests {
    private let id = UUID()
    private let def = "com.apple.UNNotificationDefaultActionIdentifier"

    private func parse(_ action: String, category: String = "TRANSACTION_LOGGED", tx: String? = nil) -> NotificationTap {
        NotificationTap.parse(actionIdentifier: action, categoryIdentifier: category, requestIdentifier: "req", txIDString: tx)
    }

    @Test func defaultTapOpensTransaction() {
        #expect(parse(def, tx: id.uuidString) == .open(txID: id))
    }

    @Test func changeCategoryOpens() {
        #expect(parse("CHANGE_CATEGORY", tx: id.uuidString) == .open(txID: id))
    }

    @Test func confirmCarriesIdentifier() {
        #expect(parse("CONFIRM", tx: id.uuidString) == .confirm(txID: id, identifier: "req"))
    }

    @Test func budgetAlertWinsOverAction() {
        #expect(parse(def, category: "BUDGET_ALERT") == .budgetAlert)
    }

    @Test func missingOrInvalidTxIDIsNil() {
        #expect(parse(def) == .open(txID: nil))
        #expect(parse(def, tx: "nu-e-uuid") == .open(txID: nil))
    }

    @Test func unknownActionIgnored() {
        #expect(parse("com.apple.UNNotificationDismissActionIdentifier") == .ignore)
    }
}
