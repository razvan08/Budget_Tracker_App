import BudgetCore
import SwiftData
import SwiftUI

/// Ultimul nivel al drill-down-ului: produsele cumpărate la un comerciant în luna aleasă.
struct SpendingProductsView: View {
    @Environment(\.modelContext) private var context
    var model: SpendingModel
    var merchantID: UUID?

    var body: some View {
        ZStack {
            NeonBackground().ignoresSafeArea()
            ScrollView { content.padding(Spacing.l) }
        }
        .navigationTitle(model.title(for: .products(merchantID)))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) { SpendingMonthSelector(model: model) }
        .onAppear {
            model.load(context: context)
            model.loadProducts(context: context)
        }
        .onDisappear { model.unloadProducts() }
    }

    @ViewBuilder
    private var content: some View {
        let rows = model.productRows(at: merchantID)
        VStack(spacing: Spacing.l) {
            if let error = model.loadError ?? model.productsError {
                Text(error).foregroundStyle(Neon.red)
            }
            GlassCard {
                if rows.isEmpty { emptyContent } else { list(rows) }
            }
            if !rows.isEmpty { footer }
        }
    }

    private var footer: some View {
        Text("Toate produsele de pe bonurile scanate la acest comerciant în luna aleasă")
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.7))
            .multilineTextAlignment(.center)
    }

    private var emptyContent: some View {
        EmptyState(
            symbol: "receipt",
            title: String(localized: "Nu există bonuri scanate la acest comerciant"),
            message: String(localized: "Bonurile scanate în luna aleasă apar aici."))
    }

    private func list(_ rows: [ProductSpend]) -> some View {
        VStack(spacing: Spacing.m) {
            ForEach(rows) { spend in
                rowLink(spend)
            }
        }
    }

    @ViewBuilder
    private func rowLink(_ spend: ProductSpend) -> some View {
        if let productID = spend.productID {
            NavigationLink {
                ProductDetailView(productID: productID, title: SpendingModel.productTitle(spend))
            } label: {
                ProductSpendRowView(spend: spend, showsChevron: true)
            }
            .buttonStyle(.plain)
        } else {
            ProductSpendRowView(spend: spend, showsChevron: false)
        }
    }
}

/// Un produs: titlu, număr de linii, suma cheltuită.
struct ProductSpendRowView: View {
    var spend: ProductSpend
    var showsChevron: Bool

    var body: some View {
        HStack(spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(SpendingModel.productTitle(spend))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                Text(countText).font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            Spacer(minLength: Spacing.s)
            Text(MoneyFormatter.format(spend.total))
                .font(.body.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
            if showsChevron {
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.white.opacity(0.7))
                .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var countText: String {
        let count = spend.count
        return String(localized: "Linii: \(count)")
    }

    private var accessibilityText: String {
        SpendingModel.productTitle(spend) + ", " + MoneyFormatter.format(spend.total) + ", " + countText
    }
}
