import Foundation

/// Un articol extras de modelul AI; sumele rămân text, exact ca tipărite.
public struct ExtractedItem: Sendable, Equatable {
    public var rawName: String
    public var quantity: String?
    public var lineTotal: String

    public init(rawName: String, quantity: String?, lineTotal: String) {
        self.rawName = rawName
        self.quantity = quantity
        self.lineTotal = lineTotal
    }
}

/// Rezultatul modelului, independent de FoundationModels (sumele rămân text, exact ca tipărite).
public struct ExtractedReceipt: Sendable, Equatable {
    public var merchant: String
    /// Data ISO 8601 (`yyyy-MM-dd`), dacă modelul a găsit-o.
    public var date: String?
    public var total: String
    public var items: [ExtractedItem]

    public init(merchant: String, date: String?, total: String, items: [ExtractedItem]) {
        self.merchant = merchant
        self.date = date
        self.total = total
        self.items = items
    }
}

/// Conversia (pură, fără aritmetică de la model) a rezultatului AI în `ParsedReceiptDraft`.
public enum ReceiptModelMapping {
    /// Convertește extragerea modelului într-un draft validat.
    ///
    /// - Liniile ignorate (TVA, TOTAL, CARD, BON FISCAL…) și cele cu sumă ilizibilă sunt omise.
    /// - Sumele negative (`-2,00` sau `2,00-`) și liniile numite REDUCERE/DISCOUNT/RABAT reduc linia anterioară.
    ///   O reducere fără linie anterioară este ignorată (nu se inventează o linie); validarea
    ///   (`ReceiptLineParser.validate`) va semnala apoi diferența față de total.
    /// - O dată mai mare decât `now` + 1 zi (sau invalidă) devine `nil`.
    public static func draft(
        from extracted: ExtractedReceipt, calendar: Calendar, now: Date, currency: Currency = .ron
    ) -> ParsedReceiptDraft {
        var lines: [ReceiptLine] = []
        for item in extracted.items {
            let name = item.rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !isIgnoredName(name), let amount = signedAmount(item.lineTotal, currency) else {
                continue
            }
            if amount.negative || isDiscountName(name) {
                if let last = lines.popLast() {
                    lines.append(ReceiptLineParser.applying(discount: amount.money, to: last))
                }
                continue
            }
            let parsed = parseQuantityAndPrice(item.quantity, lineTotal: amount.money, currency)
            // „Q x P” consistent cu totalul confirmă cantitatea (ex. „3 BUC x 1,00” = 3,00): fără gardă.
            let quantity = parsed.unitPrice != nil
                ? parsed.quantity : plausibleQuantity(parsed.quantity, lineTotal: amount.money)
            // Prețul unitar extras din „Q x P” se păstrează doar dacă cantitatea a rămas cea citită.
            let unitPrice = quantity == parsed.quantity ? parsed.unitPrice : nil
            // Unitatea se decide după cantitatea FINALĂ (după gardă).
            let isWhole = ReceiptLineParser.isWhole(quantity)
            lines.append(
                ReceiptLine(
                    rawName: name, quantity: quantity, unit: isWhole ? .piece : .kg,
                    unitPrice: unitPrice, lineTotal: amount.money, discount: nil, vatCode: nil))
        }
        let total = signedAmount(extracted.total, currency)?.money
        let merchant = extracted.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedReceiptDraft(
            merchantName: merchant.isEmpty ? nil : merchant,
            date: extracted.date.flatMap { parseISODate($0, calendar: calendar, now: now) },
            total: total,
            lines: lines,
            validation: ReceiptLineParser.validate(lines: lines, total: total))
    }

    /// `true` dacă draftul modelului nu e încă de încredere (nepotrivire, fără total, fără linii).
    public static func needsReview(_ validation: ReceiptValidation) -> Bool {
        switch validation {
        case .mismatch, .missingTotal, .noLines: return true
        case .ok: return false
        }
    }

    /// Bucăți ≤ maxCharacters, tăiate DOAR înaintea unei linii care nu începe cu cifră
    /// (nu despart „NUME” de „1.000 BUC x …”). O linie lungă sau un bloc fără punct de tăiere rămâne întreg.
    public static func chunks(of text: String, maxCharacters: Int = 1800) -> [String] {
        var result: [String] = []
        var current: [String] = []
        var size = 0
        for line in text.split(whereSeparator: \.isNewline) {
            let piece = String(line)
            let startsWithDigit = piece.drop(while: \.isWhitespace).first?.isNumber ?? false
            if size + piece.count + 1 > maxCharacters, !current.isEmpty, !startsWithDigit {
                result.append(current.joined(separator: "\n"))
                current = []
                size = 0
            }
            current.append(piece)
            size += piece.count + 1
        }
        if !current.isEmpty { result.append(current.joined(separator: "\n")) }
        return result
    }

    /// Antetul/data din prima bucată cu valoare, totalul din ultima bucată care îl are, articolele concatenate.
    public static func merge(_ parts: [ExtractedReceipt]) -> ExtractedReceipt {
        func present(_ s: String) -> Bool { !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let merchant = parts.map(\.merchant).first(where: present) ?? ""
        let date = parts.compactMap(\.date).first(where: present)
        let total = parts.map(\.total).last(where: present) ?? ""
        return ExtractedReceipt(merchant: merchant, date: date, total: total, items: parts.flatMap(\.items))
    }

    // MARK: - Interne

    /// `AmountParser` păstrează valoarea absolută; semnul (minus în față sau „2,00-” la final) îl citim separat.
    static func signedAmount(_ text: String, _ currency: Currency) -> (money: Money, negative: Bool)? {
        var body = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        var negative = false
        if body.hasPrefix("-") { negative = true; body = body.dropFirst() }
        if body.hasSuffix("-") { negative = true; body = body.dropLast() }
        let cleaned = body.trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty, let money = ReceiptLineParser.money(cleaned, currency) else { return nil }
        return (money, negative)
    }

    /// Cantitatea din text: doar PRIMUL token numeric („1.000 BUC x 12,50” → 1, „0,452” → 0.452).
    /// Fără text sau fără număr valid (> 0, < 100000) → 1.
    static func parseQuantity(_ text: String?) -> Decimal {
        guard let text, let token = firstNumericToken(text) else { return 1 }
        return token.value > 0 && token.value < 100_000 ? token.value : 1
    }

    /// Cantitatea (primul token numeric) și, dacă textul are forma `Q [unitate] x P` și
    /// `Q × P` ≈ `lineTotal` (toleranță 2 bani), prețul unitar P; altfel P se ignoră.
    static func parseQuantityAndPrice(
        _ text: String?, lineTotal: Money, _ currency: Currency = .ron
    ) -> (quantity: Decimal, unitPrice: Money?) {
        let quantity = parseQuantity(text)
        guard let text, let first = firstNumericToken(text) else { return (quantity, nil) }
        let rest = text[first.end...]
        guard let marker = rest.firstIndex(where: { "xX×*".contains($0) }),
            let priceToken = firstNumericToken(String(rest[rest.index(after: marker)...])),
            let price = ReceiptLineParser.money(priceToken.text, currency)
        else { return (quantity, nil) }
        let expected = Decimal(price.minorUnits) * quantity
        let diff = expected - Decimal(lineTotal.minorUnits)
        return (quantity, (diff < 0 ? -diff : diff) <= 2 ? price : nil)
    }

    /// Gardă de plauzibilitate pentru cantitatea venită de la model; o resetează la 1 când:
    /// - (a) e egală numeric cu totalul liniei (modelul a pus prețul în câmpul cantitate) și ≠ 1;
    /// - (b) prețul unitar rezultat (`lineTotal / cantitate`) ar fi sub 0,05 lei (5 bani);
    /// - (c) e număr întreg > 99 (cod de produs / sumă citită ca cantitate; la cântar valorile
    ///   zecimale rămân, pentru că „0,452 kg” e legitim).
    public static func plausibleQuantity(_ quantity: Decimal, lineTotal: Money) -> Decimal {
        guard quantity > 0, quantity != 1 else { return 1 }
        let minor = Decimal(lineTotal.minorUnits)
        if minor / 100 == quantity { return 1 }
        if minor > 0, minor / quantity < 5 { return 1 }
        if ReceiptLineParser.isWhole(quantity), quantity > 99 { return 1 }
        return quantity
    }

    /// Primul număr din text (cifre cu separatori `.`/`,`) și poziția unde se termină.
    /// Un singur separator = zecimal („1.000” = 1, „0,452” = 0.452); doi diferiți = ultimul e zecimal;
    /// același separator repetat = separator de mii.
    private static func firstNumericToken(_ text: String)
        -> (value: Decimal, text: String, end: String.Index)?
    {
        guard let start = text.firstIndex(where: { $0.isASCII && $0.isNumber }) else { return nil }
        var end = start
        while end < text.endIndex, text[end].isASCII, text[end].isNumber || text[end] == "." || text[end] == "," {
            end = text.index(after: end)
        }
        var raw = String(text[start..<end])
        while let last = raw.last, last == "." || last == "," { raw.removeLast(); end = text.index(before: end) }
        var normalized = raw
        if let lastSep = raw.lastIndex(where: { $0 == "." || $0 == "," }) {
            let sep = raw[lastSep]
            let intPart = String(raw[..<lastSep].filter { $0 != "." && $0 != "," })
            let fraction = String(raw[raw.index(after: lastSep)...])
            let repeated = raw[..<lastSep].contains(sep)
            normalized = repeated ? String(raw.filter { $0 != "." && $0 != "," }) : intPart + "." + fraction
        }
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return (value, raw, end)
    }

    /// Data ISO (`yyyy-MM-dd`, ignoră ora); respinge date invalide și date mai mari decât `now` + 1 zi.
    static func parseISODate(_ text: String, calendar: Calendar, now: Date) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.prefix(10).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } })
        else { return nil }
        guard let date = ReceiptLineParser.parseDate([String(trimmed.prefix(10))], calendar: calendar) else {
            return nil
        }
        guard let limit = calendar.date(byAdding: .day, value: 1, to: now), date <= limit else { return nil }
        return date
    }

    /// Fraze complete care nu sunt produse. Se compară secvența de cuvinte de la începutul liniei
    /// (până la primul token cu cifre/simboluri), nu doar primul cuvânt: „BON BON 4,50” rămâne produs.
    private static let ignoredPhrases: Set<[String]> = [
        ["tva"], ["subtotal"], ["sub", "total"], ["total"], ["numerar"], ["card"], ["rest"],
        ["cif"], ["cui"], ["bon", "fiscal"], ["nr", "bon"], ["bon", "nr"],
    ]
    /// Fraze la care sunt permise și cuvinte în plus după ele („TVA B 19%”, „BON FISCAL NR 12”, „TOTAL TVA”).
    private static let ignoredPrefixPhrases: Set<[String]> = [
        ["tva"], ["subtotal"], ["sub", "total"], ["total"], ["bon", "fiscal"], ["cif"], ["cui"],
    ]

    static func isIgnoredName(_ name: String) -> Bool {
        let words = leadingWords(name)
        if ignoredPhrases.contains(words) { return true }
        return ignoredPrefixPhrases.contains { phrase in
            words.count >= phrase.count && Array(words.prefix(phrase.count)) == phrase
        }
    }

    /// Cuvintele (fără diacritice, litere mici) de la începutul liniei, până la primul token care nu e doar litere/puncte.
    private static func leadingWords(_ name: String) -> [String] {
        var words: [String] = []
        for token in ReceiptLineParser.fold(name).split(whereSeparator: \.isWhitespace) {
            let word = token.filter { $0 != "." }
            guard !word.isEmpty, word.allSatisfy(\.isLetter) else { break }
            words.append(String(word))
        }
        return words
    }

    static func isDiscountName(_ name: String) -> Bool {
        ["reducere", "discount", "rabat"].contains(ReceiptLineParser.firstWord(ReceiptLineParser.fold(name)))
    }
}
