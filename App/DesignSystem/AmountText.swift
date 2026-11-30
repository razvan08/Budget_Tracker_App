import BudgetCore
import SwiftUI

/// Sumă formatată (RON: „1.234,56 lei”) cu tranziție numerică.
struct AmountText: View {
    var money: Money
    var showSign: Bool = false
    var size: CGFloat = 34

    @ScaledMetric(relativeTo: .title) private var scale: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(MoneyFormatter.format(money, showSign: showSign))
            .font(.system(size: size * scale, weight: .heavy, design: .rounded))
            .monospacedDigit()
            // Double e doar un indiciu de direcție pentru numericText, nu un calcul cu bani.
            .contentTransition(.numericText(value: Double(money.minorUnits)))
            .animation(reduceMotion ? nil : Motion.standard, value: money)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }
}

#Preview("AmountText") {
    struct Demo: View {
        @State private var money = Money(minorUnits: 123_456)
        var body: some View {
            ZStack {
                NeonBackground().ignoresSafeArea()
                VStack(spacing: Spacing.l) {
                    AmountText(money: money).foregroundStyle(.white)
                    AmountText(money: Money(minorUnits: -4_599), showSign: true, size: 22)
                        .foregroundStyle(Neon.red)
                    Button("Schimbă") { money = Money(minorUnits: Int64.random(in: 100...999_999)) }
                        .buttonStyle(.glass)
                }
            }
        }
    }
    return Demo()
}
