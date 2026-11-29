import BudgetCore
import SwiftData
import SwiftUI

/// Sheet compact pentru o tranzacție „De verificat”: alege categoria, opțional învață comerciantul, confirmă.
struct PendingCategorySheet: View {
    let transaction: BudgetTransaction
    /// Cere editorul complet; părintele îl deschide după închiderea acestui sheet.
    let onEditAll: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var categories: [BudgetCategory] = []
    @State private var selectedID: UUID?
    @State private var learn = true
    @State private var errorMessage: String?
    @State private var saveTick = 0

    private var merchantName: String? {
        if let n = transaction.merchant?.canonicalName, !n.isEmpty { return n }
        return nil
    }

    private var willConfirm: Bool { transaction.amountMinor > 0 }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                List {
                    Section {
                        ForEach(categories, id: \.id) { category in row(category) }
                    }
                    .listRowBackground(Color.clear)
                    if let merchantName {
                        Toggle("Ține minte pentru \(merchantName)", isOn: $learn)
                            .tint(Neon.cyan)
                            .foregroundStyle(.white)
                            .listRowBackground(Color.clear)
                    }
                    Button("Editează tot") { onEditAll(); dismiss() }
                        .listRowBackground(Color.clear)
                    if let errorMessage {
                        Text(errorMessage).font(.footnote).foregroundStyle(Neon.red)
                            .listRowBackground(Color.clear)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Alege categoria")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anulează") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Button(willConfirm ? String(localized: "Salvează și confirmă") : String(localized: "Salvează categoria")) { save() }
                    .buttonStyle(.glassProminent)
                    .disabled(selectedID == nil)
                    .padding(Spacing.l)
            }
            .task {
                categories = (try? ManualEntryStore(context: context).categoriesForPicker()) ?? []
                selectedID = transaction.category?.id
            }
            .haptic(.success, trigger: saveTick)
        }
    }

    private func row(_ category: BudgetCategory) -> some View {
        let color = Neon.color(forCategory: category.id, hex: category.colorHex)
        let isSelected = selectedID == category.id
        return Button { selectedID = category.id } label: {
            HStack(spacing: Spacing.m) {
                Image(systemName: category.icon)
                    .foregroundStyle(color)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                Text(category.name).foregroundStyle(.white)
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Neon.cyan)
                        .accessibilityHidden(true)
                }
            }
            .padding(.leading, category.parent == nil ? 0 : Spacing.l)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func save() {
        guard let id = selectedID else { return }
        do {
            try PendingInboxStore(context: context).assignCategory(
                transaction, categoryID: id, learn: learn && merchantName != nil, confirm: true)
            saveTick += 1
            dismiss()
        } catch {
            errorMessage = PendingInboxView.message(for: error)
        }
    }
}
