import SwiftUI

/// Alegerea categoriei pentru un buget nou (doar categoriile fără buget).
struct CategoryBudgetPickerSheet: View {
    let options: [CategoryOption]
    var onPick: (CategoryOption) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                ScrollView { content.padding(Spacing.l) }
            }
            .navigationTitle("Alege categoria")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { cancelItem }
        }
        .preferredColorScheme(.dark)
    }

    @ToolbarContentBuilder
    private var cancelItem: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Anulează") { dismiss() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if options.isEmpty {
            Text("Toate categoriile au deja buget.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        } else {
            GlassEffectContainer(spacing: Spacing.s) {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    ForEach(options) { option in
                        CategoryChip(name: option.displayName, symbol: option.icon, color: option.color) {
                            onPick(option)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#Preview("Picker categorie") {
    CategoryBudgetPickerSheet(
        options: [
            CategoryOption(id: UUID(), name: "Mâncare", parentName: nil, icon: "fork.knife", color: Neon.lime),
            CategoryOption(id: UUID(), name: "Transport", parentName: nil, icon: "car", color: Neon.cyan),
        ],
        onPick: { _ in })
}
