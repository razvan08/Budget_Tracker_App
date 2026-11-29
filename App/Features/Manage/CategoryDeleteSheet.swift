import BudgetCore
import SwiftData
import SwiftUI

/// Confirmarea ștergerii unei categorii: arată impactul și permite mutarea tranzacțiilor.
/// Primește doar id + nume (snapshot); modelul se rezolvă din `@Query` când e nevoie și nu se
/// mai citește după ștergere. `onDeleted` e apelat imediat după succes (părintele închide sheet-ul).
struct CategoryDeleteSheet: View {
    private let categoryID: UUID
    private let categoryName: String
    private let onDeleted: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BudgetCategory.sortOrder) private var categories: [BudgetCategory]

    @State private var impact: CategoryDeletionImpact?
    @State private var targetID: UUID?
    @State private var errorMessage: String?
    /// Blochează apeluri repetate (dublu-tap) între ștergere și închidere.
    @State private var isFinishing = false
    @State private var showBudgetConfirm = false

    init(categoryID: UUID, name: String, onDeleted: @escaping () -> Void) {
        self.categoryID = categoryID
        categoryName = name
        self.onDeleted = onDeleted
    }

    private var category: BudgetCategory? { categories.first { $0.id == categoryID } }

    private var targets: [CategoryNode] {
        let nodes = categories.map {
            CategoryNode(id: $0.id, name: $0.name, parentID: $0.parent?.id, sortOrder: $0.sortOrder)
        }
        return CategoryHierarchy.reassignmentTargets(deleting: categoryID, in: nodes)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                Form {
                    Section {
                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            Text(impactSummary)
                                .foregroundStyle(.white)
                            if let impact, impact.budgets > 0 {
                                Text(budgetsWarning(impact.budgets))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Neon.red)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .listRowBackground(rowBackground)
                    } header: {
                        Text("Ce se întâmplă")
                    } footer: {
                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            Text("Subcategoriile devin categorii principale și își păstrează tranzacțiile.")
                            Text("Regulile categoriei se șterg.")
                        }
                    }

                    Section("Mută tranzacțiile în") {
                        Picker("Mută tranzacțiile în", selection: $targetID) {
                            Text("Fără categorie").tag(UUID?.none)
                            ForEach(targets) { node in
                                Text(node.name).tag(Optional(node.id))
                            }
                        }
                        .listRowBackground(rowBackground)
                    }

                    Section {
                        Button(role: .destructive) { requestDelete() } label: {
                            Text("Șterge categoria")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(impact == nil || isFinishing)
                        .listRowBackground(rowBackground)
                    } footer: {
                        if category?.isSystem == true {
                            Text("Nu va reapărea la actualizări.")
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle(categoryName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anulează") { dismiss() }.disabled(isFinishing)
                }
            }
            .confirmationDialog(
                "Ștergi și bugetele?",
                isPresented: $showBudgetConfirm,
                titleVisibility: .visible
            ) {
                Button("Șterge categoria și bugetele", role: .destructive) { delete() }
                Button("Anulează", role: .cancel) {}
            } message: {
                Text(budgetsWarning(impact?.budgets ?? 0))
            }
            .alert("Nu s-a putut șterge", isPresented: errorBinding) {
                Button("Închide", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isFinishing)
        .task { loadImpact() }
    }

    private var rowBackground: Color { Color.white.opacity(0.08) }

    private var impactSummary: String {
        guard let impact else { return String(localized: "Se calculează…") }
        let transactions = impact.transactions == 1
            ? String(localized: "o tranzacție") : String(localized: "\(impact.transactions) tranzacții")
        let children = impact.children == 1
            ? String(localized: "o subcategorie") : String(localized: "\(impact.children) subcategorii")
        let rules = impact.rules == 1
            ? String(localized: "o regulă") : String(localized: "\(impact.rules) reguli")
        return "\(transactions), \(children), \(rules)"
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func budgetsWarning(_ count: Int) -> String {
        count == 1 ? String(localized: "Un buget va fi șters") : String(localized: "\(count) bugete vor fi șterse")
    }

    private func loadImpact() {
        guard let category else { return }
        do {
            impact = try CategoryStore(context: context).deletionImpact(of: category)
        } catch {
            errorMessage = ManageErrorText.message(for: error)
        }
    }

    private func requestDelete() {
        guard !isFinishing else { return }
        if let impact, impact.budgets > 0 {
            showBudgetConfirm = true
        } else {
            delete()
        }
    }

    private func delete() {
        guard !isFinishing, let category else { return }
        isFinishing = true
        let target = targetID.flatMap { id in categories.first { $0.id == id } }
        do {
            try CategoryStore(context: context).delete(category, reassignTo: target)
            // Modelul e șters: de aici nu îl mai atingem; părintele resetează state-ul și închide sheet-ul.
            onDeleted()
        } catch {
            isFinishing = false
            errorMessage = ManageErrorText.message(for: error)
        }
    }
}

#Preview("Șterge categoria") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let seeded = ManagePreviewData.seed(container)
        CategoryDeleteSheet(categoryID: seeded.food.id, name: seeded.food.name, onDeleted: {})
            .modelContainer(container)
    }
}
