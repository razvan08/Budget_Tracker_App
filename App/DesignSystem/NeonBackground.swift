import SwiftUI

/// Fundal mesh-gradient 3×3 indigo/negru cu accente neon, animat lent.
/// Static dacă „Reduce Motion” e activ.
struct NeonBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = false

    private static let colors: [Color] = [
        Surface.black, Surface.bg, Surface.black,
        Color(hex: 0x2A0F6B), Neon.cyan.opacity(0.55), Neon.magenta.opacity(0.45),
        Surface.black, Color(hex: 0x14307A), Surface.black,
    ]

    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: points,
            colors: Self.colors
        )
        .overlay(Surface.bg.opacity(0.25))
        .accessibilityHidden(true)
        .onAppear { startIfNeeded() }
        .onChange(of: reduceMotion) { _, _ in startIfNeeded() }
    }

    private var points: [SIMD2<Float>] {
        let p = phase
        return [
            [0, 0], [p ? 0.6 : 0.4, 0], [1, 0],
            [0, p ? 0.4 : 0.6], [p ? 0.7 : 0.3, p ? 0.4 : 0.6], [1, p ? 0.6 : 0.4],
            [0, 1], [p ? 0.4 : 0.6, 1], [1, 1],
        ]
    }

    private func startIfNeeded() {
        if reduceMotion {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { phase = false }
        } else if !phase {
            withAnimation(.easeInOut(duration: 8).repeatForever(autoreverses: true)) { phase = true }
        }
    }
}

#Preview("NeonBackground") {
    NeonBackground().ignoresSafeArea()
}
