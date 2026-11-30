import BudgetCore
import SwiftData
import SwiftUI

/// Ecranul „Tendințe”: trend pe 6 luni, comparație lună-la-lună, calendar și distribuția pe ore/zile.
/// Se împinge în `NavigationStack`-ul apelantului (fără stack propriu).
struct TrendsView: View {
    @Environment(\.modelContext) private var context
    @State private var model = TrendsModel()

    var body: some View {
        ZStack {
            NeonBackground().ignoresSafeArea()
            ScrollView { content.padding(Spacing.l) }
        }
        .navigationTitle("Tendințe")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) { SpendingMonthSelector(model: model) }
        .onAppear { model.load(context: context) }
    }

    @ViewBuilder
    private var content: some View {
        VStack(spacing: Spacing.l) {
            if let error = model.loadError {
                Text(error).foregroundStyle(Neon.red)
            }
            if model.hasLoaded && !model.hasData && model.loadError == nil {
                emptyCard
            } else if model.hasData {
                InsightsCard(
                    insights: model.insights, isNarrating: model.isNarrating, monthHasData: model.monthHasData)
                overviewCards
                monthCards
            }
        }
    }

    private var emptyCard: some View {
        GlassCard { emptyState }
    }

    private var emptyState: some View {
        EmptyState(
            symbol: "chart.bar",
            title: String(localized: "Nicio cheltuială în această perioadă"),
            message: String(localized: "Când adaugi cheltuieli, vei vedea aici tendințele."))
    }

    @ViewBuilder
    private var overviewCards: some View {
        card(title: "Evoluție lunară") { MonthlyTrendChart(months: model.trend) }
        if let comparison = model.comparison {
            card(title: "Față de luna trecută") { MonthOverMonthCard(comparison: comparison) }
        }
    }

    @ViewBuilder
    private var monthCards: some View {
        if model.monthHasData {
            card(title: "Calendar cheltuieli") {
                CalendarHeatmap(slots: model.slots, weekdayLabels: model.weekdayLabels)
            }
            card(title: "Ore și zile") { HourWeekdayHeatmap(cells: model.heatCells, labels: model.weekdayLabels) }
            card(title: "Pe zile ale săptămânii") { WeekdayBarChart(days: model.weekdays) }
        } else {
            GlassCard { emptyState }
        }
    }

    private func card<Content: View>(
        title: LocalizedStringKey, @ViewBuilder content: () -> Content
    ) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text(title).font(.headline).foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                content()
            }
        }
    }
}

/// „Luna asta până azi” vs „Aceeași perioadă luna trecută”, delta cu semn și top 3 categorii.
struct MonthOverMonthCard: View {
    var comparison: MonthComparison

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .top, spacing: Spacing.m) {
                column(title: "Luna asta până azi", money: comparison.current)
                column(title: "Aceeași perioadă luna trecută", money: comparison.previous)
            }
            deltaLine
            ForEach(comparison.rows) { row in
                rowView(row)
            }
        }
    }

    private func column(title: LocalizedStringKey, money: Money) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.75))
            AmountText(money: money, size: 20).foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var deltaLine: some View {
        let color = Self.color(forDelta: comparison.delta)
        let percent: String = comparison.percentText.map { " (\($0))" } ?? ""
        return Text(MoneyFormatter.format(comparison.delta, showSign: true) + percent)
            .font(.title3.weight(.heavy))
            .monospacedDigit()
            .foregroundStyle(color)
    }

    private func rowView(_ row: CategoryDeltaRow) -> some View {
        HStack(spacing: Spacing.m) {
            Circle().fill(row.color).frame(width: 12, height: 12).accessibilityHidden(true)
            Text(row.name).font(.subheadline).foregroundStyle(.white).lineLimit(2)
            Spacer(minLength: Spacing.s)
            Text(MoneyFormatter.format(row.delta, showSign: true))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Self.color(forDelta: row.delta))
        }
        .accessibilityElement(children: .combine)
    }

    /// Roșu dacă s-a cheltuit mai mult, verde dacă mai puțin.
    private static func color(forDelta delta: Money) -> Color {
        if delta.minorUnits > 0 { return Neon.red }
        if delta.minorUnits < 0 { return Neon.lime }
        return Color.white
    }
}

/// Card pentru „Acasă”: link către ecranul „Tendințe”.
struct TrendsEntryCard: View {
    var body: some View {
        NavigationLink {
            TrendsView()
        } label: {
            GlassCard { label }
        }
        .buttonStyle(.plain)
    }

    private var label: some View {
        HStack {
            Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(Neon.cyan)
            Text("Tendințe").font(.headline).foregroundStyle(.white)
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.white.opacity(0.7))
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Preview

/// Date sintetice: câteva luni de cheltuieli la ore diferite, în categorii inventate.
@MainActor
enum TrendsPreviewData {
    static func container() -> ModelContainer? {
        guard let container = try? PersistenceController.makeContainer(inMemory: true) else { return nil }
        let context = container.mainContext
        let store = CategoryStore(context: context)
        guard let food = try? store.create(name: "Mâncare Test", icon: "fork.knife", colorHex: "#B6FF3B", parentID: nil),
              let transport = try? store.create(name: "Transport Test", icon: "car", colorHex: "#00E5FF", parentID: nil)
        else { return nil }
        let shop = BudgetMerchant(canonicalName: "Magazin Test")
        context.insert(shop)
        for index in 0..<60 {
            let tx = BudgetTransaction(amountMinor: Int64(1_500 + (index * 937) % 9_000), date: date(index))
            tx.category = index % 3 == 0 ? transport : food
            tx.merchant = index % 2 == 0 ? shop : nil
            context.insert(tx)
        }
        try? context.save()
        return container
    }

    private static func date(_ index: Int) -> Date {
        let hours = -(index * 53 % (24 * 150))
        return Calendar.current.date(byAdding: .hour, value: hours, to: .now) ?? .now
    }
}

#Preview("TrendsView") {
    if let container = TrendsPreviewData.container() {
        NavigationStack { TrendsView() }
            .modelContainer(container)
    }
}

#Preview("TrendsView gol") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        NavigationStack { TrendsView() }
            .modelContainer(container)
    }
}
