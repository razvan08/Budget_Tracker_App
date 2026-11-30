import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("ReceiptStore")
struct ReceiptStoreTests {
    private static let day = Date(timeIntervalSince1970: 1_700_000_000)

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return cal
    }

    private func makeStack() throws -> (container: ModelContainer, context: ModelContext, store: ReceiptStore) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        return (container, context, ReceiptStore(context: context))
    }

    private func line(_ name: String, minor: Int64, quantity: Decimal = 1) -> ReceiptLine {
        ReceiptLine(rawName: name, quantity: quantity, lineTotal: Money(minorUnits: minor))
    }

    private func input(
        lines: [ReceiptLine], total: Int64 = 2_000, merchant: String = "Magazin Test",
        date: Date = ReceiptStoreTests.day, category: UUID? = nil
    ) -> ReceiptDraftInput {
        ReceiptDraftInput(
            merchantName: merchant, date: date, total: Money(minorUnits: total), lines: lines,
            ocrText: "text sintetic", imageFileName: nil, categoryID: category)
    }

    private func milkLines() -> [ReceiptLine] {
        [line("LAPTE DEMO 1.5% 1L", minor: 899), line("PAINE ALBA", minor: 350, quantity: 2)]
    }

    @Test func createNewStoresTransactionReceiptItemsProductsAndPrices() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let cat = BudgetCategory(name: "Alimente")
        ctx.insert(cat)
        let id = try store.save(input(lines: milkLines(), total: 1_249, category: cat.id), link: .createNew)

        let txs = try ctx.fetch(FetchDescriptor<BudgetTransaction>())
        #expect(txs.count == 1)
        let tx = try #require(txs.first)
        #expect(tx.source == TransactionSource.receipt)
        #expect(tx.status == TransactionStatus.confirmed)
        #expect(tx.amountMinor == 1_249)
        #expect(tx.category?.id == cat.id)
        #expect(tx.merchant?.canonicalName == "Magazin Test")

        let receipts = try ctx.fetch(FetchDescriptor<BudgetReceipt>())
        let receipt = try #require(receipts.first)
        #expect(receipt.id == id)
        #expect(receipt.transaction?.id == tx.id)
        #expect(receipt.items.count == 2)
        #expect(try ctx.fetch(FetchDescriptor<BudgetProduct>()).count == 2)
        let points = try ctx.fetch(FetchDescriptor<BudgetPricePoint>())
        #expect(points.count == 2)
        #expect(points.allSatisfy { $0.merchant?.id == tx.merchant?.id && $0.date == Self.day })

        let bread = try #require(receipt.items.first { $0.rawText == "PAINE ALBA" })
        #expect(bread.totalMinor == 350)
        #expect(bread.unitPriceMinor == 175)
        #expect(bread.quantity == 2)
        #expect(bread.category?.id == cat.id)
        #expect(bread.product != nil)
    }

    @Test func existingLinksAndConfirmsPendingTransaction() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let cat = BudgetCategory(name: "Alimente")
        ctx.insert(cat)
        let pending = BudgetTransaction(
            amountMinor: 2_000, date: Self.day, source: .applePay, status: .pending)
        ctx.insert(pending)
        try ctx.save()

        let id = try store.save(input(lines: milkLines(), category: cat.id), link: .existing(pending.id))
        #expect(pending.status == TransactionStatus.confirmed)
        #expect(pending.category?.id == cat.id)
        #expect(pending.receipt?.id == id)
        #expect(try ctx.fetch(FetchDescriptor<BudgetTransaction>()).count == 1)
    }

    @Test func existingAlreadyLinkedIsRefusedWithoutSideEffects() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let id = try store.save(input(lines: milkLines()), link: .createNew)
        let tx = try #require(try ctx.fetch(FetchDescriptor<BudgetTransaction>()).first)

        #expect(throws: ReceiptStoreError.alreadyLinked) {
            try store.save(input(lines: milkLines()), link: .existing(tx.id))
        }
        let receipts = try ctx.fetch(FetchDescriptor<BudgetReceipt>())
        #expect(receipts.count == 1)
        #expect(receipts.first?.id == id)
        #expect(try ctx.fetch(FetchDescriptor<BudgetPricePoint>()).count == 2)
    }

    @Test func sameProductAcrossReceiptsReusesProduct() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        try store.save(input(lines: [line("LAPTE DEMO 1.5% 1L", minor: 899)], total: 899), link: .createNew)
        try store.save(input(lines: [line("LAPTE DEMO 1.5% 1000ML", minor: 929)], total: 929), link: .createNew)

        let products = try ctx.fetch(FetchDescriptor<BudgetProduct>())
        #expect(products.count == 1)
        #expect(products.first?.pricePoints.count == 2)
        #expect(try ctx.fetch(FetchDescriptor<BudgetPricePoint>()).count == 2)
        #expect(try ctx.fetch(FetchDescriptor<BudgetReceiptItem>()).count == 2)
    }

    @Test func deleteKeepsTransactionAndProductButRemovesItemsAndPrices() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let first = try store.save(input(lines: milkLines()), link: .createNew)
        try store.save(input(lines: [line("LAPTE DEMO 1.5% 1L", minor: 929)], total: 929), link: .createNew)

        try store.delete(receiptID: first)
        #expect(try ctx.fetch(FetchDescriptor<BudgetReceipt>()).count == 1)
        #expect(try ctx.fetch(FetchDescriptor<BudgetReceiptItem>()).count == 1)
        #expect(try ctx.fetch(FetchDescriptor<BudgetTransaction>()).count == 2)
        #expect(try ctx.fetch(FetchDescriptor<BudgetProduct>()).count == 2)
        let points = try ctx.fetch(FetchDescriptor<BudgetPricePoint>())
        #expect(points.count == 1)
        #expect(points.first?.unitPriceMinor == 929)
    }

    @Test func matchSuggestionFindsPreviousDayAndExcludesLinked() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let cal = calendar
        let receiptDay = cal.startOfDay(for: Self.day)
        let previous = try #require(cal.date(byAdding: .day, value: -1, to: receiptDay))
        let free = BudgetTransaction(amountMinor: 2_000, date: previous, source: .applePay, status: .pending)
        ctx.insert(free)
        try ctx.save()

        let draft = input(lines: milkLines(), date: receiptDay.addingTimeInterval(3_600))
        let match = try store.matchSuggestion(for: draft, calendar: cal)
        #expect(match?.candidate.id == free.id)

        try store.save(draft, link: .existing(free.id))
        #expect(try store.matchSuggestion(for: draft, calendar: cal) == nil)
    }

    @Test func invalidTotalIsRejected() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        #expect(throws: ReceiptStoreError.invalidTotal) {
            try store.save(input(lines: milkLines(), total: 0), link: .createNew)
        }
        #expect(try ctx.fetch(FetchDescriptor<BudgetReceipt>()).isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<BudgetTransaction>()).isEmpty)
    }

    @Test func receiptWithoutLinesIsAllowed() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        try store.save(input(lines: []), link: .createNew)
        #expect(try ctx.fetch(FetchDescriptor<BudgetReceipt>()).count == 1)
        #expect(try ctx.fetch(FetchDescriptor<BudgetReceiptItem>()).isEmpty)
    }

    @Test func matchSuggestionExcludesDayPlusTwoAndNegativeAmounts() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let cal = calendar
        let receiptDay = cal.startOfDay(for: Self.day)
        let later = try #require(cal.date(byAdding: .day, value: 2, to: receiptDay))
        ctx.insert(BudgetTransaction(amountMinor: 2_000, date: later, source: .applePay, status: .confirmed))
        ctx.insert(BudgetTransaction(amountMinor: -2_000, date: receiptDay, source: .manual, status: .confirmed))
        try ctx.save()
        let draft = input(lines: milkLines(), date: receiptDay.addingTimeInterval(3_600))
        #expect(try store.matchSuggestion(for: draft, calendar: cal) == nil)
    }

    @Test func missingTransactionAndReceiptAreReported() throws {
        let (container, _, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        #expect(throws: ReceiptStoreError.transactionNotFound) {
            try store.save(input(lines: milkLines()), link: .existing(UUID()))
        }
        #expect(throws: ReceiptStoreError.receiptNotFound) {
            try store.delete(receiptID: UUID())
        }
    }

    @Test func unknownProductOnTwoReceiptsStaysOneProduct() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        try store.save(input(lines: [line("ZORZOANE XYQ", minor: 500)], total: 500), link: .createNew)
        try store.save(input(lines: [line("ZORZOANE XYQ", minor: 520)], total: 520), link: .createNew)
        #expect(try ctx.fetch(FetchDescriptor<BudgetProduct>()).count == 1)
        #expect(try ctx.fetch(FetchDescriptor<BudgetPricePoint>()).count == 2)
    }

    @Test func existingLinkFillsMissingMerchant() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        let tx = BudgetTransaction(amountMinor: 2_000, date: Self.day, source: .applePay, status: .pending)
        ctx.insert(tx)
        try ctx.save()
        try store.save(input(lines: milkLines()), link: .existing(tx.id))
        #expect(tx.merchant?.canonicalName == "Magazin Test")
    }

    @Test func lineWithoutUsableNameHasNoProductOrPrice() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        try store.save(input(lines: [line("", minor: 500)], total: 500), link: .createNew)
        let items = try ctx.fetch(FetchDescriptor<BudgetReceiptItem>())
        #expect(items.count == 1)
        #expect(items.first?.product == nil)
        #expect(try ctx.fetch(FetchDescriptor<BudgetProduct>()).isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<BudgetPricePoint>()).isEmpty)
    }

    @Test func deleteRemovesPricePointsEvenWithoutItemProduct() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        var draft = input(lines: milkLines())
        draft.imageFileName = "bon-sintetic.heic"
        let id = try store.save(draft, link: .createNew)
        let items = try ctx.fetch(FetchDescriptor<BudgetReceiptItem>())
        for item in items { item.product = nil }
        try ctx.save()

        let fileName = try store.delete(receiptID: id)
        #expect(fileName == "bon-sintetic.heic")
        #expect(try ctx.fetch(FetchDescriptor<BudgetPricePoint>()).isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<BudgetTransaction>()).count == 1)
    }

    // MARK: - Aliasuri (ADR-0004)

    @Test func scanAfterRenameMatchesExistingProductViaAlias() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        try store.save(input(lines: [line("LAPTE DEMO 1.5% 1L", minor: 899)], total: 899), link: .createNew)
        let product = try #require(try ctx.fetch(FetchDescriptor<BudgetProduct>()).first)
        let renamed = try ProductStore(context: ctx).rename(product.id, canonicalName: "Lapte Alfa", variant: nil)
        #expect(renamed == .renamed)

        try store.save(input(lines: [line("LAPTE DEMO 1.5% 1L", minor: 920)], total: 920), link: .createNew)
        let products = try ctx.fetch(FetchDescriptor<BudgetProduct>())
        #expect(products.count == 1)
        #expect(products.first?.pricePoints.count == 2)
    }

    @Test func scanAfterMergeMatchesTargetWithoutNewProduct() throws {
        let (container, ctx, store) = try makeStack()
        defer { withExtendedLifetime(container) {} }
        try store.save(input(lines: milkLines(), total: 1_249), link: .createNew)
        let products = try ctx.fetch(FetchDescriptor<BudgetProduct>())
        #expect(products.count == 2)
        // Normalizatorul poate pune diacritice („Pâine”): comparație fără diacritice.
        let bread = try #require(products.first {
            $0.canonicalName.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains("paine")
        })
        let milk = try #require(products.first { $0.id != bread.id })
        let productStore = ProductStore(context: ctx, premergeSnapshot: {})
        try productStore.merge(sources: [bread.id], into: milk.id)

        try store.save(input(lines: [line("PAINE ALBA", minor: 360)], total: 360), link: .createNew)
        let after = try ctx.fetch(FetchDescriptor<BudgetProduct>())
        #expect(after.count == 1)
        #expect(after.first?.id == milk.id)
        #expect(milk.pricePoints.count == 3)
    }
}
