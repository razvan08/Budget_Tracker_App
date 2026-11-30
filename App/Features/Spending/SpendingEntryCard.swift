import BudgetCore
import SwiftData
import SwiftUI

/// Card din „Acasă”: top 3 categorii ale lunii curente, cu link către defalcarea completă.
struct SpendingEntryCard<Refresh: Equatable>: View {
    /// Se schimbă când se modifică tranzacțiile; declanșează reîncărcarea.
    var refresh: Refresh

    @Environment(\.modelContext) private var context
    @State private var model = SpendingModel()

    var body: some View {
        NavigationLink {
            SpendingRootView()
        } label: {
            card
        }
        .buttonStyle(.plain)
        .onAppear { model.load(context: context) }
        .onChange(of: refresh) { model.load(context: context) }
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
            Text("Pe categorii").font(.headline).foregroundStyle(.white)
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.white.opacity(0.7))
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var topRows: some View {
        let rows = Array(model.rows(for: .root).prefix(3))
        if rows.isEmpty {
            Text("Nicio cheltuială în luna aceasta")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
        } else {
            ForEach(rows) { row in
                SpendingRowView(row: row, showsChevron: false)
            }
        }
    }
}

#Preview("SpendingEntryCard") {
    if let container = SpendingPreviewData.container() {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                SpendingEntryCard(refresh: 0).padding(Spacing.l)
            }
        }
        .modelContainer(container)
    }
}
