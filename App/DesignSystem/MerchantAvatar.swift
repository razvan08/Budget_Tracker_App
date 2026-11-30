import BudgetCore
import SwiftUI

/// Avatar rotund cu inițialele comerciantului, colorat după categorie.
struct MerchantAvatar: View {
    var name: String
    var color: Color
    var size: CGFloat = 44

    var body: some View {
        Text(MerchantInitials.initials(for: name))
            .font(.system(size: size * 0.38, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                Circle().fill(LinearGradient(
                    colors: [color.opacity(0.9), color.opacity(0.45)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
            )
            .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

#Preview("MerchantAvatar") {
    ZStack {
        NeonBackground().ignoresSafeArea()
        HStack(spacing: Spacing.m) {
            MerchantAvatar(name: "Magazin Test", color: Neon.lime)
            MerchantAvatar(name: "Transport Demo", color: Neon.cyan)
            MerchantAvatar(name: "", color: Neon.magenta, size: 56)
        }
    }
}
