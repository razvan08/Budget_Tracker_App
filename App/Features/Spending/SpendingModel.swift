import BudgetCore
import Foundation
import Observation
import SwiftData
import SwiftUI

/// Nivelul curent al drill-down-ului (valoare de navigare).
enum SpendingLevel: Hashable {
    case root
    case children(UUID)
    /// `nil` = înregistrările fără categorie.
    case merchants(UUID?)
}

/// Un rând/felie afișabilă (titlu localizat, culoare, sumă, procent, destinația tap-ului).
struct SpendingRow: Identifiable {
    var id: BreakdownSlice.Kind
    var title: String
    var color: Color
    var total: Money
    var percentText: String
    var countText: String
    var destination: SpendingLevel?
    var isMerchant: Bool

    /// Valoare de plotare pentru chart: Double doar aici, nu intră în calcule cu bani; rambursările (<0) nu se desenează.
    var plotValue: Double { max(0, Double(total.minorUnits)) }

    var amountText: String { MoneyFormatter.format(total) }

    var accessibilityText: String {
        String(localized: "\(title), \(amountText), \(percentText)")
    }
}

/// Starea drill-down-ului: luna aleasă + datele ei. Calculele vin din BudgetCore (`SpendingBreakdown`).
@MainActor @Observable
final class SpendingModel {
    private(set) var period: MonthPeriod
    private(set) var loadError: String?
    private var records: [SpendRecord] = []
    private var nodes: [CategoryNode] = []
    private var colors: [UUID: Color] = [:]
    private let calendar: Calendar
    private let now: () -> Date
    private var context: ModelContext?

    init(calendar: Calendar = .current, now: @escaping () -> Date = { .now }) {
        self.calendar = calendar
        self.now = now
        self.period = MonthPeriod(containing: now(), calendar: calendar)
    }

    // MARK: - Încărcare / lună

    func load(context: ModelContext) {
        self.context = context
        reload()
    }

    private func reload() {
        guard let context else { return }
        do {
            let store = SpendingStore(context: context)
            records = try store.records(in: period)
            nodes = try store.categoryNodes()
            let all = try context.fetch(FetchDescriptor<BudgetCategory>())
            colors = Dictionary(all.map { ($0.id, Neon.color(forCategory: $0.id, hex: $0.colorHex)) },
                                uniquingKeysWith: { first, _ in first })
            loadError = nil
        } catch {
            loadError = String(localized: "Nu am putut încărca cheltuielile. Încearcă din nou.")
        }
    }

    /// Nu se poate trece într-o lună din viitor.
    var canGoForward: Bool { period.end <= now() }

    func shiftMonth(by delta: Int) {
        guard delta < 0 || canGoForward else { return }
        guard let moved = calendar.date(byAdding: .month, value: delta, to: period.start) else { return }
        period = MonthPeriod(containing: moved, calendar: calendar)
        reload()
    }

    var monthTitle: String {
        let style = Date.FormatStyle().month(.wide).year().locale(Locale(identifier: "ro_RO"))
        let text = period.start.formatted(style)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    // MARK: - Nivele

    func title(for level: SpendingLevel) -> String {
        switch level {
        case .root: String(localized: "Pe categorii")
        case .children(let id): categoryName(id)
        case .merchants(let id): id.map { categoryName($0) } ?? String(localized: "Fără categorie")
        }
    }

    func rows(for level: SpendingLevel) -> [SpendingRow] {
        let currency = BudgetStore.baseCurrency
        let slices: [BreakdownSlice]
        switch level {
        case .root:
            slices = SpendingBreakdown.byRootCategory(records, categories: nodes, currency: currency)
        case .children(let parent):
            slices = SpendingBreakdown.children(of: parent, records, categories: nodes, currency: currency)
        case .merchants(let category):
            slices = SpendingBreakdown.merchants(in: category, records, categories: nodes, currency: currency)
        }
        return slices.map { row(for: $0, level: level) }
    }

    private func row(for slice: BreakdownSlice, level: SpendingLevel) -> SpendingRow {
        SpendingRow(
            id: slice.kind,
            title: sliceTitle(slice),
            color: sliceColor(slice, level: level),
            total: slice.total,
            percentText: Self.percent(slice.share),
            countText: Self.countText(slice.count),
            destination: destination(for: slice.kind),
            isMerchant: Self.isMerchant(slice.kind))
    }

    private func destination(for kind: BreakdownSlice.Kind) -> SpendingLevel? {
        switch kind {
        case .category(let id): hasChildren(id) ? .children(id) : .merchants(id)
        case .directInParent(let id): .merchants(id)
        case .uncategorized: .merchants(nil)
        case .merchant, .unknownMerchant: nil
        }
    }

    private func hasChildren(_ id: UUID) -> Bool {
        nodes.contains { $0.parentID == id }
    }

    // MARK: - Afișare

    private func categoryName(_ id: UUID) -> String {
        nodes.first { $0.id == id }?.name ?? String(localized: "Fără categorie")
    }

    private func sliceTitle(_ slice: BreakdownSlice) -> String {
        if let title = slice.title { return title }
        switch slice.kind {
        case .uncategorized: return String(localized: "Fără categorie")
        case .unknownMerchant: return String(localized: "Necunoscut")
        case .merchant: return String(localized: "Comerciant fără nume")
        case .directInParent(let id):
            let parent = categoryName(id)
            return String(localized: "Direct în \(parent)")
        case .category: return String(localized: "Fără categorie")
        }
    }

    private func sliceColor(_ slice: BreakdownSlice, level: SpendingLevel) -> Color {
        switch slice.kind {
        case .category(let id), .directInParent(let id):
            return colors[id] ?? Neon.color(forCategory: id, hex: nil)
        case .merchant, .unknownMerchant:
            return levelColor(level)
        case .uncategorized:
            return Color.gray
        }
    }

    private func levelColor(_ level: SpendingLevel) -> Color {
        guard case .merchants(let id?) = level else { return Neon.cyan }
        return colors[id] ?? Neon.cyan
    }

    private static func isMerchant(_ kind: BreakdownSlice.Kind) -> Bool {
        switch kind {
        case .merchant, .unknownMerchant: true
        default: false
        }
    }

    private static func percent(_ share: Decimal) -> String {
        share.formatted(.percent.precision(.fractionLength(0)).locale(Locale(identifier: "ro_RO")))
    }

    private static func countText(_ count: Int) -> String {
        count == 1 ? String(localized: "1 tranzacție") : String(localized: "\(count) tranzacții")
    }
}
