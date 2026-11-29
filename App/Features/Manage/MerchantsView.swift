import BudgetCore
import SwiftData
import SwiftUI

/// Snapshot fără model (id + nume afișat) pentru sheet și dialog.
private struct MerchantTarget: Identifiable {
    let id: UUID
    let name: String
}

/// Lista comercianților: căutare, editare și ștergere (tranzacțiile rămân, fără comerciant).
struct MerchantsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BudgetMerchant.canonicalName) private var merchants: [BudgetMerchant]

    @State private var query = ""
    @State private var editing: MerchantTarget?
    @State private var pendingDelete: MerchantTarget?
    @State private var errorMessage: String?
    @State private var deleteTick = 0

    private var visible: [BudgetMerchant] {
        // `@Query` e deja sortat după `canonicalName`.
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return merchants }
        return merchants.filter { merchant in
            merchant.canonicalName.localizedStandardContains(q)
                || merchant.aliases.contains { $0.localizedStandardContains(q) }
        }
    }

    var body: some View {
        ZStack {
            NeonBackground().ignoresSafeArea()
            if merchants.isEmpty {
                EmptyState(
                    symbol: "storefront",
                    title: String(localized: "Niciun comerciant"),
                    message: String(localized: "Comercianții apar aici pe măsură ce adaugi cheltuieli."))
            } else if visible.isEmpty {
                EmptyState(
                    symbol: "magnifyingglass",
                    title: String(localized: "Niciun rezultat"),
                    message: String(localized: "Schimbă căutarea."))
            } else {
                list
            }
        }
        .navigationTitle("Comercianți")
        .searchable(text: $query, prompt: Text("Caută comerciant"))
        .sheet(item: $editing) { target in
            if let merchant = merchants.first(where: { $0.id == target.id }) {
                MerchantEditorView(merchant: merchant)
            }
        }
        .confirmationDialog(
            "Ștergi comerciantul?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { target in
            Button("Șterge", role: .destructive) { delete(target) }
            Button("Anulează", role: .cancel) { pendingDelete = nil }
        } message: { target in
            Text(deleteMessage(for: target))
        }
        .alert("Nu s-a putut șterge", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } })
        ) {
            Button("Închide", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .haptic(.warning, trigger: deleteTick)
    }

    private var list: some View {
        let store = MerchantStore(context: context)
        return List {
            ForEach(visible) { merchant in
                Button { editing = MerchantTarget(id: merchant.id, name: merchant.canonicalName) } label: {
                    MerchantRow(merchant: merchant, transactionCount: store.transactionCount(of: merchant))
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(
                    top: Spacing.xs, leading: Spacing.l, bottom: Spacing.xs, trailing: Spacing.l))
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        pendingDelete = MerchantTarget(id: merchant.id, name: merchant.canonicalName)
                    } label: {
                        Label("Șterge", systemImage: "trash")
                    }
                }
                .accessibilityAction(named: Text("Șterge")) {
                    pendingDelete = MerchantTarget(id: merchant.id, name: merchant.canonicalName)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func deleteMessage(for target: MerchantTarget) -> String {
        guard let merchant = merchants.first(where: { $0.id == target.id }) else { return "" }
        let impact = MerchantStore(context: context).deletionImpact(of: merchant)
        var lines = [String(localized: "Tranzacțiile (\(impact.transactions)) rămân, fără comerciant.")]
        if impact.budgets > 0 {
            lines.append(impact.budgets == 1
                ? String(localized: "Se șterge un buget.") : String(localized: "Se șterg \(impact.budgets) bugete."))
        }
        if impact.recurringRules > 0 {
            lines.append(impact.recurringRules == 1
                ? String(localized: "O regulă recurentă rămâne fără comerciant.")
                : String(localized: "\(impact.recurringRules) reguli recurente rămân fără comerciant."))
        }
        return lines.joined(separator: "\n")
    }

    private func delete(_ target: MerchantTarget) {
        // State-ul se golește înainte de ștergere; după succes nu mai există model de citit.
        pendingDelete = nil
        guard let merchant = merchants.first(where: { $0.id == target.id }) else { return }
        do {
            try MerchantStore(context: context).delete(merchant)
            deleteTick += 1
        } catch {
            errorMessage = ManageErrorText.message(for: error)
        }
    }
}

private struct MerchantRow: View {
    let merchant: BudgetMerchant
    let transactionCount: Int

    var body: some View {
        let category = merchant.defaultCategory
        let color = category.map { Neon.color(forCategory: $0.id, hex: $0.colorHex) } ?? Neon.cyan.opacity(0.6)
        HStack(spacing: Spacing.m) {
            MerchantAvatar(name: merchant.canonicalName, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(merchant.canonicalName)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(countText)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
            Spacer(minLength: Spacing.s)
            if let category {
                Label(category.name, systemImage: category.icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, Spacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var countText: String {
        switch transactionCount {
        case 0: String(localized: "Nicio tranzacție")
        case 1: String(localized: "o tranzacție")
        default: String(localized: "\(transactionCount) tranzacții")
        }
    }
}

#Preview("Comercianți") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let _ = ManagePreviewData.seed(container)
        NavigationStack { MerchantsView() }
            .modelContainer(container)
            .preferredColorScheme(.dark)
    }
}
