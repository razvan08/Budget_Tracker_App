import Foundation

/// O linie de produs de pe un bon fiscal.
public struct ReceiptLine: Sendable, Hashable {
    /// Numele produsului așa cum e tipărit (fără spații la capete).
    public var rawName: String
    /// Cantitatea (1 implicit; kg pentru produse la cântar).
    public var quantity: Decimal
    public var unit: Unit
    public var unitPrice: Money?
    /// Totalul liniei, după reducerile atribuite liniei.
    public var lineTotal: Money
    /// Reducerea atribuită liniei (valoare pozitivă), dacă există.
    public var discount: Money?
    /// Litera finală a cotei de TVA (A/B/C/D…), dacă există.
    public var vatCode: String?

    public enum Unit: Sendable, Hashable {
        case piece
        case kg
        case other(String)
    }

    public init(
        rawName: String,
        quantity: Decimal = 1,
        unit: Unit = .piece,
        unitPrice: Money? = nil,
        lineTotal: Money,
        discount: Money? = nil,
        vatCode: String? = nil
    ) {
        self.rawName = rawName
        self.quantity = quantity
        self.unit = unit
        self.unitPrice = unitPrice
        self.lineTotal = lineTotal
        self.discount = discount
        self.vatCode = vatCode
    }
}

/// Rezultatul parsării heuristice a textului OCR al unui bon.
public struct ParsedReceiptDraft: Sendable, Equatable {
    /// Prima linie de antet relevantă (fără CIF / adrese / „S.C.”; „SRL” rămâne).
    public var merchantName: String?
    public var date: Date?
    /// Valoarea de pe linia TOTAL (nu SUBTOTAL).
    public var total: Money?
    public var lines: [ReceiptLine]
    public var validation: ReceiptValidation

    public init(
        merchantName: String? = nil,
        date: Date? = nil,
        total: Money? = nil,
        lines: [ReceiptLine] = [],
        validation: ReceiptValidation = .noLines
    ) {
        self.merchantName = merchantName
        self.date = date
        self.total = total
        self.lines = lines
        self.validation = validation
    }
}

public enum ReceiptValidation: Sendable, Equatable {
    case ok
    /// Suma liniilor diferă de total cu mai mult decât toleranța.
    case mismatch(linesSum: Money, total: Money)
    case missingTotal
    case noLines
}

/// Parser heuristic (fallback fără model AI) pentru textul OCR al bonurilor fiscale românești.
///
/// Format tipic: rândul 1 `NUME PRODUS`, rândul 2 `1.000 BUC x 7.99 = 7.99 B`; acceptă și
/// formatul pe un singur rând (`NUME 7,99 B`). Doar `Foundation`, deterministic, fără locale de sistem.
public enum ReceiptLineParser {
    // MARK: - API public

    /// Parsează textul OCR. Nu aruncă niciodată; input gol sau gunoi duce la `.noLines`.
    /// - Parameters:
    ///   - calendar: calendarul (și fusul orar) folosit pentru construirea datei.
    ///   - currency: moneda implicită a sumelor fără simbol.
    public static func parse(_ ocrText: String, calendar: Calendar, currency: Currency = .ron) -> ParsedReceiptDraft {
        let rawLines = ocrText
            .split(whereSeparator: \.isNewline)
            .map { collapse(String($0)) }
            .filter { !$0.isEmpty && $0.count <= maxLineLength }

        var lines: [ReceiptLine] = []
        var total: Money?
        var pendingName: String?
        var seenTotal = false

        var index = 0
        while index < rawLines.count {
            defer { index += 1 }
            let line = rawLines[index]
            let norm = fold(line)

            if firstWord(norm) == "total" {
                pendingName = nil
                guard !letterWords(norm).contains("tva") else { continue }
                var amount = totalAmount(norm, currency: currency)
                if amount == nil, index + 1 < rawLines.count {
                    // Suma poate fi pe rândul următor, singură.
                    let next = rawLines[index + 1].split(separator: " ").map(String.init)
                    if next.count == 1, let t = numericToken(next[0]), let m = money(t.body, currency) {
                        amount = m
                        index += 1
                    }
                }
                if amount != nil || total != nil {
                    if total == nil { total = amount }
                    seenTotal = true
                }
                continue
            }
            if seenTotal { continue }

            if isIgnored(norm) || (lines.isEmpty && headerNoiseFirstWords.contains(firstWord(norm))) {
                pendingName = nil
                continue
            }

            let tokens = line.split(separator: " ").map(String.init)
            let amount = lastAmount(tokens)
            if isLabeledDiscount(norm) || amount?.negative == true {
                pendingName = nil
                if let amount, let discount = money(amount.body, currency), let last = lines.popLast() {
                    lines.append(applying(discount: discount, to: last))
                }
                continue
            }

            if var product = quantityLine(line, currency: currency) {
                if let name = pendingName {
                    product.rawName = name
                    lines.append(product)
                }
                pendingName = nil
                continue
            }

            if let single = singleLine(tokens, currency: currency) {
                lines.append(single)
                pendingName = nil
                continue
            }

            if line.contains(where: \.isLetter) {
                pendingName = line
            }
        }

        return ParsedReceiptDraft(
            merchantName: merchant(from: rawLines, currency: currency),
            date: parseDate(rawLines, calendar: calendar),
            total: total,
            lines: lines,
            validation: validate(lines: lines, total: total)
        )
    }

    /// Validare separată (UI-ul o reapelează după editare). `lineTotal` e deja net de reduceri.
    /// - Parameter toleranceMinor: toleranța în unități minore (5 = 0,05 lei).
    public static func validate(lines: [ReceiptLine], total: Money?, toleranceMinor: Int64 = 5) -> ReceiptValidation {
        guard !lines.isEmpty else { return .noLines }
        guard let total else { return .missingTotal }
        var sum: Int64 = 0
        for line in lines {
            let (value, overflow) = sum.addingReportingOverflow(line.lineTotal.minorUnits)
            sum = overflow ? (line.lineTotal.minorUnits > 0 ? Int64.max : Int64.min) : value
        }
        let (difference, overflow) = sum.subtractingReportingOverflow(total.minorUnits)
        if overflow || difference.magnitude > UInt64(max(0, toleranceMinor)) {
            return .mismatch(linesSum: Money(minorUnits: sum, currency: total.currency), total: total)
        }
        return .ok
    }

    // MARK: - Limite

    /// Liniile mai lungi sunt zgomot OCR și se ignoră înainte de orice regex.
    private static let maxLineLength = 120
    /// 1.000.000 lei, în unități minore (2 zecimale).
    private static let maxMinorUnits: Int64 = 100_000_000

    // MARK: - Text utilities

    private static func collapse(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Lowercase, fără diacritice (inclusiv ș/ț cu virgulă sau sedilă).
    private static func fold(_ s: String) -> String {
        var t = s.lowercased()
        for (from, to) in [("ă", "a"), ("â", "a"), ("î", "i"), ("ș", "s"), ("ş", "s"), ("ț", "t"), ("ţ", "t")] {
            t = t.replacingOccurrences(of: from, with: to)
        }
        return t.folding(options: .diacriticInsensitive, locale: nil)
    }

    private static func firstWord(_ norm: String) -> String {
        String(norm.prefix(while: \.isLetter))
    }

    private static func letterWords(_ norm: String) -> [String] {
        norm.split(whereSeparator: { !$0.isLetter }).map(String.init)
    }

    private static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Grupurile de captură ale primei potriviri (index 0 = potrivirea întreagă).
    private static func captures(_ regex: NSRegularExpression?, in text: String) -> [String?]? {
        guard let regex else { return nil }
        let full = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: full) else { return nil }
        return (0..<match.numberOfRanges).map { index in
            let range = match.range(at: index)
            guard range.location != NSNotFound, let r = Range(range, in: text) else { return nil }
            return String(text[r])
        }
    }

    // MARK: - Linii ignorate

    private static let ignoredFirstWords: Set<String> = [
        "tva", "subtotal", "numerar", "card", "rest", "cif", "cui", "casa", "casier",
        "plata", "bon", "nr", "multumim", "multumiri", "data", "ora", "tel", "telefon",
    ]

    private static func isIgnored(_ norm: String) -> Bool {
        if ignoredFirstWords.contains(firstWord(norm)) { return true }
        if letterWords(norm).contains(where: { $0 == "tva" || $0 == "subtotal" }) { return true }
        if norm.hasPrefix("sub total") || norm.hasPrefix("c.i.f") || norm.hasPrefix("c.u.i") { return true }
        if norm.contains("bon fiscal") { return true }
        if matches(#"^z\s*:"#, norm) { return true }
        // Totaluri pe cote TVA: „A 19.00% 1.28”, „19% 1,28”.
        if matches(#"^(?:[a-z]\s*[:=-]?\s*)?\d{1,9}(?:[.,]\d{1,4})?\s*%"#, norm) { return true }
        return false
    }

    private static func isLabeledDiscount(_ norm: String) -> Bool {
        ["reducere", "discount", "rabat"].contains(firstWord(norm))
    }

    // MARK: - Sume

    private struct NumericToken {
        var body: String
        var negative: Bool
        var isStrictAmount: Bool
    }

    /// Un token numeric (cu `O`/`o` în loc de `0`, minus în față sau la sfârșit).
    private static func numericToken(_ raw: String) -> NumericToken? {
        var s = Substring(raw)
        var negative = false
        if s.hasPrefix("-") { negative = true; s = s.dropFirst() }
        if s.hasSuffix("-") { negative = true; s = s.dropLast() }
        guard !s.isEmpty, s.count <= 12,
            s.allSatisfy({ "0123456789Oo.,".contains($0) }),
            s.contains(where: { $0.isASCII && $0.isNumber })
        else { return nil }
        let body = String(s).replacingOccurrences(of: "O", with: "0").replacingOccurrences(of: "o", with: "0")
        // Formă strictă pentru linii de produs: \d{1,7}[.,]\d{2}, fără separatori de mii.
        let chars = Array(body)
        let strict =
            (4...10).contains(chars.count)
            && (chars[chars.count - 3] == "." || chars[chars.count - 3] == ",")
            && chars.dropLast(3).allSatisfy({ $0.isASCII && $0.isNumber })
            && chars.suffix(2).allSatisfy({ $0.isASCII && $0.isNumber })
        return NumericToken(body: body, negative: negative, isStrictAmount: strict)
    }

    private static func money(_ body: String, _ currency: Currency) -> Money? {
        guard let parsed = AmountParser.parse(body, defaultCurrency: currency),
            parsed.minorUnits <= maxMinorUnits
        else { return nil }
        return parsed
    }

    /// Ultimul token cu două zecimale (ex. valoarea unei reduceri).
    private static func lastAmount(_ tokens: [String]) -> NumericToken? {
        for token in tokens.reversed() {
            if let t = numericToken(token), t.isStrictAmount { return t }
        }
        return nil
    }

    private static func totalAmount(_ norm: String, currency: Currency) -> Money? {
        let rest = norm.dropFirst("total".count).replacingOccurrences(of: ":", with: " ")
        for token in rest.split(separator: " ").reversed() {
            if let t = numericToken(String(token)) { return money(t.body, currency) }
        }
        return nil
    }

    private static func applying(discount: Money, to line: ReceiptLine) -> ReceiptLine {
        var result = line
        let existing = line.discount?.minorUnits ?? 0
        result.discount = Money(minorUnits: saturating(existing, plus: discount.minorUnits), currency: discount.currency)
        result.lineTotal = Money(
            minorUnits: saturating(line.lineTotal.minorUnits, plus: -discount.minorUnits),
            currency: line.lineTotal.currency)
        return result
    }

    private static func saturating(_ a: Int64, plus b: Int64) -> Int64 {
        let (value, overflow) = a.addingReportingOverflow(b)
        return overflow ? (b > 0 ? Int64.max : Int64.min) : value
    }

    // MARK: - Linii de produs

    private static let number = "[0-9Oo]{1,9}(?:[.,][0-9Oo]{1,3})?"
    private static let quantityPattern =
        "^(\(number))\\s*(?:(buc|bucati|kg|g|l|ml|pcs|set)\\.?)?\\s*[x*]\\s*(\(number))\\s*(?:lei|ron)?"
        + "(?:(?:\\s*=\\s*|\\s+)(\(number)))?\\s*(?:lei|ron)?\\s*([A-Za-z])?$"

    private static func compile(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static let quantityRegex = compile(quantityPattern)
    private static let dateYMDRegex = compile(#"(?<!\d)(\d{4})[./-](\d{1,2})[./-](\d{1,2})(?!\d)"#)
    private static let dateDMYRegex = compile(#"(?<!\d)(\d{1,2})[./-](\d{1,2})[./-](\d{4})(?!\d)"#)
    private static let dateDMYShortRegex = compile(#"(?<!\d)(\d{1,2})[./-](\d{1,2})[./-](\d{2})(?!\d)"#)
    private static let timeRegex = compile(#"(?<!\d)(\d{1,2}):(\d{2})(?::(\d{2}))?(?!\d)"#)

    /// `1.000 BUC x 7.99 = 7.99 B` → linie (fără nume; îl completează apelantul).
    private static func quantityLine(_ line: String, currency: Currency) -> ReceiptLine? {
        let text = line.replacingOccurrences(of: "×", with: "x")
        guard let c = captures(quantityRegex, in: text), c.count == 6,
            let qtyRaw = c[1].flatMap(numericToken), let priceRaw = c[3].flatMap(numericToken),
            let quantity = Decimal(string: qtyRaw.body.replacingOccurrences(of: ",", with: ".")),
            let price = money(priceRaw.body, currency)
        else { return nil }

        let unit: ReceiptLine.Unit
        let unitText = c[2]?.lowercased() ?? ""
        switch unitText {
        case "kg": unit = .kg
        case "": unit = isWhole(quantity) ? .piece : .kg
        case "buc", "bucati", "pcs", "set": unit = .piece
        default: unit = .other(unitText.uppercased())
        }
        let printedTotal = c[4].flatMap(numericToken).flatMap { money($0.body, currency) }
        let computed = quantity * price.decimal
        guard printedTotal != nil || computed <= 1_000_000 else { return nil }
        let lineTotal = printedTotal ?? Money(decimal: computed, currency: currency)
        return ReceiptLine(
            rawName: "", quantity: quantity, unit: unit, unitPrice: price,
            lineTotal: lineTotal, discount: nil, vatCode: c[5]?.uppercased())
    }

    /// `NUME PRODUS 7,99 B` pe un singur rând.
    private static func singleLine(_ tokens: [String], currency: Currency) -> ReceiptLine? {
        var end = tokens.count
        var vat: String?
        if let last = tokens.last, last.count == 1, last.first!.isASCII, last.first!.isLetter, tokens.count >= 3 {
            vat = last.uppercased()
            end -= 1
        }
        guard end >= 2, let amount = numericToken(tokens[end - 1]), amount.isStrictAmount,
            let price = money(amount.body, currency)
        else { return nil }
        let name = tokens[0..<(end - 1)].joined(separator: " ")
        guard name.filter(\.isLetter).count >= 2 else { return nil }
        return ReceiptLine(
            rawName: name, quantity: 1, unit: .piece, unitPrice: price,
            lineTotal: price, discount: nil, vatCode: vat)
    }

    private static func isWhole(_ value: Decimal) -> Bool {
        var source = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .plain)
        return rounded == value
    }

    // MARK: - Comerciant

    private static let headerNoiseFirstWords: Set<String> = [
        "str", "strada", "bd", "bulevardul", "calea", "aleea", "sos", "soseaua", "piata", "tel", "telefon",
        "fax", "adresa", "jud", "judet", "sector", "loc", "localitatea", "reg", "mun", "municipiul", "oras",
        "cod", "data", "ora", "email", "www",
    ]

    private static func merchant(from lines: [String], currency: Currency) -> String? {
        for line in lines.prefix(8) {
            let norm = fold(line)
            let tokens = line.split(separator: " ").map(String.init)
            if firstWord(norm) == "total" || quantityLine(line, currency: currency) != nil
                || singleLine(tokens, currency: currency) != nil
            {
                break
            }
            if isIgnored(norm) || headerNoiseFirstWords.contains(firstWord(norm)) { continue }
            if matches(#"\d{1,4}[./-]\d{1,2}[./-]\d{1,4}"#, norm) { continue }

            var kept = tokens
            if let cut = tokens.firstIndex(where: { isCIFToken(fold($0)) }) { kept = Array(tokens[..<cut]) }
            var name = kept.joined(separator: " ")
            name = name.replacingOccurrences(
                of: #"^(?:s\s*\.\s*c\s*\.\s*|sc\s+)"#, with: "", options: [.regularExpression, .caseInsensitive])
            name = name.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-"))
            if name.filter(\.isLetter).count >= 2 { return name }
        }
        return nil
    }

    private static func isCIFToken(_ token: String) -> Bool {
        ["cif", "cui", "c.i.f", "c.i.f.", "c.u.i", "c.u.i."].contains(token) || matches(#"^ro\d{4,}$"#, token)
    }

    // MARK: - Data

    private static func parseDate(_ lines: [String], calendar: Calendar) -> Date? {
        for line in lines {
            var parts: (y: Int, m: Int, d: Int)?
            if let c = captures(dateYMDRegex, in: line),
                let y = c[1].flatMap({ Int($0) }), let m = c[2].flatMap({ Int($0) }), let d = c[3].flatMap({ Int($0) })
            {
                parts = (y, m, d)
            } else if let c = captures(dateDMYRegex, in: line),
                let d = c[1].flatMap({ Int($0) }), let m = c[2].flatMap({ Int($0) }), let y = c[3].flatMap({ Int($0) })
            {
                parts = (y, m, d)
            } else if let c = captures(dateDMYShortRegex, in: line),
                let d = c[1].flatMap({ Int($0) }), let m = c[2].flatMap({ Int($0) }), let y = c[3].flatMap({ Int($0) })
            {
                parts = (y + 2000, m, d)
            }
            guard let parts, (1...12).contains(parts.m), (1...31).contains(parts.d), (1990...2100).contains(parts.y)
            else { continue }

            var components = DateComponents(year: parts.y, month: parts.m, day: parts.d)
            if let t = captures(timeRegex, in: line),
                let h = t[1].flatMap({ Int($0) }), let mi = t[2].flatMap({ Int($0) }), h < 24, mi < 60
            {
                let s = t[3].flatMap { Int($0) } ?? 0
                if s < 60 {
                    components.hour = h
                    components.minute = mi
                    components.second = s
                }
            }
            guard let date = calendar.date(from: components) else { continue }
            // Respinge date inexistente (ex. 31.02) care calendarul le-ar „rula” în luna următoare.
            let check = calendar.dateComponents([.year, .month, .day], from: date)
            if check.year == parts.y, check.month == parts.m, check.day == parts.d { return date }
        }
        return nil
    }
}
