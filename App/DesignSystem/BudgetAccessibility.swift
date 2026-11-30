import BudgetCore
import Foundation

/// Texte pentru VoiceOver legate de buget (logică pură, testabilă).
enum BudgetAccessibility {
    /// „65% din buget, rămas 350,00 lei” / „112% din buget, depășit cu 120,00 lei”.
    /// `progress` e un raport (0 … ∞), nu o sumă de bani; valorile negative sau non-finite devin 0.
    static func value(progress: Double, remaining: Money) -> String {
        let percent = Self.percent(progress)
        if remaining.minorUnits < 0 {
            let over = MoneyFormatter.format(Money(minorUnits: -remaining.minorUnits, currency: remaining.currency))
            return String(localized: "\(percent)% din buget, depășit cu \(over)")
        }
        return String(localized: "\(percent)% din buget, rămas \(MoneyFormatter.format(remaining))")
    }

    /// Procent întreg, rotunjit; 0 pentru valori invalide.
    static func percent(_ progress: Double) -> Int {
        guard progress.isFinite else { return 0 }
        return Int((max(0, progress) * 100).rounded())
    }
}
