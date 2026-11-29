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

    @Test func modelResultIsConvertedWithAmountParser() async {
        let raw = ExtractedReceipt(
            merchant: " Magazin Test ", date: "2026-03-14", total: "20,49",
            items: [item("MERE", "12,50", qty: "0,512"), item("PAINE", "7.99", qty: "1")])
        let extractor = ReceiptExtractor(model: FakeModel(result: raw))
        let result = await extractor.extract(ocrText: syntheticOCR, calendar: calendar)

        #expect(result.source == .model)
        #expect(result.draft.merchantName == "Magazin Test")
        #expect(result.draft.total?.minorUnits == 2049)
        #expect(result.draft.lines.map(\.lineTotal.minorUnits) == [1250, 799])
        #expect(result.draft.lines[0].quantity == Decimal(string: "0.512"))
        #expect(result.draft.lines[0].unit == .kg)
        #expect(result.draft.lines[1].unit == .piece)
        #expect(result.draft.validation == .ok)
        let parts = calendar.dateComponents([.year, .month, .day], from: result.draft.date ?? .distantPast)
        #expect(parts.year == 2026 && parts.month == 3 && parts.day == 14)
    }

    @Test func discountLineReducesPreviousLine() async {
        let raw = ExtractedReceipt(
            merchant: "X", date: nil, total: "8,00",
            items: [item("CAFEA", "10,00"), item("REDUCERE", "-2,00")])
        let result = await ReceiptExtractor(model: FakeModel(result: raw)).extract(ocrText: "", calendar: calendar)
        #expect(result.source == .model)
        #expect(result.draft.lines.count == 1)
        #expect(result.draft.lines[0].lineTotal.minorUnits == 800)
        #expect(result.draft.lines[0].discount?.minorUnits == 200)
        #expect(result.draft.validation == .ok)
    }

    @Test func ignoredAndUnparseableItemsAreDropped() {
        let raw = ExtractedReceipt(
            merchant: "", date: "2026-02-31", total: "x",
            items: [item("TVA B 19%", "1,28"), item("APA", "n/a"), item("SUC", "3,00")])
        let draft = ReceiptExtractor.draft(from: raw, calendar: calendar)
        #expect(draft.lines.map(\.rawName) == ["SUC"])
        #expect(draft.merchantName == nil)
        #expect(draft.date == nil)
        #expect(draft.total == nil)
        #expect(draft.validation == .missingTotal)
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

    @Test func longTextIsSplitIntoChunks() {
        let text = (1...100).map { "LINIE SINTETICA NUMARUL \($0)" }.joined(separator: "\n")
        let pieces = ReceiptExtractor.chunks(of: text, maxCharacters: 300)
        #expect(pieces.count > 1)
        #expect(pieces.allSatisfy { $0.count <= 300 })
        #expect(pieces.joined(separator: "\n") == text)
        #expect(ReceiptExtractor.chunks(of: "", maxCharacters: 300).isEmpty)
    }

    @Test func mergeTakesHeaderFromFirstAndTotalFromLast() {
        let a = ExtractedReceipt(merchant: "Alfa", date: "2026-01-02", total: "", items: [item("A", "1,00")])
        let b = ExtractedReceipt(merchant: "", date: nil, total: "3,00", items: [item("B", "2,00")])
        let merged = ReceiptExtractor.merge([a, b])
        #expect(merged.merchant == "Alfa")
        #expect(merged.date == "2026-01-02")
        #expect(merged.total == "3,00")
        #expect(merged.items.count == 2)
    }
}
