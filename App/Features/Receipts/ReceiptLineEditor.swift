import BudgetCore
import SwiftUI

/// Rând editabil pentru o linie de bon: nume, cantitate, total linie.
struct ReceiptLineEditor: View {
    @Binding var line: EditableReceiptLine
    var currency: Currency = .ron
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            nameField
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
                : AnyLayout(HStackLayout(spacing: Spacing.m))
            layout {
                quantityField
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                totalField
            }
            unitPriceCaption
        }
        .foregroundStyle(.white)
        .padding(.vertical, Spacing.xs)
    }

    @ViewBuilder
    private var unitPriceCaption: some View {
        if let implied = line.impliedUnitPrice(currency: currency) {
            let amount = MoneyFormatter.format(implied.price)
            let text = implied.isWhole
                ? String(localized: "≈ \(amount) / buc")
                : String(localized: "≈ \(amount) / kg")
            let spoken = implied.isWhole
                ? String(localized: "Preț unitar aproximativ \(amount) pe bucată")
                : String(localized: "Preț unitar aproximativ \(amount) pe kilogram")
            Text(text)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityLabel(Text(spoken))
        }
    }

    private var nameField: some View {
        TextField("Produs", text: $line.name)
            .font(.body.weight(.medium))
            .textInputAutocapitalization(.sentences)
            .accessibilityLabel(Text("Numele produsului"))
    }

    private var quantityField: some View {
        HStack(spacing: Spacing.xs) {
            Text("Cant.").font(.caption).foregroundStyle(.white.opacity(0.7))
            TextField("1", text: $line.quantityText)
                .keyboardType(.decimalPad)
                .frame(minWidth: 56)
                .monospacedDigit()
                .accessibilityLabel(Text("Cantitate"))
        }
    }

    private var totalField: some View {
        TextField("0,00", text: $line.totalText)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(maxWidth: 120)
            .accessibilityLabel(Text("Total linie"))
    }
}
