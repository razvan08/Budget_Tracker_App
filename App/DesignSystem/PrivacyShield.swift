import SwiftUI

/// Overlay full-screen opac, fără sume: acoperă conținutul cât timp aplicația nu e activă,
/// ca snapshot-ul din app switcher să nu conțină date. Mereu activ (nu depinde de blocarea cu Face ID).
struct PrivacyShield: View {
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 56

    var body: some View {
        ZStack {
            Color.black
            NeonBackground()
            Rectangle().fill(.ultraThinMaterial)
            Image(systemName: "lock.fill")
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

#Preview("PrivacyShield") {
    PrivacyShield()
}
