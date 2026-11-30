import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
private final class ReloadCounter {
    var count = 0
}

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func day(_ d: Int, hour: Int = 12) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 11, day: d, hour: hour))!
}

private func makeContext() throws -> (ModelContainer, ModelContext) {
    let container = try PersistenceController.makeContainer(inMemory: true)
    return (container, ModelContext(container))
}

private func tempURL() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "widget-\(UUID().uuidString).json")
}

@discardableResult
private func addTx(_ ctx: ModelContext, _ minor: Int64, day d: Int, status: TransactionStatus = .confirmed,
                   merchant: BudgetMerchant? = nil, category: BudgetCategory? = nil,
                   raw: String? = nil) -> BudgetTransaction {
    let tx = BudgetTransaction(amountMinor: minor, date: day(d), status: status, rawMerchant: raw)
    ctx.insert(tx)
    tx.merchant = merchant
    tx.category = category
    return tx
}

@MainActor
@Suite(.serialized)
struct WidgetSnapshotTests {
    @Test func recentKeepsOnlyConfirmedPositiveNewestFirstMaxThree() throws {
        let (container, ctx) = try makeContext()
        defer { withExtendedLifetime(container) {} }
        let shop = BudgetMerchant(canonicalName: "Magazin Fictiv")
        ctx.insert(shop)
        addTx(ctx, 1000, day: 1, merchant: shop)
        addTx(ctx, 2000, day: 5, merchant: shop)
        addTx(ctx, 3000, day: 9, merchant: shop)
        addTx(ctx, 4000, day: 12, merchant: shop)
        addTx(ctx, 9900, day: 14, status: .pending, merchant: shop)
        addTx(ctx, -500, day: 15, merchant: shop)
        addTx(ctx, 0, day: 15, merchant: shop)
        try ctx.save()

        let snapshot = try WidgetSnapshotBuilder.make(context: ctx, now: day(20), calendar: utc)
        #expect(snapshot.recent.map(\.amountMinor) == [4000, 3000, 2000])
        #expect(snapshot.recent.allSatisfy { $0.title == "Magazin Fictiv" })
    }

    @Test func titleFallbacksAndSymbol() throws {
        let (container, ctx) = try makeContext()
        defer { withExtendedLifetime(container) {} }
        let cat = BudgetCategory(name: "Cafenele", icon: "cup.and.saucer")
        ctx.insert(cat)
        let merchant = BudgetMerchant(canonicalName: "Brutărie Imaginară")
        ctx.insert(merchant)
        addTx(ctx, 100, day: 1, category: nil)
        addTx(ctx, 200, day: 2, category: cat)
        addTx(ctx, 300, day: 3, category: cat, raw: "PLATA POS 77 CARD 1234")
        addTx(ctx, 400, day: 4, merchant: merchant, category: cat, raw: "ignorat")
        try ctx.save()

        let recent = try WidgetSnapshotBuilder.make(context: ctx, now: day(20), calendar: utc).recent
        // rawMerchant nu intră niciodată în titlu (poate conține fragmente de card).
        #expect(recent.map(\.title) == ["Brutărie Imaginară", "Cafenele", "Cafenele"])
        #expect(recent[0].categorySymbol == "cup.and.saucer")
        #expect(recent[2].categorySymbol == "cup.and.saucer")
    }

    @Test func genericTitleWhenNothingElse() throws {
        let (container, ctx) = try makeContext()
        defer { withExtendedLifetime(container) {} }
        addTx(ctx, 100, day: 1)
        try ctx.save()
        let recent = try WidgetSnapshotBuilder.make(context: ctx, now: day(20), calendar: utc).recent
        #expect(recent.first?.title == String(localized: "Cheltuială"))
        #expect(recent.first?.categorySymbol == nil)
    }

    @Test func titleTruncatedTo40() throws {
        let (container, ctx) = try makeContext()
        defer { withExtendedLifetime(container) {} }
        let long = BudgetMerchant(canonicalName: String(repeating: "Ab", count: 40))
        ctx.insert(long)
        addTx(ctx, 100, day: 1, merchant: long)
        try ctx.save()
        let recent = try WidgetSnapshotBuilder.make(context: ctx, now: day(20), calendar: utc).recent
        #expect(recent.first?.title.count == 40)
    }

    @Test func totalsMatchBudgetStore() throws {
        let (container, ctx) = try makeContext()
        defer { withExtendedLifetime(container) {} }
        ctx.insert(BudgetLimit(limitMinor: 500_000))
        addTx(ctx, 12_345, day: 3)
        addTx(ctx, 5_000, day: 10)
        addTx(ctx, 7_777, day: 11, status: .pending)
        addTx(ctx, 1_000, day: 1).date = utc.date(from: DateComponents(year: 2026, month: 10, day: 30))!
        try ctx.save()

        let now = day(20)
        let snapshot = try WidgetSnapshotBuilder.make(context: ctx, now: now, calendar: utc)
        let summary = try BudgetStore(context: ctx).monthlySummary(today: now, calendar: utc)
        #expect(snapshot.monthKey == "2026-11")
        #expect(snapshot.currency == BudgetStore.baseCurrency.rawValue)
        #expect(snapshot.spentMinor == summary.spent.minorUnits)
        #expect(snapshot.spentMinor == 17_345)
        #expect(snapshot.limitMinor == 500_000)
    }

    @Test func noBudgetMeansNilLimit() throws {
        let (container, ctx) = try makeContext()
        defer { withExtendedLifetime(container) {} }
        let snapshot = try WidgetSnapshotBuilder.make(context: ctx, now: day(20), calendar: utc)
        #expect(snapshot.limitMinor == nil)
        #expect(snapshot.spentMinor == 0)
        #expect(snapshot.recent.isEmpty)
    }

    @Test func fileRoundTrip() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let snapshot = WidgetSnapshot(
            generatedAt: Date(timeIntervalSince1970: 1_800_000_000), monthKey: "2026-11", currency: "RON",
            spentMinor: 1234, limitMinor: 5000,
            recent: [.init(title: "Test", amountMinor: 99, currency: "RON",
                           date: Date(timeIntervalSince1970: 1_799_000_000), categorySymbol: "cart")])
        #expect(try WidgetSnapshotFile.save(snapshot, to: url))
        #expect(WidgetSnapshotFile.load(from: url) == snapshot)
    }

    @Test func newerVersionIsRejected() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let future = WidgetSnapshot(
            version: WidgetSnapshot.currentVersion + 1, generatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            monthKey: "2026-11", currency: "RON", spentMinor: 1, limitMinor: nil, recent: [])
        try WidgetSnapshotFile.makeEncoder().encode(future).write(to: url)
        #expect(WidgetSnapshotFile.load(from: url) == nil)
    }

    @Test func sameContentIsNotRewritten() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let first = WidgetSnapshot(generatedAt: Date(timeIntervalSince1970: 1_800_000_000), monthKey: "2026-11",
                                   currency: "RON", spentMinor: 10, limitMinor: nil, recent: [])
        var later = first
        later.generatedAt = Date(timeIntervalSince1970: 1_800_000_500)
        #expect(try WidgetSnapshotFile.save(first, to: url))
        #expect(try WidgetSnapshotFile.save(later, to: url) == false)
        later.spentMinor = 11
        #expect(try WidgetSnapshotFile.save(later, to: url))
    }

    @Test func fileIsExcludedFromBackup() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let snapshot = WidgetSnapshot(generatedAt: Date(), monthKey: "2026-11", currency: "RON",
                                      spentMinor: 0, limitMinor: nil, recent: [])
        try WidgetSnapshotFile.save(snapshot, to: url)
        let values = try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test func serviceWritesOnceAndReloadsOnlyOnChange() throws {
        let (container, ctx) = try makeContext()
        defer { withExtendedLifetime(container) {} }
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let counter = ReloadCounter()
        let service = WidgetSnapshotService(fileURL: url, reload: { counter.count += 1 })
        addTx(ctx, 2500, day: 2)
        try ctx.save()

        service.refreshNow(context: ctx, now: day(20), calendar: utc)
        #expect(counter.count == 1)
        #expect(WidgetSnapshotFile.load(from: url)?.spentMinor == 2500)

        service.refreshNow(context: ctx, now: day(20, hour: 18), calendar: utc)
        #expect(counter.count == 1)

        addTx(ctx, 500, day: 3)
        try ctx.save()
        service.refreshNow(context: ctx, now: day(20), calendar: utc)
        #expect(counter.count == 2)
        #expect(WidgetSnapshotFile.load(from: url)?.spentMinor == 3000)

        service.reloadWidgetsOnly()
        #expect(counter.count == 3)
    }

    @Test func fractionalDatesDoNotCauseRewrite() throws {
        let (container, ctx) = try makeContext()
        defer { withExtendedLifetime(container) {} }
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let counter = ReloadCounter()
        let service = WidgetSnapshotService(fileURL: url, reload: { counter.count += 1 })
        let tx = BudgetTransaction(amountMinor: 1500, date: Date(timeIntervalSince1970: 1_800_000_000.567))
        ctx.insert(tx)
        try ctx.save()

        service.refreshNow(context: ctx, now: day(20), calendar: utc)
        service.refreshNow(context: ctx, now: day(20, hour: 18), calendar: utc)
        #expect(counter.count == 1)
    }
}
