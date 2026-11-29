import BudgetCore
import SwiftData
import SwiftUI

/// Filtre: perioadă + categorii (multi-select, inclusiv „Fără categorie”).
struct TransactionFilterSheet: View {
    @Binding var filter: TransactionFilter
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var categories: [BudgetCategory] = []

    private enum Choice: CaseIterable {
        case all, thisMonth, lastMonth, last30

        var title: String {
            switch self {
            case .all: String(localized: "Tot")
            case .thisMonth: String(localized: "Luna aceasta")
            case .lastMonth: String(localized: "Luna trecută")
            case .last30: String(localized: "Ultimele 30 de zile")
            }
        }

        var period: DatePeriod {
            switch self {
            case .all: .all
            case .thisMonth: .thisMonth
            case .lastMonth: .lastMonth
            case .last30: .last30Days
            }
        }

        func matches(_ p: DatePeriod) -> Bool {
            switch (self, p) {
            case (.all, .all), (.thisMonth, .thisMonth), (.lastMonth, .lastMonth), (.last30, .last30Days): true
            default: false
            }
        }
    }

    private let columns = [GridItem(.adaptive(minimum: 130), spacing: Spacing.s, alignment: .leading)]

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.xl) {
                        section(String(localized: "Perioadă")) {
                            ForEach(Choice.allCases, id: \.self) { choice in
                                CategoryChip(
                                    name: choice.title, symbol: "calendar", color: Neon.cyan,
                                    isSelected: choice.matches(filter.period)
                                ) { filter.period = choice.period }
                            }
                        }
                        section(String(localized: "Categorii")) {
                            CategoryChip(
                                name: String(localized: "Fără categorie"), symbol: "questionmark.circle",
                                color: .gray, isSelected: filter.includeUncategorized
                            ) { filter.includeUncategorized.toggle() }
                            ForEach(categories, id: \.id) { category in
                                CategoryChip(
                                    name: category.name, symbol: category.icon,
                                    color: Neon.color(forCategory: category.id, hex: category.colorHex),
                                    isSelected: filter.categoryIDs.contains(category.id)
                                ) { toggle(category.id) }
                            }
                        }
                    }
                    .padding(Spacing.l)
                }
            }
            .navigationTitle("Filtre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Resetează") { reset() }
                        .disabled(!filter.isActive)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gata") { dismiss() }
                }
            }
            .onAppear {
                categories = (try? ManualEntryStore(context: context).categoriesForPicker()) ?? []
            }
        }
    }

    /// Păstrează textul din căutare; resetează restul filtrelor.
    private func reset() {
        var fresh = TransactionFilter()
        fresh.query = filter.query
        filter = fresh
    }

    private func toggle(_ id: UUID) {
        if filter.categoryIDs.contains(id) {
            filter.categoryIDs.remove(id)
        } else {
            filter.categoryIDs.insert(id)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(title).font(.headline).foregroundStyle(.white)
            GlassEffectContainer(spacing: Spacing.s) {
                LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.s) { content() }
            }
        }
    }
}
