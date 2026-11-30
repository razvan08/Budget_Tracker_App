// fixtures: mărci reale permise — fixture istoric, anterior regulii — de convertit la nume inventate (ROADMAP M7)
import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

private let utc = TimeZone(identifier: "UTC")!

private func utcDate(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
}

private func lines(_ data: Data) -> [String] {
    let text = String(decoding: data.dropFirst(3), as: UTF8.self) // fără BOM
    return text.components(separatedBy: "\r\n").filter { !$0.isEmpty }
}

@Suite("CSVExportService")
struct CSVExportServiceTests {
    private func makeCSVStack() throws -> (container: ModelContainer, context: ModelContext) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        return (container, ModelContext(container))
    }

    @Test func parentAndSubcategoryAreSplit() throws {
        let (container, ctx) = try makeCSVStack()
        defer { withExtendedLifetime(container) {} }
        let parent = BudgetCategory(name: "Mâncare")
        let child = BudgetCategory(name: "Lactate")
        let top = BudgetCategory(name: "Transport")
        for c in [parent, child, top] { ctx.insert(c) }
        child.parent = parent
        let merchant = BudgetMerchant(canonicalName: "Kaufland")
        ctx.insert(merchant)

        let t1 = BudgetTransaction(amountMinor: 1250, date: utcDate(2026, 11, 5, 10, 30), note: "lapte")
        let t2 = BudgetTransaction(amountMinor: 500, currency: "EUR", date: utcDate(2026, 11, 6, 8, 0), rawMerchant: "POS 123")
        let t3 = BudgetTransaction(amountMinor: -7, date: utcDate(2026, 11, 7, 9, 5))
        for t in [t1, t2, t3] { ctx.insert(t) }
        t1.merchant = merchant; t1.category = child
        t2.category = top
        try ctx.save()

        let rows = try CSVExportService.rows(from: ctx)
        #expect(rows.count == 3)
        #expect(rows[0].category == "Mâncare" && rows[0].subcategory == "Lactate" && rows[0].merchant == "Kaufland")
        #expect(rows[1].category == "Transport" && rows[1].subcategory == nil && rows[1].merchant == "POS 123")
        #expect(rows[2].category == nil && rows[2].subcategory == nil && rows[2].merchant == nil)
        #expect(rows[0].amount == Money(minorUnits: 1250, currency: .ron))
        #expect(rows[1].amount == Money(minorUnits: 500, currency: .eur))

        let out = lines(try CSVExportService.export(context: ctx, timeZone: utc))
        #expect(out[0] == CSVExporter.header)
        #expect(out[1] == "2026-11-05 10:30;12,50;RON;Kaufland;Mâncare;Lactate;;lapte;Manual;Confirmată")
        #expect(out[2] == "2026-11-06 08:00;5,00;EUR;POS 123;Transport;;;;Manual;Confirmată")
        #expect(out[3] == "2026-11-07 09:05;-0,07;RON;;;;;;Manual;Confirmată")
    }

    @Test func rowsAreSortedByDateAscendingAndTagsByName() throws {
        let (container, ctx) = try makeCSVStack()
        defer { withExtendedLifetime(container) {} }
        let late = BudgetTransaction(amountMinor: 3, date: utcDate(2026, 12, 1))
        let early = BudgetTransaction(amountMinor: 1, date: utcDate(2026, 1, 1))
        let mid = BudgetTransaction(amountMinor: 2, date: utcDate(2026, 6, 1))
        for t in [late, early, mid] { ctx.insert(t) }
        let b = BudgetTag(name: "b"), a = BudgetTag(name: "a")
        ctx.insert(b); ctx.insert(a)
        mid.tags = [b, a]
        try ctx.save()

        let rows = try CSVExportService.rows(from: ctx)
        #expect(rows.map { $0.amount.minorUnits } == [1, 2, 3])
        #expect(rows[1].tags == ["a", "b"])
    }

    @Test func intervalFiltersByDateInclusive() throws {
        let (container, ctx) = try makeCSVStack()
        defer { withExtendedLifetime(container) {} }
        for (i, day) in [1, 10, 20, 30].enumerated() {
            ctx.insert(BudgetTransaction(amountMinor: Int64(i + 1), date: utcDate(2026, 11, day)))
        }
        try ctx.save()

        let interval = DateInterval(start: utcDate(2026, 11, 10), end: utcDate(2026, 11, 20))
        let rows = try CSVExportService.rows(from: ctx, interval: interval)
        #expect(rows.map { $0.amount.minorUnits } == [2, 3])
        #expect(try CSVExportService.rows(from: ctx).count == 4)
        let none = DateInterval(start: utcDate(2027, 1, 1), end: utcDate(2027, 2, 1))
        #expect(try CSVExportService.rows(from: ctx, interval: none).isEmpty)
    }

    @Test func sourceAndStatusLabelsAreRomanian() {
        #expect(CSVExportService.sourceLabel("applePay") == "Apple Pay")
        #expect(CSVExportService.sourceLabel("receipt") == "Bon")
        #expect(CSVExportService.sourceLabel("import") == "Import")
        #expect(CSVExportService.sourceLabel("altceva") == "altceva")
        #expect(CSVExportService.statusLabel("pending") == "În așteptare")
        #expect(CSVExportService.statusLabel("x") == "x")
    }

    @Test func emptyStoreProducesHeaderOnly() throws {
        let (container, ctx) = try makeCSVStack()
        defer { withExtendedLifetime(container) {} }
        let out = lines(try CSVExportService.export(context: ctx, timeZone: utc))
        #expect(out == [CSVExporter.header])
    }
}
