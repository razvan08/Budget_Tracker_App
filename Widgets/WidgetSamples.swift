import Foundation

/// Date sintetice pentru placeholder și previews (nume inventate; sumele sunt redactate de sistem în placeholder).
extension BudgetEntry {
    static func sample(at date: Date, limitMinor: Int64? = 300_000, spentMinor: Int64 = 185_000,
                       locked: Bool = false) -> BudgetEntry {
        let parts = Calendar.current.dateComponents([.year, .month], from: date)
        let key = String(format: "%04d-%02d", parts.year ?? 2026, parts.month ?? 1)
        let snapshot = WidgetSnapshot(
            generatedAt: date, monthKey: key, currency: "RON",
            spentMinor: spentMinor, limitMinor: limitMinor,
            recent: [
                .init(title: "Cafeneaua Lunii", amountMinor: 1_850, currency: "RON", date: date, categorySymbol: "cup.and.saucer.fill"),
                .init(title: "Piața Vecinilor", amountMinor: 14_230, currency: "RON", date: date, categorySymbol: "cart.fill"),
                .init(title: "Abonament Test", amountMinor: 4_999, currency: "RON", date: date, categorySymbol: nil),
            ])
        return BudgetEntry(date: date, snapshot: snapshot, isLocked: locked)
    }
}
