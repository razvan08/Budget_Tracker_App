import BudgetCore
import SwiftUI

extension Color {
    /// Culoare sRGB din valoare hex `0xRRGGBB`.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

extension Color {
    /// Parsează „#RRGGBB” sau „RRGGBB”; orice altceva dă `nil`.
    init?(hexString: String) {
        var s = hexString.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, s.allSatisfy(\.isHexDigit), let value = UInt32(s, radix: 16) else {
            return nil
        }
        self.init(hex: value)
    }
}

/// Accente neon ale design system-ului.
enum Neon {
    static let cyan = Color(hex: 0x00E5FF)
    static let magenta = Color(hex: 0xFF3DF5)
    static let lime = Color(hex: 0xB6FF3B)
    static let amber = Color(hex: 0xFFB020)
    static let red = Color(hex: 0xFF3B5C)

    /// Paletă pentru categorii (10 culori neon, distincte între ele).
    static let categoryPalette: [Color] = [
        Color(hex: 0x00E5FF), // cyan
        Color(hex: 0xFF3DF5), // magenta
        Color(hex: 0xB6FF3B), // lime
        Color(hex: 0xFFB020), // amber
        Color(hex: 0xFF3B5C), // roșu
        Color(hex: 0x7C5CFF), // violet
        Color(hex: 0x2DFFA7), // mentă
        Color(hex: 0xFF7A3D), // portocaliu
        Color(hex: 0x3D8BFF), // albastru
        Color(hex: 0xFF8AD8), // roz
    ]

    /// Culoarea categoriei: `hex` („#RRGGBB”) dacă e valid, altfel paleta derivată determinist din id.
    static func color(forCategory id: UUID, hex: String?) -> Color {
        if let hex, let parsed = Color(hexString: hex) { return parsed }
        let index = CategoryPalette.index(for: id, count: categoryPalette.count)
        return categoryPalette[min(max(index, 0), categoryPalette.count - 1)]
    }
}

/// Suprafețe / fundaluri.
enum Surface {
    /// Indigo foarte închis, baza fundalului mesh.
    static let bg = Color(hex: 0x0B0620)
    static let black = Color.black
}

enum Radius {
    static let card: CGFloat = 28
    static let chip: CGFloat = 14
}

/// Grilă de 4pt.
enum Spacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

enum Motion {
    /// Spring standard pentru carduri, inele, tranziții de valori.
    static var standard: Animation { .spring(response: 0.4, dampingFraction: 0.75) }
    /// Pentru elemente mici (chips, selecții).
    static var snappy: Animation { .snappy }
}

#Preview("Tokens") {
    ZStack {
        Surface.bg.ignoresSafeArea()
        VStack(spacing: Spacing.l) {
            HStack(spacing: Spacing.s) {
                ForEach(Array([Neon.cyan, Neon.magenta, Neon.lime, Neon.amber, Neon.red].enumerated()), id: \.offset) { _, c in
                    RoundedRectangle(cornerRadius: Radius.chip).fill(c).frame(width: 52, height: 52)
                }
            }
            HStack(spacing: Spacing.xs) {
                ForEach(Array(Neon.categoryPalette.enumerated()), id: \.offset) { _, c in
                    Circle().fill(c).frame(width: 24, height: 24)
                }
            }
            // hex valid (cu/fără #), hex invalid → paletă, fără hex → paletă
            HStack(spacing: Spacing.xs) {
                Circle().fill(Neon.color(forCategory: UUID(), hex: "#FF7A3D")).frame(width: 24, height: 24)
                Circle().fill(Neon.color(forCategory: UUID(), hex: "3D8BFF")).frame(width: 24, height: 24)
                Circle().fill(Neon.color(forCategory: UUID(), hex: "zzz")).frame(width: 24, height: 24)
                Circle().fill(Neon.color(forCategory: UUID(), hex: nil)).frame(width: 24, height: 24)
            }
        }
    }
}
