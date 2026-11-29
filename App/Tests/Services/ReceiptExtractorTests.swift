import BudgetCore
import Foundation
import Testing
@testable import Budget

private struct FakeModel: ReceiptModelExtracting {
    let result: ExtractedReceipt?
    func extract(ocrText: String) async -> ExtractedReceipt? { result }
}

@Suite("ReceiptExtractor")
struct ReceiptExtractorTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    /// Text OCR sintetic, parsabil euristic: total 12,49.
    private let syntheticOCR = "MAGAZIN TEST SRL\nPAINE ALBA 4,50 A\nLAPTE 7,99 B\nTOTAL 12,49"

    private func item(_ name: String, _ total: String, qty: String? = nil) -> ExtractedItem {
        ExtractedItem(rawName: name, quantity: qty, lineTotal: total)
    }

    @Test func missingModelFallsBackToHeuristic() async {
        let result = await ReceiptExtractor(model: nil).extract(ocrText: syntheticOCR, calendar: calendar)
        #expect(result.source == .heuristic)
        #expect(result.draft.lines.count == 2)
        #expect(result.draft.validation == .ok)
    }

    @Test func modelFailureFallsBackToHeuristic() async {
        let result = await ReceiptExtractor(model: FakeModel(result: nil)).extract(ocrText: syntheticOCR, calendar: calendar)
        #expect(result.source == .heuristic)
        #expect(result.draft.total?.minorUnits == 1249)
    }

    @Test func emptyModelResultFallsBackToHeuristic() async {
        let empty = ExtractedReceipt(merchant: "X", date: nil, total: "12,49", items: [])
        let result = await ReceiptExtractor(model: FakeModel(result: empty)).extract(ocrText: syntheticOCR, calendar: calendar)
        #expect(result.source == .heuristic)
    }

    @Test func modelMismatchWithGoodHeuristicFallsBack() async {
        let bad = ExtractedReceipt(
            merchant: "X", date: nil, total: "20,00", items: [item("PAINE", "4,50"), item("LAPTE", "7,99")])
        let result = await ReceiptExtractor(model: FakeModel(result: bad)).extract(ocrText: syntheticOCR, calendar: calendar)
        #expect(result.source == .heuristic)
        #expect(result.draft.validation == .ok)
    }

    @Test func modelMismatchIsKeptWhenHeuristicIsNotOk() async {
        let bad = ExtractedReceipt(
            merchant: "X", date: nil, total: "20,00", items: [item("PAINE", "4,50"), item("LAPTE", "7,99")])
        let result = await ReceiptExtractor(model: FakeModel(result: bad)).extract(ocrText: "zgomot fara sens", calendar: calendar)
        #expect(result.source == .model)
        if case .mismatch = result.draft.validation {} else { Issue.record("așteptat mismatch") }
    }

    @Test func missingMerchantIsFilledFromHeuristic() async {
        let raw = ExtractedReceipt(
            merchant: "", date: nil, total: "12,49", items: [item("PAINE", "4,50"), item("LAPTE", "7,99")])
        let result = await ReceiptExtractor(model: FakeModel(result: raw)).extract(ocrText: syntheticOCR, calendar: calendar)
        #expect(result.source == .model)
        #expect(result.draft.merchantName == "MAGAZIN TEST SRL")
    }

}
