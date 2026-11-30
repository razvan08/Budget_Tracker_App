import Accessibility
import BudgetCore
import Charts
import SwiftUI

/// Un punct de plotare (id = poziția în istoric, pentru că două observații pot avea aceeași dată).
struct ProductPricePoint: Identifiable {
    var id: Int
    var date: Date
    /// Double doar pentru plotare (unități minore); nu intră în calcule cu bani.
    var value: Double
}

/// Evoluția prețului: linie + puncte, selecție pe axa X cu `RuleMark` și adnotare glass.
struct ProductPriceChart: View {
    var history: [PriceObservation]
    var summaryText: String

    @State private var selectedDate: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var points: [ProductPricePoint] { Self.points(from: history) }

    private var selectedIndex: Int? {
        Self.nearestIndex(to: selectedDate, in: history)
    }

    private var selected: PriceObservation? {
        guard let selectedIndex else { return nil }
        return history[selectedIndex]
    }

    var body: some View {
        chart
            .accessibilityLabel(summaryText)
            .accessibilityChartDescriptor(
                ProductChartDescriptor(history: history, summary: summaryText))
            .haptic(.selection, trigger: selectedIndex, condition: Self.didSelect)
    }

    private var chart: some View {
        Chart {
            ForEach(points) { point in
                marks(point)
            }
            if let selected {
                rule(selected)
            }
        }
        .chartXSelection(value: $selectedDate)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxis { yAxis }
        .chartXAxis { xAxis }
        .frame(height: 220)
    }

    @ChartContentBuilder
    private func marks(_ point: ProductPricePoint) -> some ChartContent {
        LineMark(x: .value("Data", point.date), y: .value("Preț", point.value))
            .interpolationMethod(.catmullRom)
            .foregroundStyle(Neon.cyan)
        PointMark(x: .value("Data", point.date), y: .value("Preț", point.value))
            .foregroundStyle(Neon.cyan)
            .symbolSize(point.id == selectedIndex ? 90 : 36)
    }

    @ChartContentBuilder
    private func rule(_ observation: PriceObservation) -> some ChartContent {
        RuleMark(x: .value("Selecție", observation.date))
            .foregroundStyle(Color.white.opacity(0.4))
            .annotation(position: .top, overflowResolution: AnnotationOverflowResolution(x: .fit(to: .chart), y: .disabled)) {
                ProductChartAnnotation(observation: observation)
            }
    }

    private var yAxis: some AxisContent {
        AxisMarks(position: .leading) { value in
            AxisValueLabel {
                if let raw = value.as(Double.self) {
                    Text(Self.axisLabel(raw)).foregroundStyle(Color.white.opacity(0.7))
                }
            }
        }
    }

    private var xAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { _ in
            AxisValueLabel(format: Self.dayStyle)
                .foregroundStyle(Color.white.opacity(0.7))
        }
    }

    // MARK: - Helperi (statici, tipuri explicite)

    static let dayStyle: Date.FormatStyle = Date.FormatStyle().day().month(.abbreviated).locale(ProductFormat.locale)

    static func points(from history: [PriceObservation]) -> [ProductPricePoint] {
        var result: [ProductPricePoint] = []
        for (index, item) in history.enumerated() {
            result.append(ProductPricePoint(id: index, date: item.date, value: Double(item.unitPrice.minorUnits)))
        }
        return result
    }

    static func nearestIndex(to date: Date?, in history: [PriceObservation]) -> Int? {
        guard let date, !history.isEmpty else { return nil }
        var bestIndex = 0
        var bestGap = TimeInterval.infinity
        for (index, item) in history.enumerated() {
            let gap = abs(item.date.timeIntervalSince(date))
            if gap < bestGap {
                bestIndex = index
                bestGap = gap
            }
        }
        return bestIndex
    }

    private static func axisLabel(_ raw: Double) -> String {
        let minor = Int64(exactly: raw.rounded()) ?? 0
        return MoneyFormatter.compact(Money(minorUnits: minor, currency: BudgetStore.baseCurrency))
    }

    private static func didSelect(_ old: Int?, _ new: Int?) -> Bool {
        new != nil && new != old
    }
}

/// Adnotarea glass: prețul, data și magazinul observației selectate.
private struct ProductChartAnnotation: View {
    var observation: PriceObservation

    var body: some View {
        VStack(spacing: Spacing.xs) {
            Text(MoneyFormatter.format(observation.unitPrice))
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
            Text(ProductFormat.date(observation.date)).font(.caption)
            if let name = observation.merchantName {
                Text(name).font(.caption2).foregroundStyle(.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white)
        .padding(Spacing.s)
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.chip))
    }
}

/// Descriere pentru VoiceOver: fiecare observație = o dată cu prețul ei.
private struct ProductChartDescriptor: AXChartDescriptorRepresentable {
    var history: [PriceObservation]
    var summary: String

    func makeChartDescriptor() -> AXChartDescriptor {
        let stamps = history.map { $0.date.timeIntervalSince1970 }
        let lower = stamps.min() ?? 0
        let upper = max(stamps.max() ?? 1, lower + 1)
        let xAxis = AXNumericDataAxisDescriptor(
            title: String(localized: "Data"), range: lower...upper, gridlinePositions: []
        ) { value in
            ProductFormat.date(Date(timeIntervalSince1970: value))
        }
        let values = history.map { Double($0.unitPrice.minorUnits) }
        let top = max(values.max() ?? 1, 1)
        let yAxis = AXNumericDataAxisDescriptor(
            title: String(localized: "Preț"), range: 0...top, gridlinePositions: []
        ) { value in
            MoneyFormatter.format(
                Money(minorUnits: Int64(exactly: value.rounded()) ?? 0, currency: BudgetStore.baseCurrency))
        }
        var dataPoints: [AXDataPoint] = []
        for item in history {
            let label = MoneyFormatter.format(item.unitPrice) + ", " + ProductFormat.date(item.date)
            dataPoints.append(AXDataPoint(
                x: item.date.timeIntervalSince1970, y: Double(item.unitPrice.minorUnits), label: label))
        }
        let series = AXDataSeriesDescriptor(
            name: String(localized: "Prețuri"), isContinuous: true, dataPoints: dataPoints)
        return AXChartDescriptor(
            title: String(localized: "Evoluția prețului"), summary: summary,
            xAxis: xAxis, yAxis: yAxis, additionalAxes: [], series: [series])
    }
}
