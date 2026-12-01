import BudgetCore
import SwiftUI

/// Rând orizontal cu filtrele salvate: tap = aplică, context menu = redenumește / șterge.
struct SavedFilterChipsRow: View {
    var items: [SavedFilter]
    var activeID: UUID?
    var isReadOnly: Bool
    var onApply: (SavedFilter) -> Void
    var onRename: (SavedFilter) -> Void
    var onDelete: (SavedFilter) -> Void

    var body: some View {
        if items.isEmpty && !isReadOnly {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                if !items.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        GlassEffectContainer(spacing: Spacing.s) {
                            HStack(spacing: Spacing.s) {
                                ForEach(items) { item in chip(item) }
                            }
                            .padding(.horizontal, Spacing.l)
                            .padding(.vertical, Spacing.xs)
                        }
                    }
                }
                if isReadOnly {
                    Text("Filtrele salvate provin dintr-o versiune mai nouă și nu pot fi modificate.")
                        .font(.footnote)
                        .foregroundStyle(Neon.amber)
                        .padding(.horizontal, Spacing.l)
                }
            }
        }
    }

    private func chip(_ item: SavedFilter) -> some View {
        CategoryChip(
            name: item.name, symbol: "bookmark.fill", color: Neon.cyan,
            isSelected: item.id == activeID
        ) { onApply(item) }
        .contextMenu {
            Button { onRename(item) } label: { Label("Redenumește", systemImage: "pencil") }
                .disabled(isReadOnly)
            Button(role: .destructive) { onDelete(item) } label: { Label("Șterge", systemImage: "trash") }
                .disabled(isReadOnly)
        }
        .accessibilityLabel(String(localized: "Filtru salvat: \(item.name)"))
        .accessibilityAction(named: Text("Redenumește")) { if !isReadOnly { onRename(item) } }
        .accessibilityAction(named: Text("Șterge")) { if !isReadOnly { onDelete(item) } }
    }
}

#Preview("Filtre salvate") {
    let items = [
        SavedFilter(id: UUID(), name: "Mâncare luna asta", filter: TransactionFilter(period: .thisMonth), createdAt: Date()),
        SavedFilter(id: UUID(), name: "Transport", filter: TransactionFilter(), createdAt: Date()),
    ]
    return ZStack {
        NeonBackground().ignoresSafeArea()
        SavedFilterChipsRow(
            items: items, activeID: items.first?.id, isReadOnly: false,
            onApply: { _ in }, onRename: { _ in }, onDelete: { _ in })
    }
}
