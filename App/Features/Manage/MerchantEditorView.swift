import BudgetCore
import SwiftData
import SwiftUI

private struct CategoryChoice: Identifiable {
    let node: CategoryNode
    let depth: Int
    var id: UUID { node.id }
}

private struct MergeTarget: Identifiable {
    let id: UUID
    let name: String
}

private struct AliasItem: Identifiable {
    let id = UUID()
    var text: String
}

/// Editare comerciant: nume, aliasuri, categorie implicită și unire cu alt comerciant.
struct MerchantEditorView: View {
    /// Doar snapshot (id + nume); modelul se rezolvă din `@Query` și nu se mai citește după unire.
    private let merchantID: UUID
    private let originalName: String
    private static let maxNameLength = 60

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BudgetCategory.sortOrder) private var categories: [BudgetCategory]
    @Query private var merchants: [BudgetMerchant]

    @State private var name: String
    @State private var aliases: [AliasItem]
    @State private var newAlias = ""
    @State private var defaultCategoryID: UUID?
    @State private var errorMessage: String?
    @State private var saveTick = 0
    /// Blochează apeluri repetate (dublu-tap) între salvare/unire și închidere.
    @State private var isFinishing = false
    @State private var showMergePicker = false
    @State private var mergeTarget: MergeTarget?
    @State private var showMergeConfirm = false
    @State private var droppedBudgets: Int?

    init(merchant: BudgetMerchant) {
        merchantID = merchant.id
        originalName = merchant.canonicalName
        _name = State(initialValue: merchant.canonicalName)
        _aliases = State(initialValue: merchant.aliases.map { AliasItem(text: $0) })
        _defaultCategoryID = State(initialValue: merchant.defaultCategory?.id)
    }

    private var categoryChoices: [CategoryChoice] {
        let nodes = categories.map {
            CategoryNode(id: $0.id, name: $0.name, parentID: $0.parent?.id, sortOrder: $0.sortOrder)
        }
        return CategoryHierarchy.ordered(nodes).map { CategoryChoice(node: $0.node, depth: $0.depth) }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isFinishing
    }

    private var rowBackground: Color { Color.white.opacity(0.08) }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                Form {
                    Section("Nume") {
                        TextField("Nume comerciant", text: $name)
                            .submitLabel(.done)
                            .onChange(of: name) { _, new in
                                if new.count > Self.maxNameLength { name = String(new.prefix(Self.maxNameLength)) }
                            }
                            .listRowBackground(rowBackground)
                    }

                    aliasSection

                    Section("Categorie implicită") {
                        Picker("Categorie implicită", selection: $defaultCategoryID) {
                            Text("Fără categorie").tag(UUID?.none)
                            ForEach(categoryChoices) { entry in
                                Text(entry.depth > 0 ? "– \(entry.node.name)" : entry.node.name)
                                    .tag(Optional(entry.node.id))
                            }
                        }
                        .listRowBackground(rowBackground)
                    }

                    Section {
                        Button {
                            mergeTarget = nil
                            showMergePicker = true
                        } label: {
                            Label("Unește cu alt comerciant…", systemImage: "arrow.triangle.merge")
                        }
                        .disabled(isFinishing)
                        .listRowBackground(rowBackground)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Editează comerciantul")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anulează") { dismiss() }.disabled(isFinishing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvează") { save() }.disabled(!canSave)
                }
            }
            .sheet(isPresented: $showMergePicker, onDismiss: {
                if mergeTarget != nil { showMergeConfirm = true }
            }) {
                MerchantMergePicker(excluding: merchantID) { target in
                    mergeTarget = MergeTarget(id: target.id, name: target.canonicalName)
                }
            }
            .confirmationDialog(
                "Unești comercianții?",
                isPresented: $showMergeConfirm,
                titleVisibility: .visible,
                presenting: mergeTarget
            ) { target in
                Button("Unește", role: .destructive) { merge(into: target) }
                Button("Anulează", role: .cancel) { mergeTarget = nil }
            } message: { target in
                Text("Toate tranzacțiile lui \(originalName) trec la \(target.name). Nu se poate anula.")
            }
            .alert("Bugete unite", isPresented: Binding(
                get: { droppedBudgets != nil },
                set: { if !$0 { droppedBudgets = nil; dismiss() } })
            ) {
                Button("Am înțeles", role: .cancel) {}
            } message: {
                Text(droppedBudgetsMessage)
            }
            .alert("Nu s-a putut salva", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } })
            ) {
                Button("Închide", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .preferredColorScheme(.dark)
        .haptic(.success, trigger: saveTick)
        .interactiveDismissDisabled(isFinishing)
    }

    private var aliasSection: some View {
        Section {
            ForEach($aliases) { $item in
                TextField("Alias", text: $item.text)
                    .listRowBackground(rowBackground)
            }
            .onDelete { aliases.remove(atOffsets: $0) }

            HStack {
                TextField("Adaugă alias", text: $newAlias)
                    .submitLabel(.done)
                    .onSubmit { addAlias() }
                Button { addAlias() } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Neon.cyan)
                }
                .buttonStyle(.plain)
                .disabled(newAlias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(String(localized: "Adaugă alias"))
            }
            .listRowBackground(rowBackground)
        } header: {
            Text("Aliasuri")
        } footer: {
            Text("Variante de scriere pe care aplicația le recunoaște ca acest comerciant. Glisează pentru a șterge.")
        }
    }

    // MARK: - Acțiuni

    private func addAlias() {
        let trimmed = newAlias.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let key = MerchantNormalizer.normalize(trimmed)
        if !aliases.contains(where: { MerchantNormalizer.normalize($0.text) == key }) {
            aliases.append(AliasItem(text: trimmed))
        }
        newAlias = ""
    }

    private var droppedBudgetsMessage: String {
        let count = droppedBudgets ?? 0
        return count == 1
            ? String(localized: "Am păstrat bugetul existent; un buget duplicat a fost eliminat.")
            : String(localized: "Am păstrat bugetul existent; \(count) bugete duplicate au fost eliminate.")
    }

    private func save() {
        guard canSave, let merchant = merchants.first(where: { $0.id == merchantID }) else { return }
        isFinishing = true
        addAlias()
        do {
            try MerchantStore(context: context).update(
                merchant, name: name, aliases: aliases.map(\.text), defaultCategoryID: defaultCategoryID)
            finish()
        } catch {
            isFinishing = false
            errorMessage = ManageErrorText.message(for: error)
        }
    }

    private func merge(into target: MergeTarget) {
        guard !isFinishing,
              let merchant = merchants.first(where: { $0.id == merchantID }),
              let targetModel = merchants.first(where: { $0.id == target.id }) else { return }
        isFinishing = true
        do {
            let result = try MerchantStore(context: context).merge(merchant, into: targetModel)
            // Sursa e ștearsă: golim state-ul imediat; de aici nu mai citim niciun model.
            mergeTarget = nil
            if result.droppedDuplicateBudgets > 0 {
                saveTick += 1
                droppedBudgets = result.droppedDuplicateBudgets
            } else {
                finish()
            }
        } catch {
            isFinishing = false
            mergeTarget = nil
            errorMessage = ManageErrorText.message(for: error)
        }
    }

    /// Haptic de succes, apoi închidere (scurtă pauză ca feedback-ul să apuce să ruleze).
    private func finish() {
        saveTick += 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            dismiss()
        }
    }
}

/// Alegerea comerciantului în care se unește cel editat.
private struct MerchantMergePicker: View {
    let excluding: UUID
    let onPick: (BudgetMerchant) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BudgetMerchant.canonicalName) private var merchants: [BudgetMerchant]
    @State private var query = ""

    private var choices: [BudgetMerchant] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return merchants
            .filter { $0.id != excluding }
            .filter { q.isEmpty || $0.canonicalName.localizedStandardContains(q) }
            .sorted { $0.canonicalName.localizedStandardCompare($1.canonicalName) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                if choices.isEmpty {
                    EmptyState(
                        symbol: "storefront",
                        title: String(localized: "Niciun alt comerciant"),
                        message: String(localized: "Nu există un comerciant cu care să-l unești."))
                } else {
                    List(choices) { merchant in
                        Button {
                            onPick(merchant)
                            dismiss()
                        } label: {
                            Text(merchant.canonicalName)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.white.opacity(0.08))
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Unește cu…")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: Text("Caută comerciant"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anulează") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

#Preview("Comerciant") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let seeded = ManagePreviewData.seed(container)
        MerchantEditorView(merchant: seeded.merchant).modelContainer(container)
    }
}
