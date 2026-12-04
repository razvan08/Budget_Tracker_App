import BudgetCore
import SwiftData
import SwiftUI

/// Lista de produse cu căutare. Se împinge într-un `NavigationStack` existent (fără stack propriu).
struct ProductsView: View {
    @Environment(\.modelContext) private var context
    @State private var model = ProductsModel()
    @State private var mergeModel: ProductMergeModel?
    @State private var mergeTick = 0
    @State private var deleteTick = 0
    @State private var errorTick = 0

    var body: some View {
        ZStack {
            NeonBackground().ignoresSafeArea()
            content
        }
        .navigationTitle(String(localized: "Produse și prețuri"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $model.query, prompt: String(localized: "Caută produs"))
        .onAppear { model.load(context: context) }
        .sheet(item: $mergeModel) { flow in
            ProductMergeFlowView(model: flow) {
                mergeTick += 1
                model.load(context: context)
            }
        }
        .confirmationDialog(
            String(localized: "Ștergi produsul?"),
            isPresented: Binding(
                get: { model.pendingDeletion != nil }, set: { if !$0 { model.pendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: model.pendingDeletion
        ) { request in
            Button("Șterge", role: .destructive) {
                if model.delete(request.id, context: context) { deleteTick += 1 } else { errorTick += 1 }
            }
            Button("Anulează", role: .cancel) {}
        } message: { request in
            Text(request.message)
        }
        .alert(
            String(localized: "Eroare"),
            isPresented: Binding(get: { model.deleteError != nil }, set: { if !$0 { model.deleteError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.deleteError ?? "")
        }
        .haptic(.success, trigger: mergeTick)
        .haptic(.success, trigger: deleteTick)
        .haptic(.warning, trigger: errorTick)
    }

    @ViewBuilder
    private var content: some View {
        if model.items.isEmpty {
            emptyState
        } else if model.visibleItems.isEmpty {
            noResults
        } else {
            productList
        }
    }

    private var emptyState: some View {
        EmptyState(
            symbol: "cart",
            title: String(localized: "Niciun produs"),
            message: String(localized: "Scanează un bon ca să vezi produse aici"))
    }

    private var noResults: some View {
        EmptyState(
            symbol: "magnifyingglass",
            title: String(localized: "Niciun rezultat"),
            message: String(localized: "Încearcă alt termen de căutare."))
    }

    private var productList: some View {
        List(model.visibleItems) { item in
            NavigationLink {
                ProductDetailView(productID: item.id, title: item.title)
            } label: {
                ProductRowView(item: item)
            }
            .listRowBackground(Color.white.opacity(0.08))
            .swipeActions(edge: .trailing) {
                deleteButton(item)
                mergeButton(item).tint(Neon.magenta)
            }
            .contextMenu {
                mergeButton(item)
                deleteButton(item)
            }
        }
        .scrollContentBackground(.hidden)
    }
}

extension ProductsView {
    fileprivate func mergeButton(_ item: ProductListItem) -> some View {
        Button("Unește…", systemImage: "arrow.triangle.merge") {
            mergeModel = ProductMergeModel(targetID: item.id, targetTitle: item.title)
        }
    }
}

extension ProductsView {
    fileprivate func deleteButton(_ item: ProductListItem) -> some View {
        Button("Șterge", systemImage: "trash", role: .destructive) {
            model.requestDelete(item, context: context)
        }
    }
}

/// Un rând: titlu, număr de prețuri și dată, ultimul preț în dreapta.
struct ProductRowView: View {
    var item: ProductListItem

    var body: some View {
        HStack(spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(item.title).font(.body.weight(.semibold)).foregroundStyle(.white)
                Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            Spacer(minLength: Spacing.s)
            if let price = item.lastPrice {
                Text(MoneyFormatter.format(price))
                    .font(.body.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var subtitle: String {
        let count = ProductFormat.priceCountText(item.priceCount)
        guard let date = item.lastDate else { return count }
        return count + " · " + ProductFormat.date(date)
    }

    private var accessibilityText: String {
        guard let price = item.lastPrice else { return item.title + ", " + subtitle }
        return item.title + ", " + MoneyFormatter.format(price) + ", " + subtitle
    }
}

// MARK: - Preview

/// Date sintetice: produse cu istoric de prețuri la două magazine inventate.
@MainActor
enum ProductsPreviewData {
    struct Seeded {
        let container: ModelContainer
        let productID: UUID
    }

    static func seed() -> Seeded? {
        guard let container = try? PersistenceController.makeContainer(inMemory: true) else { return nil }
        let context = container.mainContext
        let alfa = BudgetMerchant(canonicalName: "Magazin Alfa")
        let beta = BudgetMerchant(canonicalName: "Magazin Beta")
        context.insert(alfa)
        context.insert(beta)
        let milk = BudgetProduct(canonicalName: "Lapte Brand A", variant: "1 L")
        let bread = BudgetProduct(canonicalName: "Pâine Brand B")
        context.insert(milk)
        context.insert(bread)
        let prices: [(Int, Int64, BudgetMerchant)] = [
            (60, 899, alfa), (45, 929, beta), (30, 949, alfa), (15, 899, beta), (3, 979, alfa),
        ]
        for (daysAgo, minor, merchant) in prices {
            point(context, milk, merchant, daysAgo: daysAgo, minor: minor)
        }
        point(context, bread, alfa, daysAgo: 10, minor: 450)
        try? context.save()
        return Seeded(container: container, productID: milk.id)
    }

    private static func point(
        _ context: ModelContext, _ product: BudgetProduct, _ merchant: BudgetMerchant, daysAgo: Int, minor: Int64
    ) {
        let date = Date.now.addingTimeInterval(-Double(daysAgo) * 86_400)
        let point = BudgetPricePoint(date: date, unitPriceMinor: minor)
        context.insert(point)
        point.product = product
        point.merchant = merchant
    }
}

#Preview("Produse") {
    if let seeded = ProductsPreviewData.seed() {
        NavigationStack { ProductsView() }.modelContainer(seeded.container)
    }
}

#Preview("Produse — gol") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        NavigationStack { ProductsView() }.modelContainer(container)
    }
}
