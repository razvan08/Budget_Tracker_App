import BudgetCore
import Foundation
import Observation
import SwiftData
import SwiftUI

/// Total pe zi a săptămânii (învelește tuplul din `StatsAggregator.weekdayTotals` pentru Charts).
struct WeekdayTotal: Identifiable {
    var id: Int
    var label: String
    var total: Money
    /// Double doar pentru plotare (nu intră în calcule cu bani).
    var plotValue: Double { Double(max(0, total.minorUnits)) }
}

/// O zi din grila calendarului; `day == nil` = celulă de aliniere înaintea primei zile.
struct CalendarSlot: Identifiable {
    var id: Int
    var day: Int?
    var total: Money
    /// 0…1 relativ la maximul lunii (Double doar pentru opacitate).
    var intensity: Double
}

/// O celulă nenulă din matricea zi × oră.
struct HeatCell: Identifiable {
    var id: Int
    var weekdayLabel: String
    var hour: Int
    var total: Money
    /// 0…1 relativ la maximul lunii (Double doar pentru opacitate).
    var intensity: Double
}

struct CategoryDeltaRow: Identifiable {
    var id: String
    var name: String
    var color: Color
    var delta: Money
}

struct MonthComparison {
    var current: Money
    var previous: Money
    var delta: Money
    /// `nil` dacă luna trecută nu are cheltuieli de comparat.
    var percentText: String?
    var rows: [CategoryDeltaRow]
}

/// Starea ecranului „Tendințe”: trend pe 6 luni și MoM (independente de selector) + datele lunii alese.
/// Calculele vin din `StatsAggregator` (BudgetCore).
@MainActor @Observable
final class TrendsModel: MonthNavigating {
    private(set) var period: MonthPeriod
    private(set) var loadError: String?
    private(set) var hasLoaded = false
    private(set) var hasData = false
    private(set) var monthHasData = false
    private(set) var trend: [MonthTotal] = []
    private(set) var comparison: MonthComparison?
    private(set) var slots: [CalendarSlot] = []
    private(set) var heatCells: [HeatCell] = []
    private(set) var weekdays: [WeekdayTotal] = []
    /// Insight-urile lunii alese, narate (text în română). Goală cât timp se calculează sau dacă nu sunt.
    private(set) var insights: [NarratedInsight] = []
    private(set) var isNarrating = false

    private let calendar: Calendar
    private let now: () -> Date
    private let narrator: any InsightNarrating
    private var context: ModelContext?
    private var insightsTask: Task<Void, Never>?

    init(
        calendar: Calendar = .current, now: @escaping () -> Date = { .now },
        narrator: any InsightNarrating = InsightNarratorFactory.make()
    ) {
        self.calendar = calendar
        self.now = now
        self.narrator = narrator
        self.period = MonthPeriod(containing: now(), calendar: calendar)
    }

    func load(context: ModelContext) {
        self.context = context
        reload()
    }

    var canGoForward: Bool { period.end <= now() }

    func shiftMonth(by delta: Int) {
        guard delta < 0 || canGoForward else { return }
        guard let moved = calendar.date(byAdding: .month, value: delta, to: period.start) else { return }
        period = MonthPeriod(containing: moved, calendar: calendar)
        reload()
    }

    var monthTitle: String {
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .month(.wide).year().locale(Self.locale)
        let text = period.start.formatted(style)
        return text.prefix(1).uppercased() + String(text.dropFirst())
    }

    /// Etichetele scurte ale zilelor, începând cu `calendar.firstWeekday`.
    var weekdayLabels: [String] { weekdays.map(\.label) }

    static let locale = Locale(identifier: "ro_RO")

    // MARK: - Încărcare

    private func reload() {
        guard let context else { return }
        do {
            let asOf = now()
            // Un singur fetch pe uniunea intervalelor (6 luni, luna aleasă, luna precedentă); subseturile se derivă după dată.
            let window = fetchWindow(asOf: asOf)
            let all = try SpendingStore(context: context).records(from: window.start, to: window.end)
            let recent = all.filter { $0.date >= window.sixStart && $0.date < window.currentEnd }
            let month = all.filter { $0.date >= period.start && $0.date < period.end }
            // Categoriile se încarcă o singură dată; numele se derivă din ele (ca în `CategoryStore.nodes`).
            let categories = try context.fetch(FetchDescriptor<BudgetCategory>())
            let names = Dictionary(categories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            apply(recent: recent, month: month, asOf: asOf, names: names, categories: categories)
            try refreshInsights(context: context, all: all, names: names, asOf: asOf)
            loadError = nil
        } catch {
            // Fără insights vechi (altă lună) după un eșec de încărcare.
            insightsTask?.cancel()
            insightsTask = nil
            insights = []
            isNarrating = false
            loadError = String(localized: "Nu am putut încărca cheltuielile. Încearcă din nou.")
        }
        hasLoaded = true
    }

    private struct FetchWindow {
        var start: Date
        var end: Date
        var sixStart: Date
        var currentEnd: Date
        var previousStart: Date
    }

    /// [min(început 6 luni, început lună precedentă), max(sfârșit lună curentă, sfârșit lună aleasă)).
    private func fetchWindow(asOf: Date) -> FetchWindow {
        let current = MonthPeriod(containing: asOf, calendar: calendar)
        let sixStart = calendar.date(byAdding: .month, value: -5, to: current.start) ?? current.start
        let previousStart = calendar.date(byAdding: .month, value: -1, to: period.start) ?? period.start
        return FetchWindow(
            start: min(sixStart, previousStart), end: max(current.end, period.end),
            sixStart: sixStart, currentEnd: current.end, previousStart: previousStart)
    }

    private func apply(
        recent: [SpendRecord], month: [SpendRecord], asOf: Date,
        names: [UUID: String], categories: [BudgetCategory]
    ) {
        let currency = BudgetStore.baseCurrency
        trend = StatsAggregator.monthlyTrend(recent, months: 6, asOf: asOf, calendar: calendar, currency: currency)
        let mom = StatsAggregator.monthOverMonth(recent, asOf: asOf, calendar: calendar, currency: currency)
        comparison = makeComparison(mom, names: names, categories: categories)
        monthHasData = !month.isEmpty
        hasData = !recent.isEmpty || !month.isEmpty
        let dayTotals = StatsAggregator.dailyTotals(month, month: period.start, calendar: calendar, currency: currency)
        slots = makeSlots(dayTotals)
        heatCells = makeHeatCells(StatsAggregator.hourWeekdayHeatmap(month, calendar: calendar, currency: currency))
        weekdays = StatsAggregator.weekdayTotals(month, calendar: calendar, currency: currency).map {
            WeekdayTotal(id: $0.weekday, label: weekdayName($0.weekday), total: $0.total)
        }
    }

    // MARK: - Insights

    /// Calculează insight-urile (pur, rapid) și le narează într-un `Task` anulabil, fără a bloca main actor-ul.
    private func refreshInsights(context: ModelContext, all: [SpendRecord], names: [UUID: String], asOf: Date) throws {
        insightsTask?.cancel()
        insightsTask = nil
        // Luna curentă: până azi. Luna trecută (din selector): până la ultima ei zi.
        let insightDate = period.end <= asOf ? period.end.addingTimeInterval(-1) : asOf
        let previousStart = calendar.date(byAdding: .month, value: -1, to: period.start) ?? period.start
        let records = all.filter { $0.date >= previousStart && $0.date < period.end }
        let budgetStore = BudgetStore(context: context)
        let limit = BudgetResolver.effective(try budgetStore.totalBudgetCandidates(), monthKey: period.key)?.limit
        let computed = MonthlyInsights.compute(
            records: records, budgetLimit: limit, currency: BudgetStore.baseCurrency,
            asOf: insightDate, calendar: calendar)
        guard !computed.isEmpty else {
            insights = []
            isNarrating = false
            return
        }
        isNarrating = true
        let narrator = narrator
        insightsTask = Task { [weak self] in
            let narrated = await narrator.narrate(computed, categoryNames: names)
            guard !Task.isCancelled, let self else { return }
            self.insights = narrated
            self.isNarrating = false
        }
    }

    /// Așteaptă narațiunea în curs (folosit în teste).
    func waitForInsights() async {
        await insightsTask?.value
    }

    // MARK: - Derivate

    private func weekdayName(_ weekday: Int) -> String {
        var labelCalendar = calendar
        labelCalendar.locale = Self.locale
        let symbols = labelCalendar.shortWeekdaySymbols
        return symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : ""
    }

    private func makeSlots(_ days: [DayTotal]) -> [CalendarSlot] {
        let peak: Int64 = days.map(\.total.minorUnits).max() ?? 0
        let lead: Int = days.first.map { (calendar.component(.weekday, from: $0.day) - calendar.firstWeekday + 7) % 7 } ?? 0
        var out: [CalendarSlot] = (0..<lead).map { CalendarSlot(id: -($0 + 1), day: nil, total: .zero, intensity: 0) }
        for (index, day) in days.enumerated() {
            out.append(CalendarSlot(
                id: index, day: calendar.component(.day, from: day.day), total: day.total,
                intensity: Self.intensity(day.total.minorUnits, peak: peak)))
        }
        return out
    }

    private func makeHeatCells(_ cells: [HourWeekdayCell]) -> [HeatCell] {
        let peak: Int64 = cells.map(\.total.minorUnits).max() ?? 0
        return cells.filter { $0.total.minorUnits > 0 }.map {
            HeatCell(
                id: $0.weekday * 24 + $0.hour, weekdayLabel: weekdayName($0.weekday), hour: $0.hour,
                total: $0.total, intensity: Self.intensity($0.total.minorUnits, peak: peak))
        }
    }

    private func makeComparison(
        _ mom: MonthOverMonth, names: [UUID: String], categories: [BudgetCategory]
    ) -> MonthComparison {
        let changed: [CategoryDelta] = mom.byCategory.filter { $0.delta.minorUnits != 0 }
        let rows: [CategoryDeltaRow] = changed.prefix(3).map { item in
            CategoryDeltaRow(
                id: item.categoryID?.uuidString ?? "none",
                name: Self.name(of: item.categoryID, names: names),
                color: Self.color(of: item.categoryID, categories: categories),
                delta: item.delta)
        }
        return MonthComparison(
            current: mom.current, previous: mom.previous, delta: mom.delta,
            percentText: mom.ratio.map(Self.percent), rows: rows)
    }

    // MARK: - Helperi (statici)

    /// Double doar pentru opacitatea intensității, nu pentru bani.
    static func intensity(_ value: Int64, peak: Int64) -> Double {
        guard value > 0, peak > 0 else { return 0 }
        return min(1, Double(value) / Double(peak))
    }

    private static func name(of id: UUID?, names: [UUID: String]) -> String {
        guard let id else { return String(localized: "Fără categorie") }
        return names[id] ?? String(localized: "Fără categorie")
    }

    private static func color(of id: UUID?, categories: [BudgetCategory]) -> Color {
        guard let id else { return Color.gray }
        let hex: String? = categories.first { $0.id == id }?.colorHex
        return Neon.color(forCategory: id, hex: hex)
    }

    private static func percent(_ ratio: Decimal) -> String {
        let style = Decimal.FormatStyle.Percent(locale: locale).precision(.fractionLength(0...1))
        let text = ratio.formatted(style)
        return ratio > 0 ? "+" + text : text
    }
}
