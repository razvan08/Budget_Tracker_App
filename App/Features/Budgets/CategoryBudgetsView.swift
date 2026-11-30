import BudgetCore
import SwiftData
import SwiftUI

/// Bugetele pe categorii ale lunii curente. Se afișează într-un `NavigationStack` existent.
struct CategoryBudgetsView: View {
    @Environment(\.modelContext) private var context
    @State private var model = CategoryBudgetsModel()
    @State private var sheet: ActiveSheet?
    @State private var savedTick = 0
    /// Editorul de deschis după ce sheet-ul pickerului s-a închis complet.
    @State private var pendingEditor: BudgetEditorTarget?

    private enum ActiveSheet: Identifiable {
        case picker
        case editor(BudgetEditorTarget)

        var id: String {
            switch self {
            case .picker: "picker"
            case .editor(let target): "editor-\(target.categoryID.uuidString)"
            }
        }
    }

    var body: some View {
        screen
            .onAppear { reload() }
            .sheet(item: $sheet, onDismiss: openPendingEditor) { item in sheetContent(item) }
            .haptic(.success, trigger: savedTick)
    }

    private var screen: some View {
        ZStack {
            NeonBackground().ignoresSafeArea()
            ScrollView { content.padding(Spacing.l) }
        }
        .navigationTitle("Bugete pe categorii")
        .toolbar { addItem }
    }

    @ToolbarContentBuilder
    private var addItem: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("Adaugă buget", systemImage: "plus") { sheet = .picker }
                .disabled(model.availableOptions.isEmpty)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let error = model.loadError {
            Text(error).foregroundStyle(Neon.red)
        } else if model.rows.isEmpty {
            emptyContent
        } else {
            list
        }
    }

    private var list: some View {
        GlassEffectContainer(spacing: Spacing.l) {
            VStack(spacing: Spacing.l) {
                ForEach(model.rows) { row in
                    CategoryBudgetRowView(row: row) {
                        sheet = .editor(model.target(for: row.option))
                    }
                }
            }
        }
    }

    private var emptyContent: some View {
        VStack(spacing: Spacing.m) {
            EmptyState(
                symbol: "chart.bar.doc.horizontal",
                title: String(localized: "Niciun buget pe categorii"),
                message: String(localized: "Setează bugete pe categorii ca să știi când te apropii de limită"))
            Button("Adaugă buget") { sheet = .picker }
                .buttonStyle(.glassProminent)
                .disabled(model.availableOptions.isEmpty)
        }
    }

    @ViewBuilder
    private func sheetContent(_ item: ActiveSheet) -> some View {
        switch item {
        case .picker:
            CategoryBudgetPickerSheet(options: model.availableOptions) { option in
                pendingEditor = model.target(for: option)
                sheet = nil
            }
        case .editor(let target):
            CategoryBudgetEditorSheet(target: target) {
                reload()
                savedTick += 1
            }
        }
    }

    private func openPendingEditor() {
        guard let target = pendingEditor else { return }
        pendingEditor = nil
        sheet = .editor(target)
    }

    private func reload() {
        model.reload(context: context)
    }
}

/// Date sintetice pentru preview-uri (categorii generice, fără mărci).
@MainActor
enum BudgetsPreviewData {
    static func container(withBudgets: Bool) -> ModelContainer? {
        guard let container = try? PersistenceController.makeContainer(inMemory: true) else { return nil }
        let context = container.mainContext
        let store = CategoryStore(context: context)
        guard let food = try? store.create(name: "Mâncare", icon: "fork.knife", colorHex: "#B6FF3B", parentID: nil),
              let transport = try? store.create(name: "Transport", icon: "car", colorHex: "#00E5FF", parentID: nil),
              let fun = try? store.create(name: "Distracție", icon: "gamecontroller", colorHex: "#FF3DF5", parentID: nil),
              (try? store.create(name: "Sănătate", icon: "cross.case", colorHex: "#2DFFA7", parentID: nil)) != nil
        else { return nil }
        for (minor, category) in [(17_540, food), (21_000, transport), (3_000, fun)] as [(Int64, BudgetCategory)] {
            let tx = BudgetTransaction(amountMinor: minor, date: .now)
            tx.category = category
            context.insert(tx)
        }
        try? context.save()
        if withBudgets {
            let budgets = CategoryBudgetStore(context: context)
            try? budgets.setRecurring(Money(minorUnits: 20_000), categoryID: food.id)
            try? budgets.setRecurring(Money(minorUnits: 20_000), categoryID: transport.id)
            try? budgets.setRecurring(Money(minorUnits: 50_000), categoryID: fun.id)
        }
        return container
    }
}

#Preview("Bugete pe categorii") {
    if let container = BudgetsPreviewData.container(withBudgets: true) {
        NavigationStack { CategoryBudgetsView() }
            .modelContainer(container)
    }
}

#Preview("Bugete pe categorii — gol") {
    if let container = BudgetsPreviewData.container(withBudgets: false) {
        NavigationStack { CategoryBudgetsView() }
            .modelContainer(container)
    }
}
