// fixtures: mărci reale permise — fixture istoric, anterior regulii — de convertit la nume inventate (ROADMAP M7)
import Testing
import Foundation
@testable import BudgetCore

@Suite struct CSVExporterTests {
    let utc = TimeZone(identifier: "UTC")!
    let bucharest = TimeZone(identifier: "Europe/Bucharest")!
    // 2026-01-15 22:30 UTC = 2026-01-16 00:30 Europe/Bucharest (EET, +2)
    let date = Date(timeIntervalSince1970: 1_768_516_200)

    func text(_ rows: [CSVTransactionRow], _ tz: TimeZone? = nil) -> String {
        let data = CSVExporter.export(rows, timeZone: tz ?? utc)
        return String(decoding: data.dropFirst(3), as: UTF8.self)
    }

    func row(amount: Money = Money(minorUnits: 4599), merchant: String? = "LIDL", note: String? = nil,
             tags: [String] = []) -> CSVTransactionRow {
        CSVTransactionRow(date: date, amount: amount, merchant: merchant, category: "Alimente",
                          subcategory: "Supermarket", note: note, source: "manual", status: "confirmed", tags: tags)
    }

    @Test func emptyHasBomAndHeaderOnly() {
        let data = CSVExporter.export([], timeZone: utc)
        #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])
        #expect(text([]) == "Data;Sumă;Monedă;Comerciant;Categorie;Subcategorie;Etichete;Notă;Sursă;Status\r\n")
    }

    @Test func basicRow() {
        let out = text([row(tags: ["vacanță", "cadou"])])
        #expect(out.hasSuffix("2026-01-15 22:30;45,99;RON;LIDL;Alimente;Supermarket;vacanță, cadou;;manual;confirmed\r\n"))
    }

    @Test func timeZones() {
        #expect(text([row()], utc).contains("2026-01-15 22:30;"))
        #expect(text([row()], bucharest).contains("2026-01-16 00:30;"))
    }

    @Test(arguments: [
        (Money(minorUnits: 5), "0,05"),
        (Money(minorUnits: 100), "1,00"),
        (Money(minorUnits: 123_456_789), "1234567,89"),
        (Money(minorUnits: -4599), "-45,99"),
        (Money(minorUnits: -5), "-0,05"),
        (Money(minorUnits: 0), "0,00"),
        (Money(minorUnits: 15_000, currency: .huf), "15000"),
        (Money(minorUnits: -15_000, currency: .huf), "-15000"),
        (Money(minorUnits: Int64.min), "-92233720368547758,08"),
    ])
    func amounts(money: Money, expected: String) {
        #expect(CSVExporter.formatAmount(money) == expected)
    }

    @Test func currencyColumn() {
        #expect(text([row(amount: Money(minorUnits: 1000, currency: .huf))]).contains(";1000;HUF;"))
    }

    @Test func escaping() {
        let out = text([row(merchant: "A;B", note: "zice \"salut\"\nlinia 2")])
        #expect(out.contains(";\"A;B\";"))
        #expect(out.contains(";\"zice \"\"salut\"\"\nlinia 2\";"))
    }

    @Test(arguments: ["=1+1", "+40", "-5", "@SUM(A1)", "\tx", "\rx"])
    func injection(value: String) {
        let field = CSVExporter.textField(value)
        let inner = field.hasPrefix("\"") ? String(field.dropFirst()) : field
        #expect(inner.hasPrefix("'"))
    }

    @Test func noPrefixForSafeText() {
        #expect(CSVExporter.textField("Kaufland 2341") == "Kaufland 2341")
        #expect(CSVExporter.textField(nil) == "")
        #expect(CSVExporter.textField("") == "")
        #expect(CSVExporter.textField("a-b") == "a-b")
    }

    @Test func injectionInRow() {
        #expect(text([row(merchant: "=HYPERLINK(\"x\")")]).contains(";\"'=HYPERLINK(\"\"x\"\")\";"))
        #expect(text([row(note: "-cmd")]).contains(";'-cmd;"))
    }

    @Test func crlfOnlyLineEndings() {
        let out = text([row(), row()])
        #expect(out.components(separatedBy: "\r\n").count == 4)
        #expect(!out.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
    }
}
