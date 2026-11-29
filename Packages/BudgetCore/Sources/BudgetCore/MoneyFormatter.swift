import Foundation

/// Formatare românească determinist pentru sume (fără `Locale`/`NumberFormatter`, identic pe Linux și iOS).
/// Folosește exclusiv aritmetică pe `minorUnits`, fără `Double`.
public enum MoneyFormatter {
    /// Suma cu sufix de monedă, ex. „1.234,56 lei”, „-12,00 lei”, „5.000 Ft”.
    /// Monede necunoscute: codul ISO după sumă („10,00 CHF”). `showSign` adaugă „+” la sume pozitive.
    public static func format(_ money: Money, showSign: Bool = false) -> String {
        var s = amountString(money)
        if showSign && money.minorUnits > 0 { s = "+" + s }
        return s + " " + suffix(for: money.currency)
    }

    /// Doar numărul formatat („1.234,56”, „-0,05”), fără sufix de monedă.
    public static func amountString(_ money: Money) -> String {
        let scale = UInt64(money.currency.minorUnitScale)
        let magnitude = money.minorUnits.magnitude
        let sign = money.minorUnits < 0 ? "-" : ""
        var text = groupThousands(magnitude / scale)
        if scale > 1 {
            let frac = String(magnitude % scale)
            text += "," + String(repeating: "0", count: max(0, 2 - frac.count)) + frac
        }
        return sign + text
    }

    /// Formă compactă pentru axele charturilor, fără monedă: „950”, „1,2k”, „12k”, „1,5M”.
    /// Rotunjire la jumătate în sus (în valoare absolută).
    public static func compact(_ money: Money) -> String {
        let scale = UInt64(money.currency.minorUnitScale)
        let magnitude = money.minorUnits.magnitude
        let major = (magnitude + scale / 2) / scale
        let sign = (money.minorUnits < 0 && major > 0) ? "-" : ""
        if major < 1000 { return sign + String(major) }

        // O singură rotunjire, direct din unități minore (evită dubla rotunjire).
        let tenthsK = (magnitude + scale * 50) / (scale * 100)
        if tenthsK < 10_000 { return sign + tenths(tenthsK) + "k" }
        let tenthsM = (magnitude + scale * 50_000) / (scale * 100_000)
        return sign + tenths(tenthsM) + "M"
    }

    private static func tenths(_ value: UInt64) -> String {
        let whole = value / 10, frac = value % 10
        return frac == 0 ? String(whole) : "\(whole),\(frac)"
    }

    private static func groupThousands(_ value: UInt64) -> String {
        let digits = Array(String(value))
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(".") }
            out.append(ch)
        }
        return out
    }

    private static func suffix(for currency: Currency) -> String {
        switch currency.rawValue {
        case "RON": return "lei"
        case "EUR": return "€"
        case "USD": return "$"
        case "GBP": return "£"
        case "HUF": return "Ft"
        default: return currency.rawValue
        }
    }
}
