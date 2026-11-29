import Foundation
import Testing

@testable import BudgetCore

/// Toate textele OCR de mai jos sunt 100% sintetice (magazine, CIF-uri și adrese inventate).
struct ReceiptLineParserTests {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 7200)!
        return cal
    }

    private func parse(_ text: String) -> ParsedReceiptDraft {
        ReceiptLineParser.parse(text, calendar: calendar)
    }

    private func ron(_ minor: Int64) -> Money { Money(minorUnits: minor) }

    private static let fullReceipt = """
        MAGAZIN TEST SRL
        CIF RO00000000
        Str. Exemplu nr. 1, Oras Inventat
        BON FISCAL
        LAPTE TEST 1L
        1.000 BUC x 7.99 = 7.99 B
        PAINE ALBA
        2.000 BUC x 3.50 = 7.00 B
        MERE EXEMPLU
        0.512 KG x 12.99 = 6.65 B
        CAFEA DEMO 250G
        1.000 BUC x 15.49 = 15.49 A
        REDUCERE -2.00
        APA PLATA 2L
        1.000 BUC x 4.29 = 4.29 B
        TOTAL 39.42
        TOTAL TVA 4.10
        TVA A 19.00% 2.15
        TVA B 9.00% 1.95
        NUMERAR 50.00
        REST 10.58
        CASIER: 01 CASA 02
        NR. BON 0012 Z: 0045
        12.03.2025 14:22:05
        """

    @Test func fullReceiptIsOk() {
        let draft = parse(Self.fullReceipt)
        #expect(draft.merchantName == "MAGAZIN TEST SRL")
        #expect(draft.total == ron(3942))
        #expect(draft.lines.count == 5)
        #expect(draft.validation == .ok)

        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: draft.date!)
        #expect(comps.year == 2025 && comps.month == 3 && comps.day == 12)
        #expect(comps.hour == 14 && comps.minute == 22 && comps.second == 5)

        let milk = draft.lines[0]
        #expect(milk.rawName == "LAPTE TEST 1L")
        #expect(milk.quantity == 1 && milk.unit == .piece)
        #expect(milk.unitPrice == ron(799) && milk.lineTotal == ron(799))
        #expect(milk.vatCode == "B" && milk.discount == nil)

        let apples = draft.lines[2]
        #expect(apples.quantity == Decimal(string: "0.512"))
        #expect(apples.unit == .kg)
        #expect(apples.unitPrice == ron(1299) && apples.lineTotal == ron(665))

        let coffee = draft.lines[3]
        #expect(coffee.discount == ron(200))
        #expect(coffee.lineTotal == ron(1349))
        #expect(coffee.vatCode == "A")
    }

    @Test func mismatchWhenTotalDiffers() {
        let text = Self.fullReceipt.replacingOccurrences(of: "TOTAL 39.42", with: "TOTAL 40.00")
        let draft = parse(text)
        #expect(draft.validation == .mismatch(linesSum: ron(3942), total: ron(4000)))
    }

    @Test func missingTotal() {
        let draft = parse(
            """
            SUPER EXEMPLU
            PAINE
            1.000 BUC x 3.50 = 3.50 B
            """)
        #expect(draft.total == nil)
        #expect(draft.lines.count == 1)
        #expect(draft.validation == .missingTotal)
    }

    @Test(arguments: ["", "   \n\n  ", "@@@ ###\n\n   \n12\n???", "TOTAL"])
    func emptyOrGarbageIsNoLines(_ text: String) {
        let draft = parse(text)
        #expect(draft.lines.isEmpty)
        #expect(draft.validation == .noLines)
    }

    @Test func singleLineFormat() {
        let draft = parse(
            """
            SUPER EXEMPLU
            PAINE NEAGRA 3,50 B
            LAPTE   TEST 1,5% 1L    7,99 A
            APA 2,00
            TOTAL 13,49
            """)
        #expect(draft.merchantName == "SUPER EXEMPLU")
        #expect(draft.lines.map(\.rawName) == ["PAINE NEAGRA", "LAPTE TEST 1,5% 1L", "APA"])
        #expect(draft.lines.map(\.lineTotal) == [ron(350), ron(799), ron(200)])
        #expect(draft.lines.map(\.vatCode) == ["B", "A", nil])
        #expect(draft.validation == .ok)
    }

    @Test(arguments: [
        "1 x 7,99 = 7,99 B",
        "1.000 buc * 7.99 7.99 B",
        "1,000 BUC X 7,99 = 7,99 B",
        "1.000BUC x 7.99 B",
        "1.000 BUC x 7.99 = 7.99 B",
    ])
    func quantityLineVariants(_ second: String) {
        let draft = parse("MAGAZIN TEST SRL\nPAINE\n\(second)\nTOTAL 7.99")
        #expect(draft.lines.count == 1)
        #expect(draft.lines.first?.rawName == "PAINE")
        #expect(draft.lines.first?.quantity == 1)
        #expect(draft.lines.first?.lineTotal == ron(799))
        #expect(draft.lines.first?.vatCode == "B")
        #expect(draft.validation == .ok)
    }

    struct DateCase: Sendable {
        let text: String
        let day: Int, month: Int, year: Int
        let time: (Int, Int, Int)?
    }

    @Test(arguments: [
        DateCase(text: "12.03.2025", day: 12, month: 3, year: 2025, time: nil),
        DateCase(text: "12-03-2025", day: 12, month: 3, year: 2025, time: nil),
        DateCase(text: "2025-03-12", day: 12, month: 3, year: 2025, time: nil),
        DateCase(text: "DATA: 12.03.2025 ORA 14:22", day: 12, month: 3, year: 2025, time: (14, 22, 0)),
        DateCase(text: "12-03-2025 08:05:09", day: 12, month: 3, year: 2025, time: (8, 5, 9)),
        DateCase(text: "2025-03-12 23:59", day: 12, month: 3, year: 2025, time: (23, 59, 0)),
    ])
    func dateFormats(_ c: DateCase) {
        let draft = parse("MAGAZIN TEST SRL\n\(c.text)\nPAINE\n1.000 BUC x 3.50 = 3.50 B\nTOTAL 3.50")
        let date = try! #require(draft.date)
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        #expect(comps.year == c.year && comps.month == c.month && comps.day == c.day)
        #expect(comps.hour == (c.time?.0 ?? 0) && comps.minute == (c.time?.1 ?? 0) && comps.second == (c.time?.2 ?? 0))
        #expect(draft.merchantName == "MAGAZIN TEST SRL")
    }

    @Test func impossibleDateIsIgnored() {
        #expect(parse("MAGAZIN TEST SRL\n31.02.2025\nPAINE 3,50 B").date == nil)
    }

    @Test func ocrLetterOInsteadOfZero() {
        let draft = parse(
            """
            MAGAZIN TEST SRL
            PAINE ALBA
            1.OOO BUC x 3.5O = 3.5O B
            LAPTE
            2.000 BUC x 4,O0 = 8,O0 B
            TOTAL 11.5O
            """)
        #expect(draft.lines.map(\.lineTotal) == [ron(350), ron(800)])
        #expect(draft.lines.first?.quantity == 1)
        #expect(draft.total == ron(1150))
        #expect(draft.validation == .ok)
    }

    @Test func subtotalIsNotTotal() {
        let draft = parse(
            """
            SUPER EXEMPLU
            PAINE
            1.000 BUC x 20.00 = 20.00 B
            SUBTOTAL 20.00
            CAFEA
            1.000 BUC x 25.99 = 25.99 A
            SUB TOTAL 45.99
            TOTAL 45.99
            """)
        #expect(draft.total == ron(4599))
        #expect(draft.lines.count == 2)
        #expect(draft.validation == .ok)

        let onlySubtotal = parse("SUPER EXEMPLU\nPAINE 3,50 B\nSUBTOTAL 3,50")
        #expect(onlySubtotal.total == nil)
        #expect(onlySubtotal.validation == .missingTotal)
    }

    @Test func vatLinesAreIgnored() {
        let draft = parse(
            """
            SUPER EXEMPLU
            PAINE
            1.000 BUC x 3.50 = 3.50 B
            TOTAL TVA 0.29
            TVA B 9.00% 0.29
            A 19.00% 0.00
            TOTAL 3.50
            """)
        #expect(draft.total == ron(350))
        #expect(draft.lines.count == 1)
        #expect(draft.validation == .ok)
    }

    @Test func caseAndDiacriticsInsensitive() {
        let draft = parse(
            """
            S.C. Băcănia Exemplu SRL
            PAINE
            1.000 BUC x 3.50 = 3.50 B
            total 3,50
            Numerar 5,00
            Rest 1,50
            Nr. Bon 12
            Casier: 02
            Mulțumim!
            """)
        #expect(draft.merchantName == "Băcănia Exemplu SRL")
        #expect(draft.total == ron(350))
        #expect(draft.lines.count == 1)
        #expect(draft.validation == .ok)
    }

    @Test func merchantSkipsCifAndAddress() {
        #expect(parse("S.C. SUPER EXEMPLU S.R.L. CIF RO00000000\nPAINE 3,50 B").merchantName == "SUPER EXEMPLU S.R.L.")
        #expect(parse("CIF RO00000000\nStr. Exemplu nr. 5\nSUPER EXEMPLU\nPAINE 3,50 B").merchantName == "SUPER EXEMPLU")
        #expect(parse("PAINE 3,50 B\nTOTAL 3,50").merchantName == nil)
    }

    @Test(arguments: [
        ("REDUCERE -2.00", Int64(200)),
        ("DISCOUNT 2,00", Int64(200)),
        ("PROMO CAFEA 2,00- A", Int64(200)),
        ("PROMO CAFEA -2,00 A", Int64(200)),
    ])
    func discountAttachedToLineAbove(_ discountLine: String, _ minor: Int64) {
        let draft = parse(
            """
            SUPER EXEMPLU
            CAFEA DEMO
            1.000 BUC x 15.49 = 15.49 A
            \(discountLine)
            TOTAL 13.49
            """)
        #expect(draft.lines.count == 1)
        #expect(draft.lines[0].discount == ron(minor))
        #expect(draft.lines[0].lineTotal == ron(1349))
        #expect(draft.validation == .ok)
    }

    @Test func validateTolerance() {
        let line = ReceiptLine(rawName: "X", lineTotal: ron(1000))
        #expect(ReceiptLineParser.validate(lines: [line], total: ron(1005)) == .ok)
        #expect(ReceiptLineParser.validate(lines: [line], total: ron(1006)) == .mismatch(linesSum: ron(1000), total: ron(1006)))
        #expect(ReceiptLineParser.validate(lines: [line], total: ron(1006), toleranceMinor: 10) == .ok)
        #expect(ReceiptLineParser.validate(lines: [line], total: nil) == .missingTotal)
        #expect(ReceiptLineParser.validate(lines: [], total: ron(1000)) == .noLines)
    }

    // MARK: - Robustețe

    @Test(arguments: [3000, 10_000])
    func longDigitLinesAreFast(_ count: Int) {
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            let text = "MAGAZIN TEST SRL\n1 x " + String(repeating: "0", count: count) + "!\n"
                + String(repeating: "0", count: count) + "\nTOTAL 1,00"
            _ = parse(text)
            _ = parse("1 x " + String(repeating: "0", count: 110) + "!")
        }
        #expect(elapsed < .milliseconds(500))
    }

    @Test func hugeAmountsDoNotCrash() {
        let huge = parse("SUPER EXEMPLU\nPAINE 92233720368547758,07 A\nTOTAL 1,00")
        #expect(huge.lines.isEmpty)
        #expect(huge.validation == .noLines)
        #expect(parse("SUPER EXEMPLU\nPAINE 3,50 A\nTOTAL 92233720368547758,07").total == nil)
        #expect(parse("SUPER EXEMPLU\nPAINE 1000000,01 A").lines.isEmpty)
        #expect(parse("SUPER EXEMPLU\nPAINE 1000000,00 A").lines.count == 1)
        #expect(parse("SUPER EXEMPLU\nPAINE\n999999999 x 999999999 B").lines.isEmpty)

        let big = ReceiptLine(rawName: "X", lineTotal: Money(minorUnits: Int64.max))
        let result = ReceiptLineParser.validate(lines: [big, big], total: Money(minorUnits: Int64.min))
        #expect(result != .ok)
    }

    @Test func dateAndTimeLinesAreNotProducts() {
        let short = parse("MAGAZIN TEST SRL\nDATA 12.03.25\nORA 14.30\nTEL 021.00\nPAINE 3,50 B\nTOTAL 3,50")
        #expect(short.lines.count == 1)
        #expect(short.validation == .ok)
        let comps = calendar.dateComponents([.year, .month, .day], from: short.date!)
        #expect(comps.year == 2025 && comps.month == 3 && comps.day == 12)

        let dashed = parse("MAGAZIN TEST SRL\nDATA: 12-03-25 ORA 14:30\nPAINE 3,50 B")
        let c2 = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: dashed.date!)
        #expect(c2.year == 2025 && c2.day == 12 && c2.hour == 14 && c2.minute == 30)
    }

    @Test func merchantSurvivesDateInHeader() {
        #expect(parse("DATA 12.03.25\n12.03.25 14:30\nSUPER EXEMPLU\nPAINE 3,50 B").merchantName == "SUPER EXEMPLU")
    }

    @Test func totalAmountOnNextLine() {
        let draft = parse("PAINE 5,00 A\nTOTAL\n5,00")
        #expect(draft.total == ron(500))
        #expect(draft.validation == .ok)
    }

    @Test func discountAfterSubtotalStillApplies() {
        let draft = parse(
            """
            SUPER EXEMPLU
            CAFEA DEMO
            1.000 BUC x 15.49 = 15.49 A
            SUBTOTAL 15.49
            REDUCERE -2.00
            TOTAL 13.49
            """)
        #expect(draft.lines.count == 1)
        #expect(draft.lines[0].discount == ron(200))
        #expect(draft.total == ron(1349))
        #expect(draft.validation == .ok)
    }
}
