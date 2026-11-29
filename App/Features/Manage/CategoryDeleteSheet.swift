import BudgetCore
import SwiftData
import SwiftUI

/// Confirmarea ștergerii unei categorii: arată impactul și permite mutarea tranzacțiilor.
/// Datele afișate sunt copiate la creare, ca view-ul să nu citească modelul după ștergere.
struct CategoryDeleteSheet: View {
    private let category: BudgetCategory
    private let categoryID: UUID
    private let categoryName: String
    private let isSystem: Bool

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BudgetCategory.sortOrder) private var categories: [BudgetCategory]

    @State private var impact: CategoryDeletionImpact?
    @State private var targetID: UUID?
    @State private var errorMessage: String?
    @State private var tick = 0
    /// Blochează apeluri repetate (dublu-tap) între ștergere și închidere.
    @State private var isFinishing = false

    init(category: BudgetCategory) {
        self.category = category
        categoryID = category.id
        categoryName = category.name
        isSystem = category.isSystem
    }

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
                        Text(impactSummary)
                            .foregroundStyle(.white)
                            .listRowBackground(rowBackground)
                    } header: {
                        Text("Ce se întâmplă")
                    } footer: {
                        Text("Subcategoriile devin categorii principale. Regulile și bugetele categoriei se șterg.")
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
                        Button(role: .destructive) { delete() } label: {
                            Text("Șterge categoria")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(impact == nil || isFinishing)
                        .listRowBackground(rowBackground)
                    } footer: {
                        if isSystem {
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
            .alert("Nu s-a putut șterge", isPresented: errorBinding) {
                Button("Închide", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .preferredColorScheme(.dark)
        .haptic(.success, trigger: tick)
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
        let budgets = impact.budgets == 1
            ? String(localized: "un buget") : String(localized: "\(impact.budgets) bugete")
        return "\(transactions), \(children), \(rules), \(budgets)"
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func loadImpact() {
        do {
            impact = try CategoryStore(context: context).deletionImpact(of: category)
        } catch {
            errorMessage = ManageErrorText.message(for: error)
        }
    }

    private func delete() {
        guard !isFinishing else { return }
        isFinishing = true
        let target = targetID.flatMap { id in categories.first { $0.id == id } }
        do {
            try CategoryStore(context: context).delete(category, reassignTo: target)
            tick += 1
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(180))
                dismiss()
            }
        } catch {
            isFinishing = false
            errorMessage = ManageErrorText.message(for: error)
        }
    }
}

#Preview("Șterge categoria") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let seeded = ManagePreviewData.seed(container)
        CategoryDeleteSheet(category: seeded.food).modelContainer(container)
    }
}
