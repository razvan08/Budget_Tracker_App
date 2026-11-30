import Accessibility
import BudgetCore
import Charts
import SwiftUI

/// Donut (SectorMark) cu selecție pe unghi: felia aleasă e evidențiată, iar suma ei apare în centru.
struct SpendingDonutChart: View {
    var rows: [SpendingRow]
    var total: Money

    @State private var selectedAngle: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var plotted: [SpendingRow] { rows.filter { $0.plotValue > 0 } }

    private var selected: SpendingRow? {
        Self.row(atAngle: selectedAngle, in: plotted)
    }

    var body: some View {
        chart
            .overlay { center }
            .accessibilityLabel(String(localized: "Distribuția cheltuielilor"))
            .accessibilityValue(MoneyFormatter.format(total))
            .accessibilityChartDescriptor(SpendingChartDescriptor(rows: plotted, currency: total.currency))
            .haptic(.selection, trigger: selected?.id, condition: Self.didSelect)
    }

    private var chart: some View {
        Chart(plotted) { row in
            mark(row)
        }
        .chartAngleSelection(value: $selectedAngle)
        .chartLegend(.hidden)
        .frame(height: 240)
    }

    @ChartContentBuilder
    private func mark(_ row: SpendingRow) -> some ChartContent {
        SectorMark(angle: .value("Sumă", row.plotValue), innerRadius: .ratio(0.62), angularInset: 1.5)
            .cornerRadius(5)
            .foregroundStyle(row.color)
            .opacity(Self.opacity(of: row, selected: selected))
    }

    private var center: some View {
        VStack(spacing: Spacing.xs) {
            AmountText(money: selected?.total ?? total, size: 26).foregroundStyle(.white)
            Text(selected?.title ?? String(localized: "Total"))
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
        .frame(width: 130)
        .animation(reduceMotion ? nil : Motion.snappy, value: selected?.id)
        .allowsHitTesting(false)
    }

    // MARK: - Helperi (statici, tipuri explicite)

    private static func opacity(of row: SpendingRow, selected: SpendingRow?) -> Double {
        guard let selected else { return 1 }
        return selected.id == row.id ? 1 : 0.35
    }

    private static func didSelect(_ old: BreakdownSlice.Kind?, _ new: BreakdownSlice.Kind?) -> Bool {
        new != nil && new != old
    }

    /// Felia în care cade valoarea cumulată `angle` (în unități de plotare, ca să nu depindă de geometrie).
    static func row(atAngle angle: Double?, in rows: [SpendingRow]) -> SpendingRow? {
        guard let angle else { return nil }
        var running: Double = 0
        for row in rows {
            running += row.plotValue
            if angle <= running { return row }
        }
        return nil
    }
}

/// Descriere pentru VoiceOver: fiecare felie = o categorie cu suma ei.
private struct SpendingChartDescriptor: AXChartDescriptorRepresentable {
    var rows: [SpendingRow]
    var currency: Currency

    func makeChartDescriptor() -> AXChartDescriptor {
        let xAxis = AXCategoricalDataAxisDescriptor(
            title: String(localized: "Categorie"), categoryOrder: rows.map(\.title))
        let upper = max(rows.map(\.plotValue).max() ?? 1, 1)
        let currency = self.currency
        let yAxis = AXNumericDataAxisDescriptor(
            title: String(localized: "Sumă"), range: 0...upper, gridlinePositions: []
        ) { value in
            MoneyFormatter.format(Money(minorUnits: Int64(exactly: value.rounded()) ?? 0, currency: currency))
        }
        let points = rows.map { AXDataPoint(x: $0.title, y: $0.plotValue, label: $0.accessibilityText) }
        let series = AXDataSeriesDescriptor(name: String(localized: "Cheltuieli"), isContinuous: false, dataPoints: points)
        return AXChartDescriptor(
            title: String(localized: "Distribuția cheltuielilor"), summary: nil,
            xAxis: xAxis, yAxis: yAxis, additionalAxes: [], series: [series])
    }
}
