import BudgetCore
import SwiftData
import SwiftUI

/// Editorul bugetului unei categorii: limită recurentă sau doar pentru luna curentă; ștergere cu confirmare.
struct CategoryBudgetEditorSheet: View {
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 44
    let target: BudgetEditorTarget
    var onSaved: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var entry: AmountEntry
    @State private var onlyThisMonth: Bool
    @State private var errorMessage: String?
    @State private var confirmDelete = false

    init(target: BudgetEditorTarget, onSaved: @escaping () -> Void) {
        self.target = target
        self.onSaved = onSaved
        let initial = target.monthOverride ?? target.recurring
        _entry = State(initialValue: initial.map { AmountEntry(money: $0) } ?? AmountEntry(currency: .ron))
        _onlyThisMonth = State(initialValue: target.monthOverride != nil)
    }

    private var canDelete: Bool { onlyThisMonth ? target.monthOverride != nil : target.recurring != nil }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                ScrollView { form.padding(Spacing.l) }
            }
            .navigationTitle(target.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { cancelItem }
            .confirmationDialog("Ștergi bugetul?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Șterge", role: .destructive, action: delete)
                Button("Anulează", role: .cancel) {}
            } message: {
                Text("Acțiunea nu poate fi anulată.")
            }
        }
        .preferredColorScheme(.dark)
    }

    @ToolbarContentBuilder
    private var cancelItem: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Anulează") { dismiss() }
        }
    }

    private var form: some View {
        VStack(spacing: Spacing.l) {
            amountLabel
            GlassCard {
                Toggle("Doar pentru luna aceasta", isOn: $onlyThisMonth)
                    .foregroundStyle(.white)
                    .tint(Neon.cyan)
                    .onChange(of: onlyThisMonth) { loadEntryForMode() }
            }
            if !onlyThisMonth, target.monthOverride != nil {
                Text("Luna aceasta are o limită separată, care rămâne activă.")
                    .font(.footnote)
                    .foregroundStyle(Neon.amber)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(Neon.red)
                    .multilineTextAlignment(.center)
            }
            AmountKeypad(entry: $entry)
            Button("Salvează", action: save)
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(entry.money == nil)
            if canDelete { deleteButton }
        }
    }

    private var amountLabel: some View {
        let text = entry.displayText
        let name = target.name
        return Text("\(text) lei")
            .font(.system(size: amountSize, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityLabel(String(localized: "Limită lunară pentru \(name): \(text) lei"))
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            confirmDelete = true
        } label: {
            Text(onlyThisMonth ? "Șterge bugetul acestei luni" : "Șterge bugetul recurent")
        }
        .foregroundStyle(Neon.red)
    }

    /// La comutare se încarcă limita modului ales (dacă există una).
    private func loadEntryForMode() {
        let stored = onlyThisMonth ? target.monthOverride : target.recurring
        if let stored { entry = AmountEntry(money: stored) }
    }

    private func save() {
        guard let limit = entry.money else {
            errorMessage = Self.message(for: CategoryBudgetStoreError.invalidLimit)
            return
        }
        let categoryID = target.categoryID
        let monthKey = target.monthKey
        let monthly = onlyThisMonth
        perform { store in
            if monthly {
                try store.setMonth(limit, categoryID: categoryID, monthKey: monthKey)
            } else {
                try store.setRecurring(limit, categoryID: categoryID)
            }
        }
    }

    private func delete() {
        let categoryID = target.categoryID
        let monthKey: String? = onlyThisMonth ? target.monthKey : nil
        perform { store in
            try store.remove(categoryID: categoryID, monthKey: monthKey)
        }
    }

    private func perform(_ action: (CategoryBudgetStore) throws -> Void) {
        do {
            try action(CategoryBudgetStore(context: context))
            errorMessage = nil
            onSaved()
            dismiss()
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    static func message(for error: Error) -> String {
        switch error as? CategoryBudgetStoreError {
        case .invalidLimit: String(localized: "Limita trebuie să fie mai mare decât zero.")
        case .unsupportedCurrency: String(localized: "Deocamdată bugetele pot fi doar în lei.")
        case .categoryNotFound: String(localized: "Categoria nu mai există.")
        case .invalidMonth: String(localized: "Luna nu este validă. Încearcă din nou.")
        case nil: String(localized: "Nu am putut salva bugetul. Încearcă din nou.")
        }
    }
}

#Preview("Editor buget categorie") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        CategoryBudgetEditorSheet(
            target: BudgetEditorTarget(
                categoryID: UUID(), name: "Mâncare", monthKey: "2026-11",
                recurring: Money(minorUnits: 80_000), monthOverride: nil),
            onSaved: {})
        .modelContainer(container)
    }
}
