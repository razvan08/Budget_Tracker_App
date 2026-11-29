import BudgetCore
import SwiftUI

/// Rând orizontal de sugestii de comercianți (chips cu avatar).
struct MerchantSuggestionRow: View {
    var suggestions: [MerchantCandidate]
    var categories: [BudgetCategory]
    var onPick: (MerchantCandidate) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: Spacing.s) {
                HStack(spacing: Spacing.s) {
                    ForEach(suggestions, id: \.id) { candidate in
                        Button { onPick(candidate) } label: {
                            HStack(spacing: Spacing.s) {
                                MerchantAvatar(name: candidate.name, color: color(for: candidate), size: 28)
                                Text(candidate.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, Spacing.m)
                            .padding(.vertical, Spacing.xs + 2)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Radius.chip))
                        .accessibilityLabel(Text("Comerciant \(candidate.name)"))
                    }
                }
            }
        }
    }

    private func color(for candidate: MerchantCandidate) -> Color {
        guard let id = candidate.defaultCategoryID,
              let category = categories.first(where: { $0.id == id }) else { return Neon.cyan }
        return Neon.color(forCategory: category.id, hex: category.colorHex)
    }
}

/// Rând scrollabil de categorii; subcategoriile apar indentate, după părinte.
struct CategoryPickerRow: View {
    var categories: [BudgetCategory]
    var selectedID: UUID?
    var onSelect: (UUID) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: Spacing.s) {
                HStack(spacing: Spacing.s) {
                    ForEach(categories, id: \.id) { category in
                        CategoryChip(
                            name: category.name,
                            symbol: category.icon,
                            color: Neon.color(forCategory: category.id, hex: category.colorHex),
                            isSelected: selectedID == category.id
                        ) { onSelect(category.id) }
                        .padding(.leading, category.parent == nil ? 0 : Spacing.s)
                    }
                }
            }
        }
    }
}
