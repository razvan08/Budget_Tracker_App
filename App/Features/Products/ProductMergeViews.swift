import BudgetCore
import SwiftData
import SwiftUI

/// Sheet de redenumire: nume (obligatoriu) + variantă (opțională).
struct ProductRenameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ProductRenameDraft
    var onSave: (ProductRenameDraft) -> Void

    init(name: String, variant: String?, onSave: @escaping (ProductRenameDraft) -> Void) {
        _draft = State(initialValue: ProductRenameDraft(name: name, variant: variant ?? ""))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nume", text: $draft.name)
                        .accessibilityHint(String(localized: "Numele produsului, obligatoriu"))
                    TextField("Variantă (opțional)", text: $draft.variant)
                        .accessibilityHint(String(localized: "De exemplu mărimea sau ambalajul"))
                } footer: {
                    Text("Numele vechi rămâne recunoscut la scanările următoare.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(NeonBackground().ignoresSafeArea())
            .navigationTitle("Redenumește")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anulează") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvează") { onSave(draft) }.disabled(!draft.isValid)
                }
            }
        }
    }
}

/// Fluxul de unire într-un sheet: alegere surse → confirmare. `onMerged` se apelează după succes.
struct ProductMergeFlowView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: ProductMergeModel
    var onMerged: () -> Void

    init(model: ProductMergeModel, onMerged: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onMerged = onMerged
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                switch model.phase {
                case .picking: picker.transition(.opacity)
                case .confirming: confirmation.transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : Motion.snappy, value: model.phase)
            .navigationTitle("Unește produse")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anulează") { dismiss() }
                }
            }
        }
        .onAppear { model.loadCandidates(context: context) }
        .alert(
            String(localized: "Eroare"),
            isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.dismissError() } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    // MARK: - Alegere

    private var picker: some View {
        List(model.visibleCandidates) { item in
            Button { model.toggle(item.id) } label: {
                HStack(spacing: Spacing.m) {
                    Image(systemName: model.selected.contains(item.id) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(model.selected.contains(item.id) ? Neon.cyan : .white.opacity(0.6))
                    Text(item.title).foregroundStyle(.white)
                    Spacer(minLength: Spacing.s)
                    Text(ProductFormat.priceCountText(item.priceCount))
                        .font(.caption).foregroundStyle(.white.opacity(0.7))
                }
            }
            .listRowBackground(Color.white.opacity(0.08))
            .accessibilityAddTraits(model.selected.contains(item.id) ? .isSelected : [])
            .accessibilityHint(String(localized: "Atinge ca să incluzi sau să excluzi produsul din unire"))
        }
        .scrollContentBackground(.hidden)
        .searchable(text: $model.query, prompt: String(localized: "Caută produs"))
        .safeAreaInset(edge: .bottom) {
            Button { model.goToConfirmation(context: context) } label: {
                Text("Continuă").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .disabled(!model.canContinue)
            .padding(Spacing.l)
        }
        .overlay {
            if model.candidates.isEmpty {
                EmptyState(
                    symbol: "square.stack.3d.up.slash",
                    title: String(localized: "Niciun alt produs"),
                    message: String(localized: "Nu există alte produse cu care să unești."))
            }
        }
    }

    // MARK: - Confirmare

    private var confirmation: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                GlassCard {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        Text(model.impactText).font(.headline).foregroundStyle(.white)
                        Text(model.deletionText).foregroundStyle(.white.opacity(0.85))
                        Label("Se face automat o copie de siguranță înainte.", systemImage: "externaldrive.badge.checkmark")
                            .font(.footnote).foregroundStyle(.white.opacity(0.7))
                    }
                }
                Button(role: .destructive) {
                    if model.confirm(context: context) {
                        onMerged()
                        dismiss()
                    }
                } label: {
                    Text("Unește").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(Neon.red)
                .accessibilityHint(String(localized: "Mută prețurile și liniile de bon și șterge produsele sursă"))
                Button("Înapoi") { model.backToPicking() }.foregroundStyle(.white.opacity(0.85))
            }
            .padding(Spacing.l)
        }
    }
}

#Preview("Unire") {
    if let seeded = ProductsPreviewData.seed() {
        ProductMergeFlowView(
            model: ProductMergeModel(targetID: seeded.productID, targetTitle: "Lapte Brand A 1 L"),
            onMerged: {}
        )
        .modelContainer(seeded.container)
    }
}

#Preview("Redenumire") {
    ProductRenameSheet(name: "Lapte Brand A", variant: "1 L", onSave: { _ in })
}
