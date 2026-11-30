import BudgetCore
import SwiftUI

/// Tastatură numerică 4×3 pentru sume. Lucrează direct pe `AmountEntry` (logica e în BudgetCore).
struct AmountKeypad: View {
    @Binding var entry: AmountEntry

    @State private var acceptedTick = 0
    @State private var rejectedTick = 0

    private let rows: [[AmountEntry.Key]] = [
        [.digit(1), .digit(2), .digit(3)],
        [.digit(4), .digit(5), .digit(6)],
        [.digit(7), .digit(8), .digit(9)],
        [.decimalSeparator, .digit(0), .backspace],
    ]

    var body: some View {
        GlassEffectContainer(spacing: Spacing.s) {
            VStack(spacing: Spacing.s) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(spacing: Spacing.s) {
                        ForEach(rows[r].indices, id: \.self) { c in
                            keyView(rows[r][c])
                        }
                    }
                }
            }
        }
        .haptic(.keyTap, trigger: acceptedTick)
        .haptic(.warning, trigger: rejectedTick)
    }

    private func isEnabled(_ key: AmountEntry.Key) -> Bool {
        if key == .decimalSeparator { return entry.currency.minorUnitScale != 1 }
        return true
    }

    @ViewBuilder
    private func keyView(_ key: AmountEntry.Key) -> some View {
        let enabled = isEnabled(key)
        label(for: key)
            .font(.system(.title, design: .rounded, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(.rect(cornerRadius: Radius.chip))
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Radius.chip))
            .opacity(enabled ? 1 : 0.3)
            .onTapGesture { handle(key) }
            .onLongPressGesture(minimumDuration: 0.5) {
                if key == .backspace { handle(.clear) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText(for: key))
            .accessibilityAddTraits([.isButton, .isKeyboardKey])
            .accessibilityAction { handle(key) }
    }

    @ViewBuilder
    private func label(for key: AmountEntry.Key) -> some View {
        switch key {
        case .digit(let d): Text(String(d))
        case .decimalSeparator: Text(",")
        case .backspace, .clear: Image(systemName: "delete.left")
        }
    }

    private func accessibilityText(for key: AmountEntry.Key) -> String {
        switch key {
        case .digit(let d): Self.digitName(d)
        case .decimalSeparator: String(localized: "Virgulă")
        case .backspace, .clear: String(localized: "Șterge")
        }
    }

    private static func digitName(_ d: Int) -> String {
        switch d {
        case 0: String(localized: "zero")
        case 1: String(localized: "unu")
        case 2: String(localized: "doi")
        case 3: String(localized: "trei")
        case 4: String(localized: "patru")
        case 5: String(localized: "cinci")
        case 6: String(localized: "șase")
        case 7: String(localized: "șapte")
        case 8: String(localized: "opt")
        case 9: String(localized: "nouă")
        default: String(d)
        }
    }

    private func handle(_ key: AmountEntry.Key) {
        guard isEnabled(key) else { rejectedTick += 1; return }
        var copy = entry
        if copy.press(key) {
            entry = copy
            acceptedTick += 1
        } else {
            rejectedTick += 1
        }
    }
}

#Preview("AmountKeypad") {
    struct Demo: View {
        @State private var entry = AmountEntry()
        var body: some View {
            ZStack {
                NeonBackground().ignoresSafeArea()
                VStack {
                    Text(entry.displayText).font(.largeTitle).foregroundStyle(.white)
                    AmountKeypad(entry: $entry)
                }
                .padding(Spacing.l)
            }
        }
    }
    return Demo()
}
