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
    /// Doar înregistrările puse direct pe categorie (nu și pe subcategorii).
    case directMerchants(UUID)
    /// Produsele cumpărate la un comerciant; `nil` = comerciant necunoscut.
    case products(UUID?)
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
    private(set) var productsError: String?
    private var wantsProducts = false
    private var records: [SpendRecord] = []
    private var nodes: [CategoryNode] = []
    private var lines: [ProductLineRecord] = []
    private var merchantNames: [UUID: String] = [:]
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
            var palette: [UUID: Color] = [:]
            for category in all where palette[category.id] == nil {
                palette[category.id] = Neon.color(forCategory: category.id, hex: category.colorHex)
            }
            colors = palette
            loadError = nil
        } catch {
            loadError = String(localized: "Nu am putut încărca cheltuielile. Încearcă din nou.")
        }
        if wantsProducts { reloadProducts() }
    }

    /// Liniile de bon și numele comercianților se încarcă doar cât timp e afișat nivelul `.products`.
    func loadProducts(context: ModelContext) {
        self.context = context
        wantsProducts = true
        reloadProducts()
    }

    func unloadProducts() {
        wantsProducts = false
    }

    private func reloadProducts() {
        guard let context else { return }
        do {
            let found = try ProductStore(context: context).productLines(from: period.start, to: period.end)
            let merchants = try context.fetch(FetchDescriptor<BudgetMerchant>())
            lines = found
            merchantNames = Self.names(of: merchants)
            productsError = nil
        } catch {
            lines = []
            productsError = String(localized: "Nu am putut încărca produsele. Încearcă din nou.")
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
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .month(.wide).year().locale(Locale(identifier: "ro_RO"))
        let text = period.start.formatted(style)
        return text.prefix(1).uppercased() + String(text.dropFirst())
    }

    // MARK: - Nivele

    func title(for level: SpendingLevel) -> String {
        switch level {
        case .root:
            return String(localized: "Pe categorii")
        case .children(let id):
            return categoryName(id)
        case .merchants(let id):
            guard let id else { return String(localized: "Fără categorie") }
            return categoryName(id)
        case .directMerchants(let id):
            let name = categoryName(id)
            return String(localized: "Direct în \(name)")
        case .products(let id):
            return merchantName(id)
        }
    }

    /// Produsele cumpărate la comerciant în luna aleasă (din liniile de bon), după total desc.
    func productRows(at merchantID: UUID?) -> [ProductSpend] {
        PriceStats.productsBought(at: merchantID, lines, in: period, currency: BudgetStore.baseCurrency)
    }

    /// „Linii fără produs” pentru liniile fără produs asociat.
    static func productTitle(_ spend: ProductSpend) -> String {
        spend.title ?? String(localized: "Linii fără produs")
    }

    private func merchantName(_ id: UUID?) -> String {
        guard let id, let name = merchantNames[id] else { return String(localized: "Necunoscut") }
        return name
    }

    private static func names(of merchants: [BudgetMerchant]) -> [UUID: String] {
        var result: [UUID: String] = [:]
        for merchant in merchants { result[merchant.id] = merchant.canonicalName }
        return result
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
        case .directMerchants(let parent):
            let direct = records.filter { $0.categoryID == parent }
            slices = SpendingBreakdown.merchants(in: parent, direct, categories: nodes, currency: currency)
        case .products:
            slices = []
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
        case .category(let id): hasChildren(id) ? SpendingLevel.children(id) : SpendingLevel.merchants(id)
        case .directInParent(let id): SpendingLevel.directMerchants(id)
        case .uncategorized: .merchants(nil)
        case .merchant(let id): SpendingLevel.products(id)
        case .unknownMerchant: SpendingLevel.products(nil)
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
        switch level {
        case .merchants(let id?), .directMerchants(let id): return colors[id] ?? Neon.cyan
        default: return Neon.cyan
        }
    }

    private static func isMerchant(_ kind: BreakdownSlice.Kind) -> Bool {
        switch kind {
        case .merchant, .unknownMerchant: true
        default: false
        }
    }

    private static func percent(_ share: Decimal) -> String {
        let style = Decimal.FormatStyle.Percent(locale: Locale(identifier: "ro_RO")).precision(.fractionLength(0))
        return share.formatted(style)
    }

    private static func countText(_ count: Int) -> String {
        count == 1 ? String(localized: "1 tranzacție") : String(localized: "\(count) tranzacții")
    }
}
