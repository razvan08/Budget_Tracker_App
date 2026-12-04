import Foundation
import Testing

@testable import BudgetCore

@Suite("ReceiptModelMapping")
struct ReceiptModelMappingTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private var now: Date { date(2026, 3, 20) }

    private func item(_ name: String, _ total: String, qty: String? = nil) -> ExtractedItem {
        ExtractedItem(rawName: name, quantity: qty, lineTotal: total)
    }

    private func draft(_ raw: ExtractedReceipt, now: Date? = nil) -> ParsedReceiptDraft {
        ReceiptModelMapping.draft(from: raw, calendar: calendar, now: now ?? self.now)
    }

    @Test func conversionUsesAmountParser() {
        let raw = ExtractedReceipt(
            merchant: " MAGAZIN DEMO SRL ", date: "2026-03-14", total: "20,49",
            items: [item("MERE", "12,50", qty: "0,512"), item("PAINE", "7.99", qty: "1")])
        let result = draft(raw)
        #expect(result.merchantName == "MAGAZIN DEMO SRL")
        #expect(result.total?.minorUnits == 2049)
        #expect(result.lines.map(\.lineTotal.minorUnits) == [1250, 799])
        #expect(result.lines[0].quantity == Decimal(string: "0.512"))
        #expect(result.lines[0].unit == .kg)
        #expect(result.lines[1].unit == .piece)
        #expect(result.validation == .ok)
        let parts = calendar.dateComponents([.year, .month, .day], from: result.date ?? .distantPast)
        #expect(parts.year == 2026 && parts.month == 3 && parts.day == 14)
    }

    @Test func romanianAmountWithCurrency() {
        let raw = ExtractedReceipt(merchant: "PIATA TEST 2341", date: nil, total: "45,99 RON", items: [item("ȘUNCĂ", "45,99")])
        let result = draft(raw)
        #expect(result.total?.minorUnits == 4599)
        #expect(result.lines.map(\.rawName) == ["ȘUNCĂ"])
        #expect(result.validation == .ok)
    }

    @Test func discountLineReducesPreviousLine() {
        let raw = ExtractedReceipt(
            merchant: "X", date: nil, total: "8,00", items: [item("CAFEA", "10,00"), item("REDUCERE", "-2,00")])
        let result = draft(raw)
        #expect(result.lines.count == 1)
        #expect(result.lines[0].lineTotal.minorUnits == 800)
        #expect(result.lines[0].discount?.minorUnits == 200)
        #expect(result.validation == .ok)
    }

    @Test func trailingMinusIsDiscount() {
        let raw = ExtractedReceipt(
            merchant: "X", date: nil, total: "8,00", items: [item("CAFEA", "10,00"), item("PROMO CAFEA", "2,00-")])
        let result = draft(raw)
        #expect(result.lines.count == 1)
        #expect(result.lines[0].lineTotal.minorUnits == 800)
        #expect(result.lines[0].discount?.minorUnits == 200)
    }

    @Test func labeledDiscountWithPositiveAmountIsDiscount() {
        let raw = ExtractedReceipt(
            merchant: "X", date: nil, total: "8,00", items: [item("CAFEA", "10,00"), item("RABAT", "2,00")])
        #expect(draft(raw).lines[0].lineTotal.minorUnits == 800)
    }

    @Test func discountWithoutPreviousLineIsIgnoredAndValidationFlags() {
        let raw = ExtractedReceipt(merchant: "X", date: nil, total: "8,00", items: [item("REDUCERE", "-2,00")])
        let result = draft(raw)
        #expect(result.lines.isEmpty)
        #expect(result.validation == .noLines)
        #expect(ReceiptModelMapping.needsReview(result.validation))

        let withLine = ExtractedReceipt(
            merchant: "X", date: nil, total: "8,00", items: [item("REDUCERE", "-2,00"), item("CAFEA", "10,00")])
        if case .mismatch = draft(withLine).validation {} else { Issue.record("așteptat mismatch") }
    }

    @Test func ignoredAndUnparseableItemsAreDropped() {
        let raw = ExtractedReceipt(
            merchant: "", date: "2026-02-31", total: "x",
            items: [item("TVA B 19%", "1,28"), item("APA", "n/a"), item("SUC", "3,00")])
        let result = draft(raw)
        #expect(result.lines.map(\.rawName) == ["SUC"])
        #expect(result.merchantName == nil)
        #expect(result.date == nil)
        #expect(result.total == nil)
        #expect(result.validation == .missingTotal)
    }

    @Test(arguments: [
        "BON FISCAL", "NR. BON", "Nr. Bon 123", "CARD", "REST", "NUMERAR", "TOTAL", "SUBTOTAL", "SUB TOTAL",
        "TVA A 19,00%", "CIF RO1234567", "BON FISCAL NR 12",
    ])
    func ignoredPhrases(name: String) {
        let raw = ExtractedReceipt(merchant: "X", date: nil, total: "5,00", items: [item(name, "5,00")])
        #expect(draft(raw).lines.isEmpty)
    }

    @Test(arguments: ["BON BON", "CARD CADOU", "REST ALB", "NUMERAR PRAJITURA", "TOTAL CHOCO"])
    func productsStartingWithIgnoredWordRemain(name: String) {
        // „CARD CADOU”/„REST …”: doar fraza completă e ignorată, nu primul cuvânt.
        let raw = ExtractedReceipt(merchant: "X", date: nil, total: "4,50", items: [item(name, "4,50")])
        let lines = draft(raw).lines
        if name.hasPrefix("TOTAL") {
            #expect(lines.isEmpty)  // „TOTAL …” rămâne ignorat (prefix permis)
        } else if name == "BON BON" {
            #expect(lines.map(\.rawName) == ["BON BON"])
        } else {
            #expect(lines.count == 1)
        }
    }

    @Test func dateInFarFutureIsRejected() {
        func parsed(_ iso: String) -> Date? {
            draft(ExtractedReceipt(merchant: "X", date: iso, total: "1,00", items: [item("A", "1,00")])).date
        }
        #expect(parsed("2026-03-20") != nil)
        #expect(parsed("2026-03-21") != nil)  // până la now + 1 zi
        #expect(parsed("2026-03-22") == nil)
        #expect(parsed("2030-01-01") == nil)
        #expect(parsed("2026-02-31") == nil)
        #expect(parsed("nu-e-data") == nil)
    }

    @Test func absurdAmountIsRejected() {
        let raw = ExtractedReceipt(merchant: "X", date: nil, total: "9999999999,00", items: [item("A", "1,00")])
        #expect(draft(raw).total == nil)
    }

    @Test func needsReviewByValidation() {
        let money = Money(minorUnits: 100)
        #expect(!ReceiptModelMapping.needsReview(.ok))
        #expect(ReceiptModelMapping.needsReview(.missingTotal))
        #expect(ReceiptModelMapping.needsReview(.noLines))
        #expect(ReceiptModelMapping.needsReview(.mismatch(linesSum: money, total: money)))
    }

    @Test func longTextIsSplitIntoChunks() {
        let text = (1...100).map { "LINIE SINTETICA NUMARUL \($0)" }.joined(separator: "\n")
        let pieces = ReceiptModelMapping.chunks(of: text, maxCharacters: 300)
        #expect(pieces.count > 1)
        #expect(pieces.allSatisfy { $0.count <= 300 })
        #expect(pieces.joined(separator: "\n") == text)
        #expect(ReceiptModelMapping.chunks(of: "", maxCharacters: 300).isEmpty)
    }

    @Test func chunksNeverSplitNameFromQuantityLine() {
        let lines = (1...30).flatMap { ["PRODUS SINTETIC \($0)", "1.000 BUC x 7.99 = 7.99 B"] }
        let pieces = ReceiptModelMapping.chunks(of: lines.joined(separator: "\n"), maxCharacters: 120)
        #expect(pieces.count > 1)
        for piece in pieces {
            let first = piece.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            #expect(!(first.first?.isNumber ?? false))
        }
        #expect(pieces.joined(separator: "\n") == lines.joined(separator: "\n"))
    }

    @Test func mergeTakesHeaderFromFirstAndTotalFromLast() {
        let a = ExtractedReceipt(merchant: "Alfa", date: "2026-01-02", total: "", items: [item("A", "1,00")])
        let b = ExtractedReceipt(merchant: "", date: nil, total: "3,00", items: [item("B", "2,00")])
        let merged = ReceiptModelMapping.merge([a, b])
        #expect(merged.merchant == "Alfa")
        #expect(merged.date == "2026-01-02")
        #expect(merged.total == "3,00")
        #expect(merged.items.count == 2)
        #expect(ReceiptModelMapping.merge([]).items.isEmpty)
    }

    // MARK: - Cantitate

    @Test(arguments: [
        ("1", "1"), ("2 BUC", "2"), ("1.000", "1"), ("0,452", "0.452"), ("0.452 kg", "0.452"),
        ("1 BUC x 12,50", "1"), ("1.000 BUC x 12,50", "1"), ("3,000 BUC x 4,00", "3"),
        ("1.000,5", "1000.5"), ("fara numar", "1"), ("0", "1"), ("", "1"),
    ])
    func parseQuantityTakesFirstNumericToken(text: String, expected: String) {
        #expect(ReceiptModelMapping.parseQuantity(text) == Decimal(string: expected))
    }

    @Test func parseQuantityNilIsOne() {
        #expect(ReceiptModelMapping.parseQuantity(nil) == 1)
    }

    @Test func unitPriceExtractedWhenConsistent() {
        let total = Money(minorUnits: 2500)
        let ok = ReceiptModelMapping.parseQuantityAndPrice("2 BUC x 12,50", lineTotal: total)
        #expect(ok.quantity == 2)
        #expect(ok.unitPrice?.minorUnits == 1250)
        let tolerance = ReceiptModelMapping.parseQuantityAndPrice("0,452 kg x 5,53", lineTotal: Money(minorUnits: 250))
        #expect(tolerance.unitPrice?.minorUnits == 553)  // 0,452 x 5,53 = 2,49956 ≈ 2,50
        let mismatch = ReceiptModelMapping.parseQuantityAndPrice("2 BUC x 9,99", lineTotal: total)
        #expect(mismatch.quantity == 2)
        #expect(mismatch.unitPrice == nil)
        #expect(ReceiptModelMapping.parseQuantityAndPrice("2", lineTotal: total).unitPrice == nil)
    }

    @Test func priceInQuantityFieldIsReset() {
        // Modelul a pus prețul liniei în câmpul cantitate: altfel prețul unitar ar fi 1 leu.
        let raw = ExtractedReceipt(
            merchant: "X", date: nil, total: "12,50", items: [item("BRANZA TEST", "12,50", qty: "12,50")])
        let line = draft(raw).lines[0]
        #expect(line.quantity == 1)
        #expect(line.unit == .piece)
    }

    @Test func quantityLineWithPriceUsesFirstToken() {
        let raw = ExtractedReceipt(
            merchant: "X", date: nil, total: "12,50",
            items: [item("LAPTE TEST", "12,50", qty: "1.000 BUC x 12,50")])
        let line = draft(raw).lines[0]
        #expect(line.quantity == 1)
        #expect(line.unitPrice?.minorUnits == 1250)
        #expect(line.unit == .piece)
    }

    @Test func multiQuantityKeepsUnitPrice() {
        let raw = ExtractedReceipt(
            merchant: "X", date: nil, total: "25,00", items: [item("IAURT TEST", "25,00", qty: "2 BUC x 12,50")])
        let line = draft(raw).lines[0]
        #expect(line.quantity == 2)
        #expect(line.unitPrice?.minorUnits == 1250)
    }

    @Test func consistentQuantityTimesPriceSkipsGuard() {
        // 3 × 1,00 = 3,00: cantitatea egală cu totalul e legitimă când prețul unitar o confirmă.
        let raw = ExtractedReceipt(
            merchant: "X", date: nil, total: "3,00", items: [item("CHIFLA TEST", "3,00", qty: "3 BUC x 1,00")])
        let line = draft(raw).lines[0]
        #expect(line.quantity == 3)
        #expect(line.unitPrice?.minorUnits == 100)
    }

    @Test func weighedQuantityIsKg() {
        let raw = ExtractedReceipt(
            merchant: "X", date: nil, total: "2,50", items: [item("MERE TEST", "2,50", qty: "0,452")])
        let line = draft(raw).lines[0]
        #expect(line.quantity == Decimal(string: "0.452"))
        #expect(line.unit == .kg)
    }

    @Test func unitFollowsFinalQuantityAfterGuard() {
        // 12,5 (= totalul) nu e cantitate reală: se resetează la 1, deci bucată, nu kg.
        let raw = ExtractedReceipt(
            merchant: "X", date: nil, total: "12,50", items: [item("CASCAVAL TEST", "12,50", qty: "12.5")])
        let line = draft(raw).lines[0]
        #expect(line.quantity == 1)
        #expect(line.unit == .piece)
    }

    @Test(arguments: [
        // (cantitate, total în bani, așteptat)
        ("12.5", 1250, "1"),  // (a) egală cu totalul
        ("45.99", 4599, "1"),  // (a)
        ("1", 1250, "1"),
        ("2", 1000, "2"),  // normal
        ("0.452", 250, "0.452"),  // cântar legitim
        ("100", 5000, "1"),  // (c) întreg > 99
        ("99", 5000, "99"),  // (c) limita: 99 rămâne
        ("150", 100, "1"),  // (b) 0,01 lei / buc
        ("20", 90, "1"),  // (b) 0,045 lei / buc
        ("20", 100, "20"),  // 0,05 lei / buc: exact pragul, rămâne
        ("0", 500, "1"),
    ])
    func plausibleQuantityGuard(quantity: String, totalMinor: Int, expected: String) {
        let result = ReceiptModelMapping.plausibleQuantity(
            Decimal(string: quantity)!, lineTotal: Money(minorUnits: Int64(totalMinor)))
        #expect(result == Decimal(string: expected))
    }
}
