import Foundation

/// Parsează sume în formatele întâlnite în Shortcuts (trigger „Transaction”), notificări și bonuri:
/// "45,99 RON", "RON 45.99", "1.234,56 lei", "€12.50", "-12,00", "1,234.56 USD", "45".
public enum AmountParser {
    public static func parse(_ input: String, defaultCurrency: Currency = .ron) -> Money? {
        var text = input.replacingOccurrences(of: "\u{00A0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        // 1. Extrage moneda (cod sau simbol) de la început sau sfârșit.
        var currency: Currency?
        let tokens = text.split(separator: " ").map(String.init)
        if let first = tokens.first, let c = Currency.from(symbolOrCode: first), tokens.count > 1 {
            currency = c
            text = tokens.dropFirst().joined(separator: " ")
        } else if let last = tokens.last, let c = Currency.from(symbolOrCode: last), tokens.count > 1 {
            currency = c
            text = tokens.dropLast().joined(separator: " ")
        }
        for symbol in ["€", "$", "£"] where text.contains(symbol) {
            currency = currency ?? Currency.from(symbolOrCode: symbol)
            text = text.replacingOccurrences(of: symbol, with: "")
        }
        text = text.replacingOccurrences(of: " ", with: "")

        // 2. Normalizează separatorii zecimali / de mii.
        guard let normalized = normalizeNumber(text), let value = Decimal(string: normalized) else { return nil }
        // Plățile sunt cheltuieli: păstrăm valoarea absolută.
        let absolute = value < 0 ? -value : value
        return Money(decimal: absolute, currency: currency ?? defaultCurrency)
    }

    /// Transformă "1.234,56" / "1,234.56" / "45,9" / "45" în "1234.56" etc.
    static func normalizeNumber(_ raw: String) -> String? {
        var s = raw
        if s.hasPrefix("-") || s.hasPrefix("+") { s.removeFirst() }
        guard !s.isEmpty, s.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }) else { return nil }

        let lastDot = s.lastIndex(of: ".")
        let lastComma = s.lastIndex(of: ",")
        let decimalSeparator: Character?
        switch (lastDot, lastComma) {
        case let (d?, c?): decimalSeparator = d > c ? "." : ","
        case let (d?, nil): decimalSeparator = isDecimalPosition(s, d) ? "." : nil
        case let (nil, c?): decimalSeparator = isDecimalPosition(s, c) ? "," : nil
        default: decimalSeparator = nil
        }

        var result = ""
        for (index, ch) in zip(s.indices, s) {
            if ch.isNumber {
                result.append(ch)
            } else if let sep = decimalSeparator, ch == sep, index == s.lastIndex(of: sep) {
                result.append(".")
            }
        }
        return result.isEmpty ? nil : result
    }

    /// Un singur separator e zecimal dacă după el urmează 1–2 cifre (ex. "45,9", "45.99").
    /// "1.234" sau "12,000" sunt tratate ca separator de mii.
    private static func isDecimalPosition(_ s: String, _ index: String.Index) -> Bool {
        let digitsAfter = s.distance(from: index, to: s.endIndex) - 1
        let occurrences = s.filter { $0 == s[index] }.count
        return occurrences == 1 && (1...2).contains(digitsAfter)
    }
}
