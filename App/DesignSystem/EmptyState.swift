import SwiftUI

/// Stare goală: simbol animat, titlu și mesaj.
struct EmptyState: View {
    var symbol: String
    var title: String
    var message: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize: CGFloat = 56

    var body: some View {
        VStack(spacing: Spacing.m) {
            Image(systemName: symbol)
                .font(.system(size: symbolSize, weight: .semibold))
                .accessibilityHidden(true)
                .foregroundStyle(Neon.cyan)
                .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
                .padding(.bottom, Spacing.s)
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
        }
        .padding(Spacing.xl)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

#Preview("EmptyState") {
    ZStack {
        NeonBackground().ignoresSafeArea()
        EmptyState(
            symbol: "tray",
            title: "Nicio tranzacție",
            message: "Adaugă prima cheltuială ca să vezi aici evoluția bugetului."
        )
    }
}
