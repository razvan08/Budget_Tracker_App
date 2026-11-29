import SwiftUI

/// Avatar rotund cu inițialele comerciantului, colorat după categorie.
struct MerchantAvatar: View {
    var name: String
    var color: Color
    var size: CGFloat = 44

    var body: some View {
        Text(Self.initials(for: name))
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

    /// Primele litere ale primelor două cuvinte (max. 2), majuscule; „?” dacă numele e gol.
    static func initials(for name: String) -> String {
        let letters = name
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .prefix(2)
            .compactMap { $0.first }
        let result = String(letters).uppercased()
        return result.isEmpty ? "?" : result
    }
}

#Preview("MerchantAvatar") {
    ZStack {
        NeonBackground().ignoresSafeArea()
        HStack(spacing: Spacing.m) {
            MerchantAvatar(name: "Mega Image", color: Neon.lime)
            MerchantAvatar(name: "bolt", color: Neon.cyan)
            MerchantAvatar(name: "", color: Neon.magenta, size: 56)
        }
    }
}
