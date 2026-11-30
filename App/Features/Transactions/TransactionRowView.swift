import BudgetCore
import SwiftData
import SwiftUI

/// Un rând din lista de tranzacții: avatar, comerciant, categorie + oră, sumă.
struct TransactionRowView: View {
    let transaction: BudgetTransaction
    /// `true` doar când rândul apare în afara unui header de zi (altfel ziua e redundantă pentru VoiceOver).
    var includesDay: Bool = false

    private static let gray = Color(white: 0.55)

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let row = transaction.row
        let name = displayName(row)
        let color = categoryColor
        let time = transaction.date.formatted(
            .dateTime.hour().minute().locale(Locale(identifier: "ro_RO")))
        let subtitle = [row.categoryName, time].compactMap { $0 }.joined(separator: " · ")
        let amount = MoneyFormatter.format(row.amount)
        let isPending = transaction.status == .pending
        let day = transaction.date.formatted(
            .dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ro_RO")))

        HStack(spacing: Spacing.m) {
            MerchantAvatar(name: name, color: color)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack(spacing: Spacing.xs) {
                    if isPending {
                        Circle().fill(Neon.amber).frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                    }
                    Text(name)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                }
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
            }
            Spacer(minLength: Spacing.s)
            Text(amount)
                .font(.system(.headline, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(Spacing.m)
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.chip + 6))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(row.categoryName ?? String(localized: "fără categorie")), \(amount), \(includesDay ? day + ", " : "")\(time)\(isPending ? ", " + String(localized: "de verificat") : "")")
    }

    private func displayName(_ row: TransactionRow) -> String {
        if let n = row.merchantName, !n.isEmpty { return n }
        if let n = row.rawMerchant, !n.isEmpty { return n }
        return String(localized: "Fără comerciant")
    }

    private var categoryColor: Color {
        guard let category = transaction.category else { return Self.gray }
        return Neon.color(forCategory: category.id, hex: category.colorHex)
    }
}
