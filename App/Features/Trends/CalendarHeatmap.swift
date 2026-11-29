import BudgetCore
import SwiftUI

/// Grilă de 7 coloane pentru luna aleasă; intensitatea e relativă la ziua cu cele mai mari cheltuieli.
struct CalendarHeatmap: View {
    var slots: [CalendarSlot]
    var weekdayLabels: [String]

    private let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: Spacing.xs), count: 7)

    var body: some View {
        VStack(spacing: Spacing.s) {
            header
            grid
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.summary(slots))
    }

    private var header: some View {
        LazyVGrid(columns: columns, spacing: Spacing.xs) {
            ForEach(Array(weekdayLabels.enumerated()), id: \.offset) { item in
                Text(item.element).font(.caption2).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
        }
    }

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: Spacing.xs) {
            ForEach(slots) { slot in
                CalendarCell(slot: slot)
            }
        }
    }

    static func summary(_ slots: [CalendarSlot]) -> String {
        guard let top = slots.filter({ $0.day != nil }).max(by: { $0.total < $1.total }),
              let day = top.day, top.total.minorUnits > 0
        else { return String(localized: "Nicio cheltuială în această perioadă") }
        let amount = MoneyFormatter.format(top.total)
        return String(localized: "Ziua cu cele mai mari cheltuieli: \(day), \(amount)")
    }
}

private struct CalendarCell: View {
    var slot: CalendarSlot

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(fill)
            if let day = slot.day {
                Text(String(day)).font(.caption2.weight(.semibold)).foregroundStyle(textColor)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// Zilele cu 0 (și celulele de aliniere) rămân goale.
    private var fill: Color {
        slot.intensity > 0 ? Neon.cyan.opacity(0.2 + 0.8 * slot.intensity) : Color.clear
    }

    /// Text închis pe celule intense (contrast pe cyan), alb în rest.
    private var textColor: Color {
        slot.intensity > 0.45 ? Surface.bg : Color.white.opacity(slot.intensity > 0 ? 0.95 : 0.5)
    }
}
