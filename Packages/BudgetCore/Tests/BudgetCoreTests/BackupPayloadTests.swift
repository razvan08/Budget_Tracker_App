import Testing
import Foundation
@testable import BudgetCore

private func uid(_ n: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))!
}

private func samplePayload() -> BackupPayload {
    let d1 = Date(timeIntervalSinceReferenceDate: 800_000_000.123456)
    let d2 = Date(timeIntervalSince1970: 1_700_000_000.987)
    return BackupPayload(
        createdAt: d1, appBuild: "42",
        categories: [
            CategoryRecord(id: uid(1), name: "Alimente", icon: "cart", colorHex: "#00FF00", sortOrder: 1, isSystem: true, parentID: nil),
            CategoryRecord(id: uid(2), name: "Supermarket ăîșțâ", icon: "bag", colorHex: "#00AA00", sortOrder: 2, isSystem: false, parentID: uid(1)),
        ],
        merchants: [MerchantRecord(id: uid(10), canonicalName: "Magazin Test", aliases: ["MAGAZIN DEMO SRL 0123 BUCURESTI"], logoSymbol: nil, defaultCategoryID: uid(2))],
        transactions: [
            TransactionRecord(id: uid(20), amountMinor: Int64.max, currency: "RON", amountBaseMinor: Int64.min, date: d2,
                              note: "45,99 RON", sourceRaw: "manual", statusRaw: "confirmed", rawMerchant: "PIATA TEST 2341",
                              cardLabel: "•••• 1234", createdAt: d1, updatedAt: d2, merchantID: uid(10), categoryID: uid(2), tagIDs: [uid(60)]),
        ],
        splits: [TransactionSplitRecord(id: uid(30), amountMinor: -4599, note: nil, categoryID: uid(1), transactionID: uid(20))],
        receipts: [ReceiptRecord(id: uid(40), imageFileName: "a.jpg", ocrText: "MAGAZIN\nTOTAL 45,99", scannedAt: d1, transactionID: uid(20))],
        receiptItems: [ReceiptItemRecord(id: uid(41), rawText: "LAPTE 1L", quantity: Decimal(string: "1.375")!, unitPriceMinor: 899, totalMinor: 1236, currency: "RON", receiptID: uid(40), productID: uid(50), categoryID: uid(1))],
        products: [ProductRecord(id: uid(50), canonicalName: "Lapte", variant: "1L", categoryID: uid(1))],
        pricePoints: [PricePointRecord(id: uid(51), date: d2, unitPriceMinor: 899, currency: "RON", productID: uid(50), merchantID: uid(10))],
        budgets: [BudgetRecord(id: uid(70), month: "2026-11", scopeRaw: "category", limitMinor: 100_000, currency: "RON", alertThresholds: [80, 100], categoryID: uid(1), merchantID: nil)],
        recurringRules: [RecurringRuleRecord(id: uid(80), expectedAmountMinor: 5000, currency: "EUR", cadenceRaw: "monthly", nextDate: d2, isConfirmed: true, merchantID: uid(10))],
        tags: [TagRecord(id: uid(60), name: "vacanță", colorHex: "#FF0000")],
        rules: [RuleRecord(id: uid(90), pattern: "piata", kindRaw: "contains", priority: 5, minAmountMinor: Int64.min, maxAmountMinor: Int64.max, currency: "RON", isLearned: true, createdAt: d1, categoryID: uid(2))]
    )
}

@Suite struct BackupPayloadTests {
    @Test func jsonRoundTripIsExact() throws {
        let original = samplePayload()
        let data = try BackupPayload.makeEncoder().encode(original)
        let decoded = try BackupPayload.makeDecoder().decode(BackupPayload.self, from: data)
        #expect(decoded == original)
        #expect(decoded.receiptItems[0].quantity == Decimal(string: "1.375")!)
        #expect(decoded.transactions[0].amountMinor == Int64.max)
        #expect(decoded.transactions[0].amountBaseMinor == Int64.min)
        #expect(decoded.createdAt == original.createdAt)
        // determinist
        #expect(try BackupPayload.makeEncoder().encode(original) == data)
    }

    @Test func validPayloadValidates() throws {
        try samplePayload().validate()
        try BackupPayload(createdAt: Date(), appBuild: "1").validate()
    }

    @Test func unsupportedVersion() {
        var p = samplePayload(); p.formatVersion = BackupPayload.currentFormatVersion + 1
        #expect(throws: BackupValidationError.unsupportedFormatVersion(2)) { try p.validate() }
        p.formatVersion = 0
        #expect(throws: BackupValidationError.unsupportedFormatVersion(0)) { try p.validate() }
    }

    @Test func duplicateIDs() {
        var p = samplePayload()
        p.tags.append(p.tags[0])
        #expect(throws: BackupValidationError.duplicateID(collection: "tags", id: uid(60))) { try p.validate() }
        var q = samplePayload()
        q.categories.append(q.categories[0])
        #expect(throws: BackupValidationError.duplicateID(collection: "categories", id: uid(1))) { try q.validate() }
    }

    @Test func missingReferences() {
        let ghost = uid(999)
        func mutate(_ f: (inout BackupPayload) -> Void) -> BackupPayload { var p = samplePayload(); f(&p); return p }
        let cases: [(BackupPayload, String, String)] = [
            (mutate { $0.categories[1].parentID = ghost }, "categories", "parentID"),
            (mutate { $0.merchants[0].defaultCategoryID = ghost }, "merchants", "defaultCategoryID"),
            (mutate { $0.transactions[0].categoryID = ghost }, "transactions", "categoryID"),
            (mutate { $0.transactions[0].merchantID = ghost }, "transactions", "merchantID"),
            (mutate { $0.transactions[0].tagIDs = [ghost] }, "transactions", "tagIDs"),
            (mutate { $0.splits[0].transactionID = ghost }, "splits", "transactionID"),
            (mutate { $0.splits[0].categoryID = ghost }, "splits", "categoryID"),
            (mutate { $0.receipts[0].transactionID = ghost }, "receipts", "transactionID"),
            (mutate { $0.receiptItems[0].receiptID = ghost }, "receiptItems", "receiptID"),
            (mutate { $0.receiptItems[0].productID = ghost }, "receiptItems", "productID"),
            (mutate { $0.receiptItems[0].categoryID = ghost }, "receiptItems", "categoryID"),
            (mutate { $0.products[0].categoryID = ghost }, "products", "categoryID"),
            (mutate { $0.pricePoints[0].productID = ghost }, "pricePoints", "productID"),
            (mutate { $0.pricePoints[0].merchantID = ghost }, "pricePoints", "merchantID"),
            (mutate { $0.budgets[0].categoryID = ghost }, "budgets", "categoryID"),
            (mutate { $0.budgets[0].merchantID = ghost }, "budgets", "merchantID"),
            (mutate { $0.recurringRules[0].merchantID = ghost }, "recurringRules", "merchantID"),
            (mutate { $0.rules[0].categoryID = ghost }, "rules", "categoryID"),
        ]
        for (payload, collection, field) in cases {
            do {
                try payload.validate()
                Issue.record("Trebuia să eșueze: \(collection).\(field)")
            } catch let BackupValidationError.missingReference(c, _, f, target) {
                #expect(c == collection && f == field && target == ghost)
            } catch {
                Issue.record("Eroare neașteptată \(error) pentru \(collection).\(field)")
            }
        }
    }

    @Test func categoryCycles() {
        var selfLoop = samplePayload()
        selfLoop.categories[0].parentID = uid(1)
        #expect(throws: BackupValidationError.self) { try selfLoop.validate() }

        var loop = samplePayload()
        loop.categories[0].parentID = uid(2) // 1 -> 2 -> 1
        do { try loop.validate(); Issue.record("ciclu nedetectat") }
        catch let BackupValidationError.categoryCycle(id) { #expect(id == uid(1) || id == uid(2)) }
        catch { Issue.record("\(error)") }
    }

    @Test func deepHierarchyIsNotACycle() throws {
        var p = BackupPayload(createdAt: Date(), appBuild: "1")
        for i in 1...50 {
            p.categories.append(CategoryRecord(id: uid(i), name: "c\(i)", icon: "x", colorHex: "#000000", sortOrder: i, isSystem: false, parentID: i > 1 ? uid(i - 1) : nil))
        }
        try p.validate()
    }

    @Test func productAliasesRoundTrip() throws {
        var payload = samplePayload()
        payload.products[0].aliases = ["Lapte Brand Test 1L", "Lapte Ăîșțâ 1L"]
        let data = try BackupPayload.makeEncoder().encode(payload)
        let decoded = try BackupPayload.makeDecoder().decode(BackupPayload.self, from: data)
        #expect(decoded.products[0].aliases == ["Lapte Brand Test 1L", "Lapte Ăîșțâ 1L"])
        #expect(decoded == payload)
        #expect(BackupPayload.currentFormatVersion == 1)
    }

    @Test func oldProductWithoutAliasesDecodesEmpty() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000050","canonicalName":"Lapte","variant":"1L"}"#
        let record = try JSONDecoder().decode(ProductRecord.self, from: Data(json.utf8))
        #expect(record.aliases.isEmpty)
        #expect(record.variant == "1L")
        #expect(record.categoryID == nil)
    }

    @Test func productAliasesAlwaysEncoded() throws {
        let record = ProductRecord(id: uid(50), canonicalName: "Pâine", variant: nil, categoryID: nil)
        let text = String(decoding: try BackupPayload.makeEncoder().encode(record), as: UTF8.self)
        #expect(text.contains("\"aliases\":[]"))
    }
}
