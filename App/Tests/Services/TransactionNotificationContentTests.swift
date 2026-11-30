// fixtures: mărci reale permise — fixture istoric, anterior regulii — de convertit la nume inventate (ROADMAP M7)
import BudgetCore
import Foundation
import Testing
@testable import Budget

@Suite("TransactionNotificationContent")
struct TransactionNotificationContentTests {
    private let id = UUID()
    private let amount = Money(minorUnits: 4599, currency: .ron)

    @Test func confirmed() throws {
        let draft = try #require(TransactionNotificationContent.make(
            for: .logged(id: id, amount: amount, merchantName: "Lidl", categoryName: "Supermarket", status: .confirmed)))
        #expect(draft.title == "45,99 lei · Lidl")
        #expect(draft.body == "→ Supermarket")
        #expect(draft.categoryIdentifier == "TRANSACTION_LOGGED")
        #expect(draft.userInfo == ["txID": id.uuidString])
    }

    @Test func pending() throws {
        let draft = try #require(TransactionNotificationContent.make(
            for: .logged(id: id, amount: amount, merchantName: "Lidl", categoryName: nil, status: .pending)))
        #expect(draft.title.hasSuffix("45,99 lei · Lidl"))
        #expect(draft.categoryIdentifier == "TRANSACTION_LOGGED")  // fără categorie: nu e confirmabilă
        #expect(draft.userInfo["txID"] == id.uuidString)
    }

    @Test func pendingWithCategoryIsConfirmable() throws {
        let draft = try #require(TransactionNotificationContent.make(
            for: .logged(id: id, amount: amount, merchantName: "Lidl", categoryName: "Supermarket", status: .pending)))
        #expect(draft.categoryIdentifier == "TRANSACTION_PENDING")
    }

    @Test func pendingWithoutMerchant() throws {
        let draft = try #require(TransactionNotificationContent.make(
            for: .logged(id: id, amount: amount, merchantName: nil, categoryName: nil, status: .pending)))
        #expect(draft.title.hasSuffix("45,99 lei"))
        #expect(!draft.title.contains("·"))
    }

    @Test func unreadAmount() throws {
        let draft = try #require(TransactionNotificationContent.make(
            for: .logged(id: id, amount: nil, merchantName: "Lidl", categoryName: nil, status: .pending)))
        #expect(!draft.title.isEmpty)
        #expect(!draft.title.contains("lei"))
        #expect(draft.categoryIdentifier == "TRANSACTION_LOGGED")  // fără „Confirmă”: suma lipsește
    }

    @Test func duplicateHasNoNotification() {
        #expect(TransactionNotificationContent.make(for: .duplicate) == nil)
    }
}
