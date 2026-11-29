import Foundation

/// Starea tastaturii numerice personalizate pentru introducerea unei sume.
/// Folosește exclusiv aritmetică pe `Int64` (fără `Double`); separatorul zecimal este virgula.
public struct AmountEntry: Sendable, Hashable {
    /// Tastele tastaturii numerice.
    public enum Key: Sendable, Hashable {
        case digit(Int)
        case decimalSeparator
        case backspace
        case clear
    }

    /// Numărul maxim de cifre ale părții întregi la tastare.
    public static let maxIntegerDigits = 9

    /// Moneda sumei introduse.
    public var currency: Currency

    private var integerPart: String = ""
    private var hasSeparator = false
    private var fractionPart: String = ""

    /// Intrare goală pentru o monedă.
    public init(currency: Currency = .ron) {
        self.currency = currency
    }

    /// Pornește de la o sumă existentă (editare): 12,00 → „12”, 12,50 → „12,50”, 12,05 → „12,05”.
    public init(money: Money) {
        self.currency = money.currency
        let magnitude = money.minorUnits.magnitude
        guard magnitude != 0 else { return }
        let scale = UInt64(money.currency.minorUnitScale)
        integerPart = String(magnitude / scale)
        let fraction = magnitude % scale
        if fraction != 0 {
            hasSeparator = true
            let digits = String(fraction)
            fractionPart = String(repeating: "0", count: max(0, Self.decimals(of: money.currency) - digits.count)) + digits
        }
    }

    private static func decimals(of currency: Currency) -> Int {
        currency.minorUnitScale == 1 ? 0 : 2
    }

    /// Procesează o tastă. Returnează `false` dacă tasta a fost respinsă sau nu a schimbat nimic.
    @discardableResult
    public mutating func press(_ key: Key) -> Bool {
        switch key {
        case .digit(let d):
            guard (0...9).contains(d) else { return false }
            let ch = String(d)
            if hasSeparator {
                guard fractionPart.count < Self.decimals(of: currency) else { return false }
                fractionPart += ch
                return true
            }
            if integerPart == "0" {
                if d == 0 { return false }
                integerPart = ch
                return true
            }
            guard integerPart.count < Self.maxIntegerDigits else { return false }
            integerPart += ch
            return true
        case .decimalSeparator:
            guard Self.decimals(of: currency) > 0, !hasSeparator else { return false }
            if integerPart.isEmpty { integerPart = "0" }
            hasSeparator = true
            return true
        case .backspace:
            if !fractionPart.isEmpty {
                fractionPart.removeLast()
            } else if hasSeparator {
                hasSeparator = false
            } else if !integerPart.isEmpty {
                integerPart.removeLast()
            } else {
                return false
            }
            return true
        case .clear:
            let wasEmpty = integerPart.isEmpty && !hasSeparator
            integerPart = ""
            hasSeparator = false
            fractionPart = ""
            return !wasEmpty
        }
    }

    /// Textul introdus de utilizator, ex. „12,5”; gol dacă nu s-a tastat nimic.
    public var text: String {
        hasSeparator ? integerPart + "," + fractionPart : integerPart
    }

    /// Text pentru afișare, cu separator de mii: „1.234,5”; gol → „0”.
    public var displayText: String {
        if integerPart.isEmpty { return "0" }
        var grouped = ""
        for (i, ch) in integerPart.enumerated() {
            if i > 0, (integerPart.count - i) % 3 == 0 { grouped.append(".") }
            grouped.append(ch)
        }
        return hasSeparator ? grouped + "," + fractionPart : grouped
    }

    /// Suma introdusă; `nil` dacă este 0 sau goală (sau depășește `Int64`).
    public var money: Money? {
        guard !integerPart.isEmpty else { return nil }
        let scale = currency.minorUnitScale
        guard let whole = Int64(integerPart) else { return nil }
        let (scaled, overflow) = whole.multipliedReportingOverflow(by: scale)
        guard !overflow else { return nil }
        var fraction: Int64 = 0
        if !fractionPart.isEmpty {
            let padded = fractionPart.padding(toLength: Self.decimals(of: currency), withPad: "0", startingAt: 0)
            fraction = Int64(padded) ?? 0
        }
        let (total, overflow2) = scaled.addingReportingOverflow(fraction)
        guard !overflow2, total > 0 else { return nil }
        return Money(minorUnits: total, currency: currency)
    }
}
