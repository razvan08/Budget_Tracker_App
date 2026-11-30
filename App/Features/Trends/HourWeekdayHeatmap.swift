import BudgetCore
import Charts
import SwiftUI

/// Matrice zi a săptămânii × oră (RectangleMark), cu intensitate relativă la maximul lunii.
struct HourWeekdayHeatmap: View {
    var cells: [HeatCell]
    var labels: [String]

    var body: some View {
        chart
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.summary(cells))
    }

    private var chart: some View {
        Chart(cells) { cell in
            mark(cell)
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: labels)
        .chartXAxis { xAxis }
        .chartYAxis { yAxis }
        .frame(height: 220)
    }

    @ChartContentBuilder
    private func mark(_ cell: HeatCell) -> some ChartContent {
        RectangleMark(
            xStart: .value("Oră", cell.hour), xEnd: .value("Oră", cell.hour + 1),
            y: .value("Zi", cell.weekdayLabel), height: .ratio(0.9)
        )
        // Double doar pentru opacitatea intensității.
        .foregroundStyle(Neon.magenta.opacity(0.2 + 0.8 * cell.intensity))
    }

    private var xAxis: some AxisContent {
        AxisMarks(values: [0, 6, 12, 18, 24]) { _ in
            AxisValueLabel().foregroundStyle(Color.white.opacity(0.7))
        }
    }

    private var yAxis: some AxisContent {
        AxisMarks { _ in
            AxisValueLabel().foregroundStyle(Color.white.opacity(0.7))
        }
    }

    static func summary(_ cells: [HeatCell]) -> String {
        guard let top = cells.max(by: { $0.total < $1.total }) else {
            return String(localized: "Nicio cheltuială în această perioadă")
        }
        let day = top.weekdayLabel, hour = top.hour, amount = MoneyFormatter.format(top.total)
        return String(localized: "Intervalul cu cele mai mari cheltuieli: \(day), ora \(hour), \(amount)")
    }
}

/// Bare „pe zile ale săptămânii” (din `weekdayTotals`).
struct WeekdayBarChart: View {
    var days: [WeekdayTotal]

    var body: some View {
        chart
            .accessibilityLabel(Self.summary(days))
            .accessibilityChartDescriptor(descriptor)
    }

    private var chart: some View {
        Chart(days) { day in
            BarMark(x: .value("Zi", day.label), y: .value("Sumă", day.plotValue))
                .foregroundStyle(Neon.magenta)
                .cornerRadius(5)
        }
        .chartXScale(domain: days.map(\.label))
        .chartYAxis(.hidden)
        .frame(height: 140)
    }

    private var descriptor: TrendsChartDescriptor {
        TrendsChartDescriptor(
            title: String(localized: "Pe zile ale săptămânii"), xTitle: String(localized: "Zi"),
            labels: days.map(\.label), values: days.map(\.plotValue),
            texts: days.map { MoneyFormatter.format($0.total) },
            currency: days.first?.total.currency ?? BudgetStore.baseCurrency)
    }

    static func summary(_ days: [WeekdayTotal]) -> String {
        guard let top = days.max(by: { $0.total < $1.total }), top.total.minorUnits > 0 else {
            return String(localized: "Nicio cheltuială în această perioadă")
        }
        let day = top.label, amount = MoneyFormatter.format(top.total)
        return String(localized: "Ziua săptămânii cu cele mai mari cheltuieli: \(day), \(amount)")
    }
}
