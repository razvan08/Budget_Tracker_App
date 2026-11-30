import BudgetCore
import SwiftUI
import WidgetKit

// MARK: - Inel static (fără animații: widget-urile nu animă la apariție)

struct WidgetRing: View {
    let progress: Decimal
    let level: BudgetLevel
    var lineWidth: CGFloat = 8

    private var value: Double {
        let d = NSDecimalNumber(decimal: progress).doubleValue  // permis doar pentru desen
        return d.isFinite ? min(max(d, 0), 1) : 0
    }

    private var colors: [Color] {
        switch level {
        case .ok: [Neon.cyan, Neon.magenta]
        case .warning: [Neon.amber.opacity(0.8), Neon.amber]
        case .over: [Neon.red, Neon.red.opacity(0.75)]
        }
    }

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(value, 0.01))
                .stroke(AngularGradient(colors: colors, center: .center, startAngle: .degrees(0),
                                        endAngle: .degrees(360 * max(value, 0.01))),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .widgetAccentable()
    }
}

private func percentText(_ progress: Decimal) -> String {
    var value = progress * 100
    var rounded = Decimal()
    NSDecimalRound(&rounded, &value, 0, .plain)
    return "\(NSDecimalNumber(decimal: rounded).intValue)%"
}

// MARK: - Intrarea principală

struct BudgetWidgetView: View {
    let entry: BudgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .redacted(reason: entry.isLocked ? .privacy : [])
            .containerBackground(for: .widget) { background }
    }

    @ViewBuilder private var background: some View {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline:
            Color.clear
        default:
            LinearGradient(colors: [Surface.bg, Surface.black], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    @ViewBuilder private var content: some View {
        let state = entry.state
        switch family {
        case .systemSmall: SmallView(state: state)
        case .systemMedium: MediumView(state: state, recent: entry.snapshot?.recent ?? [])
        case .accessoryCircular: CircularView(state: state)
        case .accessoryRectangular: RectangularView(state: state)
        case .accessoryInline: InlineView(state: state)
        default: SmallView(state: state)
        }
    }
}

// MARK: - Stare „Deschide aplicația” (fără sume)

private struct OpenAppView: View {
    var body: some View {
        VStack(spacing: Spacing.s) {
            Image(systemName: "chart.pie.fill").font(.title2).foregroundStyle(Neon.cyan).widgetAccentable()
            Text("Deschide aplicația").font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Small

private struct SmallView: View {
    let state: WidgetBudgetState

    var body: some View {
        switch state {
        case .stale:
            OpenAppView()
        case .noBudget(let spent):
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Cheltuit luna asta").font(.caption.weight(.semibold)).foregroundStyle(Neon.cyan).widgetAccentable()
                Spacer(minLength: 0)
                Text(verbatim: MoneyFormatter.format(spent))
                    .font(.system(.title2, design: .rounded).weight(.heavy)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1).foregroundStyle(.white).privacySensitive()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .budget(_, _, _, let safeToday, let progress, let level):
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Rămas azi").font(.caption.weight(.semibold)).foregroundStyle(Neon.cyan).widgetAccentable()
                Text(verbatim: MoneyFormatter.format(safeToday))
                    .font(.system(.title2, design: .rounded).weight(.heavy)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1).foregroundStyle(.white).privacySensitive()
                Spacer(minLength: 0)
                HStack(spacing: Spacing.s) {
                    WidgetRing(progress: progress, level: level, lineWidth: 6)
                        .frame(width: 34, height: 34).privacySensitive()
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: percentText(progress)).font(.footnote.weight(.bold)).monospacedDigit()
                            .foregroundStyle(.white).privacySensitive()
                        Text("din buget").font(.caption2).foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Medium

private struct MediumView: View {
    let state: WidgetBudgetState
    let recent: [WidgetSnapshot.RecentExpense]

    var body: some View {
        if case .stale = state {
            OpenAppView()
        } else {
            HStack(alignment: .center, spacing: Spacing.l) {
                left.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: Spacing.s) {
                    if recent.isEmpty {
                        Text("Nicio cheltuială încă").font(.footnote).foregroundStyle(.white.opacity(0.7))
                    }
                    ForEach(Array(recent.prefix(3).enumerated()), id: \.offset) { _, item in
                        RecentRow(item: item)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var left: some View {
        switch state {
        case .budget(_, _, let remaining, _, let progress, let level):
            VStack(spacing: Spacing.xs) {
                WidgetRing(progress: progress, level: level, lineWidth: 9)
                    .frame(width: 72, height: 72).privacySensitive()
                    .overlay {
                        Text(verbatim: percentText(progress)).font(.footnote.weight(.heavy)).monospacedDigit()
                            .foregroundStyle(.white).privacySensitive()
                    }
                Text("Rămas luna asta").font(.caption2).foregroundStyle(Neon.cyan).widgetAccentable()
                Text(verbatim: MoneyFormatter.format(remaining)).font(.footnote.weight(.bold)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1).foregroundStyle(.white).privacySensitive()
            }
        case .noBudget(let spent):
            VStack(spacing: Spacing.xs) {
                Text("Cheltuit luna asta").font(.caption.weight(.semibold)).foregroundStyle(Neon.cyan).widgetAccentable()
                Text(verbatim: MoneyFormatter.format(spent))
                    .font(.system(.title3, design: .rounded).weight(.heavy)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1).foregroundStyle(.white).privacySensitive()
            }
        case .stale:
            EmptyView()
        }
    }
}

private struct RecentRow: View {
    let item: WidgetSnapshot.RecentExpense

    var body: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: item.categorySymbol ?? "creditcard")
                .font(.caption).foregroundStyle(Neon.cyan).frame(width: 18).widgetAccentable()
                .privacySensitive()
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: item.title).font(.caption.weight(.semibold)).lineLimit(1)
                    .foregroundStyle(.white).privacySensitive()
                Text(verbatim: MoneyFormatter.format(Money(minorUnits: item.amountMinor, currency: Currency(rawValue: item.currency))))
                    .font(.caption2).monospacedDigit().lineLimit(1)
                    .foregroundStyle(.white.opacity(0.75)).privacySensitive()
            }
        }
    }
}

// MARK: - Accessory

private struct CircularView: View {
    let state: WidgetBudgetState

    var body: some View {
        switch state {
        case .budget(_, _, _, _, let progress, _):
            Gauge(value: min(max(NSDecimalNumber(decimal: progress).doubleValue, 0), 1)) {
                Image(systemName: "wallet.bifold.fill")
            } currentValueLabel: {
                Text(verbatim: percentText(progress)).monospacedDigit()
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .privacySensitive()
        case .noBudget(let spent):
            VStack(spacing: 0) {
                Image(systemName: "wallet.bifold.fill").widgetAccentable()
                Text(verbatim: MoneyFormatter.compact(spent)).font(.caption.weight(.bold)).monospacedDigit()
                    .privacySensitive()
            }
        case .stale:
            Image(systemName: "chart.pie.fill").widgetAccentable()
        }
    }
}

private struct RectangularView: View {
    let state: WidgetBudgetState

    var body: some View {
        switch state {
        case .stale:
            Text("Deschide aplicația").font(.footnote.weight(.semibold))
        case .noBudget(let spent):
            VStack(alignment: .leading, spacing: 2) {
                Text("Cheltuit luna asta").font(.caption.weight(.semibold)).widgetAccentable()
                Text(verbatim: MoneyFormatter.format(spent)).font(.headline).monospacedDigit().privacySensitive()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .budget(let spent, let limit, _, let safeToday, _, _):
            VStack(alignment: .leading, spacing: 2) {
                Text("Rămas azi").font(.caption.weight(.semibold)).widgetAccentable()
                Text(verbatim: MoneyFormatter.format(safeToday)).font(.headline).monospacedDigit().privacySensitive()
                Text(verbatim: "\(MoneyFormatter.compact(spent)) / \(MoneyFormatter.compact(limit))")
                    .font(.caption2).monospacedDigit().privacySensitive()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct InlineView: View {
    let state: WidgetBudgetState

    var body: some View {
        switch state {
        case .stale:
            Text("Deschide aplicația")
        case .noBudget(let spent):
            Text("Luna: \(MoneyFormatter.format(spent))").privacySensitive()
        case .budget(_, _, _, let safeToday, _, _):
            Text("Azi: \(MoneyFormatter.format(safeToday))").privacySensitive()
        }
    }
}

// MARK: - Previews (date sintetice)

// `timeline:` acceptă doar intrări individuale (TimelineEntryBuilder), nu un array.
private enum PreviewEntries {
    static var normal: BudgetEntry { BudgetEntry.sample(at: .now) }
    static var warning: BudgetEntry { BudgetEntry.sample(at: .now, spentMinor: 255_000) }
    static var over: BudgetEntry { BudgetEntry.sample(at: .now, spentMinor: 320_000) }
    static var noBudget: BudgetEntry { BudgetEntry.sample(at: .now, limitMinor: nil) }
    static var locked: BudgetEntry { BudgetEntry.sample(at: .now, locked: true) }
    static var empty: BudgetEntry { BudgetEntry(date: .now, snapshot: nil, isLocked: false) }
}

#Preview("Mic", as: .systemSmall) { BudgetSummaryWidget() } timeline: {
    PreviewEntries.normal; PreviewEntries.warning; PreviewEntries.over
    PreviewEntries.noBudget; PreviewEntries.locked; PreviewEntries.empty
}
#Preview("Mediu", as: .systemMedium) { BudgetSummaryWidget() } timeline: {
    PreviewEntries.normal; PreviewEntries.over; PreviewEntries.locked; PreviewEntries.empty
}
#Preview("Cerc", as: .accessoryCircular) { BudgetLockScreenWidget() } timeline: {
    PreviewEntries.normal; PreviewEntries.warning; PreviewEntries.locked
}
#Preview("Dreptunghi", as: .accessoryRectangular) { BudgetLockScreenWidget() } timeline: {
    PreviewEntries.normal; PreviewEntries.noBudget; PreviewEntries.empty
}
#Preview("Rând", as: .accessoryInline) { BudgetLockScreenWidget() } timeline: {
    PreviewEntries.normal; PreviewEntries.over
}
