import BudgetCore
import SwiftData
import SwiftUI

/// Detaliul unui produs: sumar, evoluția prețului și comparația pe magazine.
struct ProductDetailView: View {
    @Environment(\.modelContext) private var context
    @State private var model: ProductDetailModel
    var title: String

    init(productID: UUID, title: String) {
        let initial = ProductDetailModel(productID: productID)
        _model = State(initialValue: initial)
        self.title = title
    }

    var body: some View {
        ZStack {
            NeonBackground().ignoresSafeArea()
            ScrollView { content.padding(Spacing.l) }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.load(context: context) }
    }

    @ViewBuilder
    private var content: some View {
        VStack(spacing: Spacing.l) {
            if let error = model.loadError {
                Text(error).foregroundStyle(Neon.red)
            }
            if let summary = model.summary {
                ProductSummaryCard(summary: summary)
                chartCard(summary)
                storesCard
            } else {
                emptyCard
            }
        }
    }

    private var emptyCard: some View {
        GlassCard {
            EmptyState(
                symbol: "chart.line.uptrend.xyaxis",
                title: String(localized: "Nu există prețuri"),
                message: String(localized: "Acest produs nu are încă prețuri înregistrate."))
        }
    }

    private func chartCard(_ summary: PriceSummary) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Evoluția prețului").font(.headline).foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                ProductPriceChart(
                    history: model.history,
                    summaryText: ProductDetailModel.chartSummary(title: title, summary: summary))
            }
        }
    }

    private var storesCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Pe magazine").font(.headline).foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                ForEach(model.stores) { store in
                    ProductStoreRow(
                        store: store,
                        showsBadge: ProductDetailModel.showsCheapestBadge(store, among: model.stores))
                }
            }
        }
    }
}

/// Card cu ultimul preț, variația față de precedentul și minim / maxim / medie.
struct ProductSummaryCard: View {
    var summary: PriceSummary

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Ultimul preț").font(.subheadline).foregroundStyle(.white.opacity(0.75))
                AmountText(money: summary.last.unitPrice).foregroundStyle(.white)
                changeLine
                HStack(spacing: Spacing.l) {
                    stat(String(localized: "Minim"), summary.minimum)
                    stat(String(localized: "Maxim"), summary.maximum)
                    stat(String(localized: "Medie"), summary.average)
                }
            }
        }
    }

    @ViewBuilder
    private var changeLine: some View {
        if let text = ProductDetailModel.changeText(summary) {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ProductDetailModel.changeColor(summary.changeFromPrevious))
                .accessibilityLabel(String(localized: "Față de prețul anterior: \(text)"))
        }
    }

    private func stat(_ label: String, _ money: Money) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.7))
            Text(MoneyFormatter.format(money))
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Un magazin: nume, data ultimului preț și media, prețul curent și badge-ul „Cel mai ieftin”.
struct ProductStoreRow: View {
    var store: StorePrice
    var showsBadge: Bool

    var body: some View {
        HStack(spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(ProductDetailModel.storeName(store))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                Text(detail).font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            Spacer(minLength: Spacing.s)
            VStack(alignment: .trailing, spacing: Spacing.xs) {
                Text(MoneyFormatter.format(store.lastPrice))
                    .font(.body.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                if showsBadge { badge }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let average = MoneyFormatter.format(store.averagePrice)
        return ProductFormat.date(store.lastDate) + " · " + String(localized: "medie \(average)")
    }

    private var badge: some View {
        Text("Cel mai ieftin")
            .font(.caption2.weight(.bold))
            .foregroundStyle(Color.black)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xs)
            .background(Neon.lime, in: Capsule())
    }
}

#Preview("Detaliu produs") {
    if let seeded = ProductsPreviewData.seed() {
        NavigationStack {
            ProductDetailView(productID: seeded.productID, title: "Lapte Brand A 1 L")
        }
        .modelContainer(seeded.container)
    }
}

#Preview("Detaliu produs — fără prețuri") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        NavigationStack { ProductDetailView(productID: UUID(), title: "Produs") }
            .modelContainer(container)
    }
}
