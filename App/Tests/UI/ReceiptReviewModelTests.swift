import BudgetCore
import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("ReceiptReviewModel")
struct ReceiptReviewModelTests {
    private static var containers: [ModelContainer] = []
    private let day = Date(timeIntervalSince1970: 1_700_000_000)
    private let calendar = Calendar(identifier: .gregorian)

    private func makeContext() throws -> ModelContext {
        let container = try PersistenceController.makeContainer(inMemory: true)
        Self.containers.append(container)  // mainContext nu trăiește fără container
        return container.mainContext
    }

    private func result(merchant: String? = "Magazin Test", page: SendableImage? = nil) -> ReceiptScanResult {
        let lines = [
            ReceiptLine(rawName: "Lapte", lineTotal: Money(minorUnits: 1_000)),
            ReceiptLine(rawName: "Pâine", lineTotal: Money(minorUnits: 500)),
        ]
        let draft = ParsedReceiptDraft(
            merchantName: merchant, date: day, total: Money(minorUnits: 1_500), lines: lines,
            validation: .ok)
        return ReceiptScanResult(draft: draft, ocrText: "ocr sintetic", firstPage: page, source: .heuristic)
    }

    private func makeModel(
        _ context: ModelContext, merchant: String? = "Magazin Test", page: SendableImage? = nil,
        imageStore: ReceiptImageStore = ReceiptImageStore()
    ) -> ReceiptReviewModel {
        ReceiptReviewModel(
            result: result(merchant: merchant, page: page), context: context,
            imageStore: imageStore, calendar: calendar)
    }

    private func syntheticPage() throws -> SendableImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let bitmap = CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        let image = try #require(bitmap?.makeImage())
        return SendableImage(image: image)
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

    @Test func doubleSaveCreatesOneReceiptAndOneTransaction() throws {
        let context = try makeContext()
        let model = makeModel(context)
        #expect(model.save())
        #expect(model.save())
        #expect(model.isSaved)
        #expect(try context.fetch(FetchDescriptor<BudgetReceipt>()).count == 1)
        #expect(try context.fetch(FetchDescriptor<BudgetTransaction>()).count == 1)
    }

    @Test func failedSaveDeletesImage() throws {
        let context = try makeContext()
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "receipt-test-" + UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ReceiptImageStore(directory: directory)
        let page = try syntheticPage()
        _ = insertTransaction(context, merchant: "Magazin Test")
        let first = makeModel(context)
        let second = makeModel(context, page: page, imageStore: store)
        #expect(second.link != .createNew)
        #expect(first.save())
        #expect(!second.save())
        #expect(second.errorMessage != nil)
        let left = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        #expect(left.isEmpty)
    }
}
