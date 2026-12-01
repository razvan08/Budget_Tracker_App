import BudgetCore
import Observation
import SwiftData
import SwiftUI

/// Rădăcina fluxului: deține modelul (luna rămâne aleasă pe tot parcursul navigării).
/// Se împinge în `NavigationStack`-ul apelantului (fără stack propriu). Navigarea din flux folosește
/// exclusiv `NavigationLink { view }` (fără `navigationDestination(for:)`), ca să nu se amestece cu
/// link-ul bazat pe view din `SpendingEntryCard` (altfel stiva se inversează și apare rădăcina).
struct SpendingRootView: View {
    @State private var model = SpendingModel()

    var body: some View {
        SpendingBreakdownView(model: model, level: .root)
    }
}

/// Destinația unui nivel: produse pentru `.products`, altfel defalcarea generică.
struct SpendingDestinationView: View {
    var model: SpendingModel
    var level: SpendingLevel

    var body: some View {
        if case .products(let merchantID) = level {
            SpendingProductsView(model: model, merchantID: merchantID)
        } else {
            SpendingBreakdownView(model: model, level: level)
        }
    }
}

/// Ecranul generic pentru un nivel: categorii, subcategorii sau comercianți.
struct SpendingBreakdownView: View {
    @Environment(\.modelContext) private var context
    var model: SpendingModel
    var level: SpendingLevel

    var body: some View {
        ZStack {
            NeonBackground().ignoresSafeArea()
            ScrollView { content.padding(Spacing.l) }
        }
        .navigationTitle(model.title(for: level))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) { SpendingMonthSelector(model: model) }
        .onAppear { model.load(context: context) }
    }

    @ViewBuilder
    private var content: some View {
        let rows = model.rows(for: level)
        VStack(spacing: Spacing.l) {
            if let error = model.loadError {
                Text(error).foregroundStyle(Neon.red)
            }
            if rows.isEmpty {
                emptyCard
            } else {
                loaded(rows)
            }
        }
    }

    @ViewBuilder
    private func loaded(_ rows: [SpendingRow]) -> some View {
        if !isMerchantLevel {
            chartCard(rows)
        }
        listCard(rows)
    }

    private var isMerchantLevel: Bool {
        switch level {
        case .merchants, .directMerchants: return true
        case .root, .children, .products: return false
        }
    }

    private var emptyCard: some View {
        GlassCard {
            EmptyState(
                symbol: "chart.pie",
                title: String(localized: "Nicio cheltuială în luna aceasta"),
                message: String(localized: "Când adaugi cheltuieli, le vei vedea defalcate aici."))
        }
    }

    private func chartCard(_ rows: [SpendingRow]) -> some View {
        GlassCard {
            SpendingDonutChart(rows: rows, total: Self.total(of: rows))
                .id(model.period.key)
        }
    }

    private func listCard(_ rows: [SpendingRow]) -> some View {
        GlassCard {
            VStack(spacing: Spacing.m) {
                ForEach(rows) { row in
                    rowLink(row)
                }
            }
        }
    }

    @ViewBuilder
    private func rowLink(_ row: SpendingRow) -> some View {
        if let destination = row.destination {
            NavigationLink {
                SpendingDestinationView(model: model, level: destination)
            } label: {
                SpendingRowView(row: row, showsChevron: true)
            }
            .buttonStyle(.plain)
        } else {
            SpendingRowView(row: row, showsChevron: false)
        }
    }

    /// Suma pozitivă a feliilor (ce acoperă donutul).
    private static func total(of rows: [SpendingRow]) -> Money {
        let sum = rows.reduce(Int64(0)) { $0 &+ max(0, $1.total.minorUnits) }
        return Money(minorUnits: sum, currency: rows.first?.total.currency ?? BudgetStore.baseCurrency)
    }
}

/// Un rând din listă: culoare/avatar, titlu, nr. tranzacții, sumă și procent.
struct SpendingRowView: View {
    var row: SpendingRow
    var showsChevron: Bool

    var body: some View {
        HStack(spacing: Spacing.m) {
            leading
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(row.title).font(.body.weight(.semibold)).foregroundStyle(.white)
                Text(row.countText).font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            Spacer(minLength: Spacing.s)
            VStack(alignment: .trailing, spacing: Spacing.xs) {
                Text(row.amountText).font(.body.weight(.bold)).monospacedDigit().foregroundStyle(.white)
                Text(row.percentText).font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            if showsChevron {
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.white.opacity(0.7))
                .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityText)
    }

    @ViewBuilder
    private var leading: some View {
        if row.isMerchant {
            MerchantAvatar(name: row.title, color: row.color, size: 40)
        } else {
            Circle().fill(row.color).frame(width: 14, height: 14).frame(width: 40)
        }
    }
}

/// Ce are nevoie selectorul de lună de la un model (SpendingModel, TrendsModel).
@MainActor
protocol MonthNavigating: AnyObject, Observable {
    var period: MonthPeriod { get }
    var monthTitle: String { get }
    var canGoForward: Bool { get }
    func shiftMonth(by delta: Int)
}

extension SpendingModel: MonthNavigating {}

/// Selector de lună (înapoi/înainte, fără luni din viitor), lipit sus.
/// Butoanele au zonă de atingere de minimum 44×44 pt (iconița singură e ~17 pt și pe iOS 26 atingerile
/// ratau butonul sau erau înghițite de bara de navigare / scroll-edge).
struct SpendingMonthSelector<Model: MonthNavigating>: View {
    var model: Model

    var body: some View {
        HStack {
            arrowButton(
                symbol: "chevron.left", label: String(localized: "Luna anterioară"), delta: -1, enabled: true)
            Spacer()
            Text(model.monthTitle)
                .font(.headline)
                .foregroundStyle(.white)
            Spacer()
            arrowButton(
                symbol: "chevron.right", label: String(localized: "Luna următoare"), delta: 1,
                enabled: model.canGoForward)
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xs)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, Spacing.l)
        .haptic(.selection, trigger: model.period.key)
    }

    private func arrowButton(symbol: String, label: String, delta: Int, enabled: Bool) -> some View {
        Button { model.shiftMonth(by: delta) } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white.opacity(enabled ? 1 : 0.35))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

// MARK: - Preview

/// Date sintetice: o categorie cu subcategorii, una simplă și o tranzacție fără categorie.
@MainActor
enum SpendingPreviewData {
    static func container() -> ModelContainer? {
        guard let container = try? PersistenceController.makeContainer(inMemory: true) else { return nil }
        let context = container.mainContext
        let store = CategoryStore(context: context)
        guard let food = try? store.create(name: "Mâncare", icon: "fork.knife", colorHex: "#B6FF3B", parentID: nil),
              let groceries = try? store.create(name: "Alimente", icon: "cart", colorHex: "#2DFFA7", parentID: food.id),
              let transport = try? store.create(name: "Transport", icon: "car", colorHex: "#00E5FF", parentID: nil)
        else { return nil }
        let shop = BudgetMerchant(canonicalName: "Magazin Test")
        let fuel = BudgetMerchant(canonicalName: "Benzinăria Demo")
        context.insert(shop)
        context.insert(fuel)
        insert(context, 12_550, groceries, shop)
        insert(context, 4_990, food, nil)
        insert(context, 21_000, transport, fuel)
        insert(context, 3_000, nil, nil)
        try? context.save()
        return container
    }

    private static func insert(_ context: ModelContext, _ minor: Int64, _ category: BudgetCategory?, _ merchant: BudgetMerchant?) {
        let tx = BudgetTransaction(amountMinor: minor, date: .now)
        tx.category = category
        tx.merchant = merchant
        context.insert(tx)
    }
}

#Preview("Pe categorii") {
    if let container = SpendingPreviewData.container() {
        NavigationStack { SpendingRootView() }.modelContainer(container)
    }
}

#Preview("Pe categorii — gol") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        NavigationStack { SpendingRootView() }.modelContainer(container)
    }
}
