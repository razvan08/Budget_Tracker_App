import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("ReceiptReviewModel")
struct ReceiptReviewModelTests {
    private let day = Date(timeIntervalSince1970: 1_700_000_000)
    private let calendar = Calendar(identifier: .gregorian)

    private func makeContext() throws -> ModelContext {
        let container = try PersistenceController.makeContainer(inMemory: true)
        return container.mainContext
    }

    private func result(merchant: String? = "Magazin Test") -> ReceiptScanResult {
        let lines = [
            ReceiptLine(rawName: "Lapte", lineTotal: Money(minorUnits: 1_000)),
            ReceiptLine(rawName: "Pâine", lineTotal: Money(minorUnits: 500)),
        ]
        let draft = ParsedReceiptDraft(
            merchantName: merchant, date: day, total: Money(minorUnits: 1_500), lines: lines,
            validation: .ok)
        return ReceiptScanResult(draft: draft, ocrText: "ocr sintetic", firstPage: nil, source: .heuristic)
    }

    private func makeModel(_ context: ModelContext, merchant: String? = "Magazin Test") -> ReceiptReviewModel {
        ReceiptReviewModel(result: result(merchant: merchant), context: context, calendar: calendar)
    }

    private func insertTransaction(_ context: ModelContext, merchant: String?) -> UUID {
        let tx = BudgetTransaction(amountMinor: 1_500, date: day, rawMerchant: merchant)
        context.insert(tx)
        try? context.save()
        return tx.id
    }

    @Test func validationFollowsEdits() throws {
        let model = makeModel(try makeContext())
        #expect(model.validation == .ok)
        #expect(!model.hasEdits)

        model.lines[1].totalText = "7,00"
        let expected = ReceiptValidation.mismatch(
            linesSum: Money(minorUnits: 1_700), total: Money(minorUnits: 1_500))
        #expect(model.validation == expected)
        #expect(model.isMismatch)
        #expect(model.hasEdits)

        model.totalText = "17,00"
        #expect(model.validation == .ok)
        model.lines.removeAll()
        #expect(model.validation == .noLines)
        model.addLine()
        #expect(model.validation == .noLines)
    }

    @Test func missingTotalBlocksSave() throws {
        let model = makeModel(try makeContext())
        model.totalText = ""
        #expect(model.validation == .missingTotal)
        #expect(!model.canSave)
        #expect(model.makeInput(imageFileName: nil) == nil)
    }

    @Test func highConfidenceLinksByDefault() throws {
        let context = try makeContext()
        let id = insertTransaction(context, merchant: "Magazin Test")
        let model = makeModel(context)
        #expect(model.match?.confidence == .high)
        #expect(model.linkEnabled)
        #expect(model.link == .existing(id))
        model.linkEnabled = false
        #expect(model.link == .createNew)
    }

    @Test func lowConfidenceStartsUnlinked() throws {
        let context = try makeContext()
        let id = insertTransaction(context, merchant: nil)
        let model = makeModel(context)
        #expect(model.match?.confidence == .low)
        #expect(!model.linkEnabled)
        #expect(model.link == .createNew)
        model.linkEnabled = true
        #expect(model.link == .existing(id))
    }

    @Test func matchRecomputesWhenTotalChanges() throws {
        let context = try makeContext()
        _ = insertTransaction(context, merchant: "Magazin Test")
        let model = makeModel(context)
        #expect(model.match != nil)
        model.totalText = "99,00"
        model.refreshMatch()
        #expect(model.match == nil)
        #expect(model.link == .createNew)
        model.totalText = "15,00"
        model.refreshMatch()
        #expect(model.match?.confidence == .high)
        #expect(model.linkEnabled)
    }

    @Test func buildsDraftInput() throws {
        let model = makeModel(try makeContext())
        let category = UUID()
        model.merchant = "  Magazin Nou  "
        model.categoryID = category
        model.lines[0].name = "Lapte 1L"
        model.lines[1].quantityText = "2"
        let input = model.makeInput(imageFileName: "x.jpg")
        #expect(input?.merchantName == "Magazin Nou")
        #expect(input?.total == Money(minorUnits: 1_500))
        #expect(input?.categoryID == category)
        #expect(input?.imageFileName == "x.jpg")
        #expect(input?.ocrText == "ocr sintetic")
        #expect(input?.lines.map(\.rawName) == ["Lapte 1L", "Pâine"])
        #expect(input?.lines[1].quantity == 2)
        #expect(input?.lines[1].lineTotal == Money(minorUnits: 500))
    }

    @Test func savePersistsReceipt() throws {
        let context = try makeContext()
        let model = makeModel(context)
        #expect(model.save())
        #expect(model.errorMessage == nil)
        let receipts = try context.fetch(FetchDescriptor<BudgetReceipt>())
        #expect(receipts.count == 1)
    }

    @Test func linkedPaymentIsNotOfferedAgain() throws {
        let context = try makeContext()
        _ = insertTransaction(context, merchant: "Magazin Test")
        let first = makeModel(context)
        #expect(first.save())
        let second = makeModel(context)
        second.linkEnabled = true
        #expect(second.match == nil)
        #expect(second.link == .createNew)
    }
}
