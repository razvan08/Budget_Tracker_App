import BudgetCore
import SwiftData
import SwiftUI

/// Editorul limitei lunare: recurentă (în fiecare lună) sau doar pentru luna curentă.
struct BudgetEditorSheet: View {
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 44
    let monthKey: String
    let recurring: Money?
    let monthOverride: Money?
    var onSaved: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var entry: AmountEntry
    @State private var onlyThisMonth: Bool
    @State private var errorMessage: String?
    @State private var confirmDelete = false

    init(monthKey: String, recurring: Money?, monthOverride: Money?, onSaved: @escaping () -> Void) {
        self.monthKey = monthKey
        self.recurring = recurring
        self.monthOverride = monthOverride
        self.onSaved = onSaved
        let initial = monthOverride ?? recurring
        _entry = State(initialValue: initial.map { AmountEntry(money: $0) } ?? AmountEntry(currency: .ron))
        _onlyThisMonth = State(initialValue: monthOverride != nil)
    }

    private var canDelete: Bool { onlyThisMonth ? monthOverride != nil : recurring != nil }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                ScrollView {
                    VStack(spacing: Spacing.l) {
                        Text("\(entry.displayText) lei")
                            .font(.system(size: amountSize, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .accessibilityLabel(String(localized: "Limită lunară: \(entry.displayText) lei"))

                        GlassCard {
                            Toggle("Doar pentru luna aceasta", isOn: $onlyThisMonth)
                                .foregroundStyle(.white)
                                .tint(Neon.cyan)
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

                        if canDelete {
                            Button(role: .destructive) {
                                confirmDelete = true
                            } label: {
                                Text(onlyThisMonth ? "Șterge bugetul acestei luni" : "Șterge bugetul recurent")
                            }
                            .foregroundStyle(Neon.red)
                        }
                    }
                    .padding(Spacing.l)
                }
            }
            .navigationTitle("Buget lunar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anulează") { dismiss() }
                }
            }
            .confirmationDialog("Ștergi bugetul?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Șterge", role: .destructive, action: delete)
                Button("Anulează", role: .cancel) {}
            } message: {
                Text("Acțiunea nu poate fi anulată.")
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() {
        guard let limit = entry.money else {
            errorMessage = Self.message(for: BudgetStoreError.invalidLimit)
            return
        }
        // Niciodată un BudgetLimit cu month == "".
        if onlyThisMonth, monthKey.isEmpty {
            errorMessage = String(localized: "Nu am putut salva bugetul. Încearcă din nou.")
            return
        }
        perform {
            if onlyThisMonth {
                try $0.setMonthTotal(limit, monthKey: monthKey)
            } else {
                try $0.setRecurringTotal(limit)
            }
        }
    }

    private func delete() {
        perform {
            if onlyThisMonth {
                try $0.removeMonthTotal(monthKey: monthKey)
            } else {
                try $0.removeRecurringTotal()
            }
        }
    }

    private func perform(_ action: (BudgetStore) throws -> Void) {
        do {
            try action(BudgetStore(context: context))
            errorMessage = nil
            onSaved()
            dismiss()
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    private static func message(for error: Error) -> String {
        switch error as? BudgetStoreError {
        case .invalidLimit: String(localized: "Limita trebuie să fie mai mare decât zero.")
        case .unsupportedCurrency: String(localized: "Deocamdată bugetele pot fi doar în lei.")
        case nil: String(localized: "Nu am putut salva bugetul. Încearcă din nou.")
        }
    }
}

#Preview("Editor buget") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        BudgetEditorSheet(
            monthKey: "2026-11", recurring: Money(minorUnits: 300_000), monthOverride: nil, onSaved: {}
        )
        .modelContainer(container)
    }
}
