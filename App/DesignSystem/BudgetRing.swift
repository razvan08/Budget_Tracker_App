import SwiftUI

/// Inel de progres pentru buget. `progress` e un raport (0 … ∞), nu o sumă de bani:
/// cyan→magenta sub 0,8; amber la ≥ 0,8; roșu la ≥ 1.
struct BudgetRing<Center: View>: View {
    var progress: Double
    var lineWidth: CGFloat = 14
    /// Text complet pentru VoiceOver (ex. din `BudgetAccessibility.value`); implicit doar procentul.
    var accessibilityValueText: String?
    private let center: Center

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0
    @State private var appeared = false

    init(
        progress: Double, lineWidth: CGFloat = 14, accessibilityValueText: String? = nil,
        @ViewBuilder center: () -> Center
    ) {
        self.progress = progress
        self.lineWidth = lineWidth
        self.accessibilityValueText = accessibilityValueText
        self.center = center()
    }

    private var clamped: Double {
        progress.isFinite ? max(0, progress) : 0
    }

    private var colors: [Color] {
        if clamped >= 1 { return [Neon.red, Neon.red.opacity(0.75)] }
        if clamped >= 0.8 { return [Neon.amber.opacity(0.8), Neon.amber] }
        return [Neon.cyan, Neon.magenta]
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.12), lineWidth: lineWidth)
            if shown > 0 {
                Circle()
                    .trim(from: 0, to: min(shown, 1))
                    .stroke(
                        AngularGradient(
                            colors: colors,
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360 * max(min(shown, 1), 0.01))
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: colors.last?.opacity(0.5) ?? .clear, radius: 8)
            }
            center
        }
        .padding(lineWidth / 2)
        // Cu reduceMotion: starea inițială e opacity 0, apoi fade-in la 1.
        .opacity(reduceMotion && !appeared ? 0 : 1)
        .onAppear {
            if reduceMotion {
                shown = clamped
                withAnimation(.easeIn(duration: 0.25)) { appeared = true }
            } else {
                appeared = true
                withAnimation(Motion.standard) { shown = clamped }
            }
        }
        .onChange(of: clamped) { _, new in
            if reduceMotion {
                shown = new
            } else {
                withAnimation(Motion.standard) { shown = new }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Progres buget"))
        .accessibilityValue(accessibilityValueText ?? String(localized: "\(BudgetAccessibility.percent(clamped)) la sută"))
    }
}

extension BudgetRing where Center == EmptyView {
    init(progress: Double, lineWidth: CGFloat = 14) {
        self.init(progress: progress, lineWidth: lineWidth) { EmptyView() }
    }
}

#Preview("BudgetRing") {
    ZStack {
        NeonBackground().ignoresSafeArea()
        HStack(spacing: Spacing.l) {
            ForEach([0.45, 0.85, 1.2], id: \.self) { value in
                BudgetRing(progress: value) {
                    Text("\(Int(value * 100))%")
                        .font(.system(.headline, design: .rounded).weight(.heavy))
                        .foregroundStyle(.white)
                }
                .frame(width: 100, height: 100)
            }
        }
    }
}
