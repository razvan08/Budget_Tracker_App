// fixtures: mărci reale permise — testează recunoașterea lanțurilor reale (euristică/normalizare comercianți)
import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("TransactionLogger")
struct TransactionLoggerTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeStack() throws -> (container: ModelContainer, context: ModelContext, logger: TransactionLogger) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        return (container, context, TransactionLogger(context: context))
    }

    private func transactions(_ ctx: ModelContext) throws -> [BudgetTransaction] {
        try ctx.fetch(FetchDescriptor<BudgetTransaction>())
    }

    @Test func validAmountWithNewMerchantIsPendingWithoutCategory() throws {
        let (container, ctx, logger) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let result = try logger.log(amountText: "45,99 RON", merchantText: "Lidl", card: nil, now: now)
        guard case .logged(_, let amount, let merchantName, let categoryName, let status) = result else {
            Issue.record("așteptat .logged"); return
        }
        #expect(amount == Money(minorUnits: 4_599))
        #expect(merchantName == "Lidl")
        #expect(categoryName == nil)
        #expect(status == .pending)
        let all = try transactions(ctx)
        #expect(all.count == 1)
        #expect(all[0].amountMinor == 4_599)
        #expect(all[0].amountBaseMinor == 4_599)
        #expect(all[0].category == nil)
        #expect(all[0].source == .applePay)
        #expect(all[0].status == .pending)
        #expect(all[0].merchant?.canonicalName == "Lidl")
        #expect(try ctx.fetch(FetchDescriptor<BudgetMerchant>()).count == 1)
    }

    @Test func knownMerchantWithDefaultCategoryIsConfirmed() throws {
        let (container, ctx, logger) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let category = BudgetCategory(name: "Supermarket")
        ctx.insert(category)
        let merchant = BudgetMerchant(canonicalName: "Lidl", aliases: ["Lidl Discount"])
        ctx.insert(merchant)
        merchant.defaultCategory = category
        try ctx.save()

        let result = try logger.log(amountText: "€12.50", merchantText: "LIDL Discount", card: "Visa 1234", now: now)
        guard case .logged(_, let amount, let merchantName, let categoryName, let status) = result else {
            Issue.record("așteptat .logged"); return
        }
        #expect(amount == Money(minorUnits: 1_250, currency: .eur))
        #expect(merchantName == "Lidl")
        #expect(categoryName == "Supermarket")
        #expect(status == .confirmed)
        let all = try transactions(ctx)
        #expect(all.count == 1)
        #expect(all[0].currency == "EUR")
        #expect(all[0].category?.id == category.id)
        #expect(all[0].merchant?.id == merchant.id)
        #expect(try ctx.fetch(FetchDescriptor<BudgetMerchant>()).count == 1)
    }

    @Test func duplicateWithinTenMinutesIsNotSaved() throws {
        let (container, ctx, logger) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        _ = try logger.log(amountText: "45,99 RON", merchantText: "Lidl", card: nil, now: now)
        let second = try logger.log(amountText: "45.99", merchantText: "LIDL", card: nil, now: now.addingTimeInterval(300))
        #expect(second == .duplicate)
        #expect(try transactions(ctx).count == 1)
    }

    @Test func sameAmountAfterTenMinutesIsNotDuplicate() throws {
        let (container, ctx, logger) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        _ = try logger.log(amountText: "45,99", merchantText: "Lidl", card: nil, now: now)
        let later = try logger.log(amountText: "45,99", merchantText: "Lidl", card: nil, now: now.addingTimeInterval(601))
        #expect(later != .duplicate)
        #expect(try transactions(ctx).count == 2)
    }

    @Test func unparsableAmountIsPendingWithRawTextInNote() throws {
        let (container, ctx, logger) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let result = try logger.log(amountText: "abc", merchantText: "Lidl", card: nil, now: now)
        guard case .logged(_, let amount, _, _, let status) = result else {
            Issue.record("așteptat .logged"); return
        }
        #expect(amount == nil)
        #expect(status == .pending)
        let all = try transactions(ctx)
        #expect(all.count == 1)
        #expect(all[0].amountMinor == 0)
        #expect(all[0].amountBaseMinor == 0)
        #expect(all[0].status == .pending)
        #expect(all[0].note == "abc")
    }

    @Test func cardIsStoredAsCardLabel() throws {
        let (container, ctx, logger) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        _ = try logger.log(amountText: "10 RON", merchantText: "Kaufland", card: "  Mastercard 9876 ", now: now)
        #expect(try transactions(ctx).first?.cardLabel == "Mastercard 9876")
    }

    @Test func cardLabelIsLimitedTo40Characters() throws {
        let (container, ctx, logger) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        _ = try logger.log(amountText: "10 RON", merchantText: "Kaufland", card: String(repeating: "A", count: 100), now: now)
        #expect(try transactions(ctx).first?.cardLabel?.count == 40)
    }

    @Test func emptyMerchantIsPendingWithoutMerchant() throws {
        let (container, ctx, logger) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let result = try logger.log(amountText: "10 RON", merchantText: "  ", card: nil, now: now)
        guard case .logged(_, _, let merchantName, _, let status) = result else {
            Issue.record("așteptat .logged"); return
        }
        #expect(merchantName == nil)
        #expect(status == .pending)
        let all = try transactions(ctx)
        #expect(all[0].merchant == nil)
        #expect(try ctx.fetch(FetchDescriptor<BudgetMerchant>()).isEmpty)
    }

    @Test func intentMessagesAreFriendly() {
        let pending = TransactionLogResult.logged(id: UUID(), amount: Money(minorUnits: 4_599), merchantName: "Lidl",
                                                  categoryName: nil, status: .pending)
        #expect(LogTransactionIntent.message(for: pending).hasSuffix("45,99 lei · Lidl"))
        let confirmed = TransactionLogResult.logged(id: UUID(), amount: Money(minorUnits: 4_599), merchantName: "Lidl",
                                                    categoryName: "Supermarket", status: .confirmed)
        #expect(LogTransactionIntent.message(for: confirmed) == "45,99 lei · Lidl → Supermarket")
        #expect(!LogTransactionIntent.message(for: .duplicate).isEmpty)  // text localizat: nu comparăm literal
    }
}
