import SwiftData
import SwiftUI

/// Card din „Acasă”: cele mai apropiate 3 bugete de categorie de limită, cu link către listă.
struct CategoryBudgetsEntryCard<Refresh: Equatable>: View {
    /// Se schimbă când se modifică tranzacțiile; declanșează reîncărcarea.
    var refresh: Refresh

    @Environment(\.modelContext) private var context
    @State private var model = CategoryBudgetsModel()

    var body: some View {
        NavigationLink {
            CategoryBudgetsView()
        } label: {
            card
        }
        .buttonStyle(.plain)
        .onAppear { model.reload(context: context) }
        .onChange(of: refresh) { model.reload(context: context) }
    }

    private var card: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                header
                topRows
            }
        }
    }

    private var header: some View {
        HStack {
            Text("Bugete pe categorii").font(.headline).foregroundStyle(.white)
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.white.opacity(0.7))
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var topRows: some View {
        if model.topRows.isEmpty {
            Text("Niciun buget pe categorii încă")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
        } else {
            ForEach(model.topRows) { row in
                miniRow(row)
            }
        }
    }

    private func miniRow(_ row: CategoryBudgetRow) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack {
                Label(row.option.displayName, systemImage: row.option.icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(row.option.color)
                Spacer(minLength: Spacing.s)
                Text(verbatim: row.percentText)
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(row.level.color)
            }
            BudgetProgressBar(progress: row.ratio, color: row.level.color, height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityText)
    }
}

#Preview("CategoryBudgetsEntryCard") {
    if let container = BudgetsPreviewData.container(withBudgets: true) {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                CategoryBudgetsEntryCard(refresh: 0).padding(Spacing.l)
            }
        }
        .modelContainer(container)
    }
}
