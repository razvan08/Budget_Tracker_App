import SwiftUI

/// Chip de categorie (nume + simbol + culoare). `action` e apelată la tap.
struct CategoryChip: View {
    var name: String
    var symbol: String
    var color: Color
    var isSelected: Bool = false
    var action: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Label(name, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSelected ? Color.white : color)
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, Spacing.s)
        }
        .buttonStyle(.plain)
        .glassEffect(glass, in: .rect(cornerRadius: Radius.chip))
        .scaleEffect(isSelected && !reduceMotion ? 1.04 : 1)
        .animation(reduceMotion ? nil : Motion.snappy, value: isSelected)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var glass: Glass {
        isSelected ? Glass.regular.tint(color.opacity(0.55)).interactive() : Glass.regular.interactive()
    }
}

#Preview("CategoryChip") {
    struct Demo: View {
        @State private var selected = 0
        private let items: [(String, String, Color)] = [
            ("Mâncare", "fork.knife", Neon.lime),
            ("Transport", "car.fill", Neon.cyan),
            ("Distracție", "gamecontroller.fill", Neon.magenta),
        ]
        var body: some View {
            ZStack {
                NeonBackground().ignoresSafeArea()
                GlassEffectContainer(spacing: Spacing.s) {
                    HStack(spacing: Spacing.s) {
                        ForEach(items.indices, id: \.self) { i in
                            CategoryChip(name: items[i].0, symbol: items[i].1, color: items[i].2, isSelected: selected == i) {
                                selected = i
                            }
                        }
                    }
                }
            }
        }
    }
    return Demo()
}
