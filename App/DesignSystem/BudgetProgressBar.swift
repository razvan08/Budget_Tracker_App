import SwiftUI

/// Bară de progres pentru buget. `progress` e un raport (0 … ∞), nu o sumă de bani; bara se oprește la 100%.
struct BudgetProgressBar: View {
    var progress: Double
    var color: Color
    var height: CGFloat = 10

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double {
        progress.isFinite ? min(max(progress, 0), 1) : 0
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Capsule().fill(color).frame(width: proxy.size.width * fraction)
            }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : Motion.standard, value: fraction)
        // Valoarea e citită de rândul părinte (label combinat).
        .accessibilityHidden(true)
    }
}

#Preview("BudgetProgressBar") {
    ZStack {
        NeonBackground().ignoresSafeArea()
        VStack(spacing: Spacing.l) {
            BudgetProgressBar(progress: 0.4, color: Neon.cyan)
            BudgetProgressBar(progress: 0.85, color: Neon.amber)
            BudgetProgressBar(progress: 1.3, color: Neon.red)
        }
        .padding(Spacing.l)
    }
}
