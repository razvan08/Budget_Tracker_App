import SwiftUI

/// Rândul unui buget de categorie: chip, bară de progres, „X din Y”, „Rămân/Depășit”, proiecție.
struct CategoryBudgetRowView: View {
    let row: CategoryBudgetRow
    var onTap: () -> Void

    var body: some View {
        tappableCard
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.accessibilityText)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default) { onTap() }
    }

    private var tappableCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                header
                BudgetProgressBar(progress: row.ratio, color: row.level.color)
                Text(row.spentOfLimitText)
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                Text(row.remainingText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(row.level == .ok ? Color.white.opacity(0.85) : row.level.color)
                if let projectionText = row.projectionText {
                    projection(projectionText)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }

    private var header: some View {
        HStack {
            CategoryChip(name: row.option.displayName, symbol: row.option.icon, color: row.option.color, action: onTap)
            Spacer(minLength: Spacing.s)
            Text(verbatim: row.percentText)
                .font(.system(.headline, design: .rounded).weight(.heavy))
                .monospacedDigit()
                .foregroundStyle(row.level.color)
        }
    }

    private func projection(_ text: String) -> some View {
        let color: Color = row.projectionExceedsLimit ? Neon.amber : Color.white.opacity(0.75)
        return Text(text)
            .font(.footnote)
            .foregroundStyle(color)
    }
}
