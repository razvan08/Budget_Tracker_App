import Accessibility
import BudgetCore
import Charts
import SwiftUI

/// Bare pe ultimele luni: luna curentă (sau cea selectată) e evidențiată; scrub cu RuleMark și adnotare glass.
struct MonthlyTrendChart: View {
    var months: [MonthTotal]

    @State private var selectedDate: Date?

    private var selected: MonthTotal? { Self.month(at: selectedDate, in: months) }

    var body: some View {
        chart
            .accessibilityLabel(Self.summary(months))
            .accessibilityChartDescriptor(descriptor)
            .haptic(.selection, trigger: selected?.id, condition: Self.didSelect)
    }

    private var chart: some View {
        Chart {
            ForEach(months) { month in
                bar(month)
            }
            if let selected {
                rule(selected)
            }
        }
        .chartXSelection(value: $selectedDate)
        .chartXAxis { xAxis }
        .chartYAxis { yAxis }
        .frame(height: 200)
    }

    @ChartContentBuilder
    private func bar(_ month: MonthTotal) -> some ChartContent {
        BarMark(x: .value("Lună", month.start, unit: .month), y: .value("Sumă", Self.plot(month)))
            .foregroundStyle(Self.color(of: month, highlighted: selected?.id ?? months.last?.id))
            .cornerRadius(6)
    }

    @ChartContentBuilder
    private func rule(_ month: MonthTotal) -> some ChartContent {
        RuleMark(x: .value("Lună", month.start, unit: .month))
            .foregroundStyle(Color.white.opacity(0.4))
            .annotation(
                position: .top, spacing: 4,
                overflowResolution: AnnotationOverflowResolution(x: .fit(to: .chart), y: .disabled)
            ) {
                Self.badge(MoneyFormatter.format(month.total))
            }
    }

    private var xAxis: some AxisContent {
        AxisMarks(values: .stride(by: .month)) { _ in
            AxisValueLabel(format: Self.monthStyle).foregroundStyle(Color.white.opacity(0.6))
        }
    }

    private var yAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 3)) { value in
            AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
            AxisValueLabel { Text(Self.axisText(value)) }.foregroundStyle(Color.white.opacity(0.4))
        }
    }

    private var descriptor: TrendsChartDescriptor {
        TrendsChartDescriptor(
            title: String(localized: "Evoluție lunară"), xTitle: String(localized: "Lună"),
            labels: months.map { Self.monthLabel($0.start) }, values: months.map(Self.plot),
            texts: months.map { MoneyFormatter.format($0.total) },
            currency: months.first?.total.currency ?? BudgetStore.baseCurrency)
    }

    // MARK: - Helperi (statici, tipuri explicite)

    static let monthStyle: Date.FormatStyle = Date.FormatStyle().month(.abbreviated).locale(TrendsModel.locale)

    /// Double doar pentru plotare (rambursările <0 nu se desenează).
    static func plot(_ month: MonthTotal) -> Double { Double(max(0, month.total.minorUnits)) }

    private static func color(of month: MonthTotal, highlighted: String?) -> Color {
        month.id == highlighted ? Neon.cyan : Neon.cyan.opacity(0.35)
    }

    private static func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xs)
            .glassEffect(.regular, in: .capsule)
    }

    private static func didSelect(_ old: String?, _ new: String?) -> Bool {
        new != nil && new != old
    }

    /// Luna care conține data selectată (ultima cu `start <= date`).
    static func month(at date: Date?, in months: [MonthTotal]) -> MonthTotal? {
        guard let date else { return nil }
        return months.last { $0.start <= date } ?? months.first
    }

    /// Format scurt pe axă: „1,2k” (valoarea e în unități minore; Double doar pentru etichetă).
    private static func axisText(_ value: AxisValue) -> String {
        guard let minor = value.as(Double.self) else { return "" }
        let major = minor / Double(Currency.ron.minorUnitScale)
        if abs(major) < 1000 { return major.formatted(.number.precision(.fractionLength(0)).locale(TrendsModel.locale)) }
        let short = (major / 1000).formatted(.number.precision(.fractionLength(0...1)).locale(TrendsModel.locale))
        return short + "k"
    }

    private static func monthLabel(_ date: Date) -> String {
        date.formatted(monthStyle)
    }

    static func summary(_ months: [MonthTotal]) -> String {
        guard let top = months.max(by: { $0.total < $1.total }), top.total.minorUnits > 0 else {
            return String(localized: "Nicio cheltuială în această perioadă")
        }
        let name = top.start.formatted(Date.FormatStyle().month(.wide).year().locale(TrendsModel.locale))
        let amount = MoneyFormatter.format(top.total)
        return String(localized: "Luna cu cele mai mari cheltuieli: \(name), \(amount)")
    }
}

/// Descriere VoiceOver generică: puncte categorice (etichetă → sumă), refolosită de trend și de barele pe zile.
struct TrendsChartDescriptor: AXChartDescriptorRepresentable {
    var title: String
    var xTitle: String
    var labels: [String]
    var values: [Double]
    var texts: [String]
    var currency: Currency

    func makeChartDescriptor() -> AXChartDescriptor {
        let xAxis = AXCategoricalDataAxisDescriptor(title: xTitle, categoryOrder: labels)
        let upper = max(values.max() ?? 1, 1)
        let currency = self.currency
        let yAxis = AXNumericDataAxisDescriptor(
            title: String(localized: "Sumă"), range: 0...upper, gridlinePositions: []
        ) { value in
            MoneyFormatter.format(Money(minorUnits: Int64(exactly: value.rounded()) ?? 0, currency: currency))
        }
        let points: [AXDataPoint] = labels.indices.map { index in
            AXDataPoint(x: labels[index], y: values[index], label: "\(labels[index]), \(texts[index])")
        }
        let series = AXDataSeriesDescriptor(name: title, isContinuous: false, dataPoints: points)
        return AXChartDescriptor(
            title: title, summary: nil, xAxis: xAxis, yAxis: yAxis, additionalAxes: [], series: [series])
    }
}
