import Foundation

/// Un produs de pe bon, normalizat: nume generic, variantă (marcă, cantitate, procente) și cheie de deduplicare.
public struct NormalizedProduct: Sendable, Hashable {
    /// Nume generic, capitalizat ca titlu (ex. „Lapte”).
    public var canonicalName: String
    /// Restul informației (ex. „Brand A 1,5% 1L”); `nil` dacă nu rămâne nimic.
    public var variant: String?
    /// Cheie de deduplicare: canonical + variant, lowercase, fără diacritice, spații simple.
    public var key: String

    public init(canonicalName: String, variant: String? = nil, key: String) {
        self.canonicalName = canonicalName
        self.variant = variant
        self.key = key
    }
}

/// Normalizarea numelor de produse tipărite pe bonuri („LAPTE BRAND A 1.5% 1L” → Lapte + „Brand A 1,5% 1L”).
public enum ProductNormalizer {
    /// Termen generic: nume afișat, forme complete (secvențe de tokeni, fără diacritice, lowercase) și abrevieri.
    private struct Term {
        let display: String
        let full: [[String]]
        /// Abreviere acceptată ca prim token, urmată de punct SAU dacă următorul token nu e cuvânt din dicționar.
        var lenient: [String] = []
        /// Abreviere ambiguă: acceptată doar ca prim token urmat de punct (`DET.`, `CAS.`).
        var dotOnly: [String] = []
    }

    /// Dicționar intern, extensibil. Abrevierile de 2 litere sunt excluse intenționat (prea ambigue).
    private static let terms: [Term] = [
        Term(display: "Lapte", full: [["lapte"]], lenient: ["lap", "lapt"]),
        Term(display: "Pâine", full: [["paine"]], dotOnly: ["pain"]),
        Term(display: "Iaurt", full: [["iaurt"]], lenient: ["iau", "iaur"]),
        Term(display: "Brânză", full: [["branza"]], dotOnly: ["bran"]),
        Term(display: "Ouă", full: [["oua"]]),
        Term(display: "Apă", full: [["apa"]]),
        Term(display: "Cafea", full: [["cafea"]], dotOnly: ["caf"]),
        Term(display: "Zahăr", full: [["zahar"]], dotOnly: ["zah"]),
        Term(display: "Făină", full: [["faina"]], dotOnly: ["fain"]),
        Term(display: "Ulei", full: [["ulei"]]),
        Term(display: "Unt", full: [["unt"]]),
        Term(display: "Smântână", full: [["smantana"], ["smant"]], dotOnly: ["smnt"]),
        Term(display: "Cașcaval", full: [["cascaval"]], dotOnly: ["casc", "cas"]),
        Term(display: "Suc", full: [["suc"]]),
        Term(display: "Bere", full: [["bere"]]),
        Term(display: "Vin", full: [["vin"]]),
        Term(display: "Banane", full: [["banane"], ["banana"]]),
        Term(display: "Mere", full: [["mere"]]),
        Term(display: "Roșii", full: [["rosii"], ["rosie"]]),
        Term(display: "Cartofi", full: [["cartofi"], ["cartof"]], dotOnly: ["cart"]),
        Term(display: "Ceapă", full: [["ceapa"]]),
        Term(display: "Pui", full: [["pui"]]),
        Term(display: "Porc", full: [["porc"]]),
        Term(display: "Vită", full: [["vita"]], dotOnly: ["vit"]),
        Term(display: "Șampon", full: [["sampon"]], dotOnly: ["samp"]),
        Term(display: "Detergent", full: [["detergent"], ["deterg"]], dotOnly: ["det"]),
        Term(display: "Hârtie igienică", full: [["hartie", "igienica"], ["hartie", "igien"]]),
        Term(display: "Șuncă", full: [["sunca"]]),
        Term(display: "Salam", full: [["salam"]]),
        Term(display: "Ciocolată", full: [["ciocolata"]], dotOnly: ["cioc"]),
        Term(display: "Orez", full: [["orez"]]),
        Term(display: "Sare", full: [["sare"]]),
        Term(display: "Morcovi", full: [["morcovi"], ["morcov"]]),
        Term(display: "Castraveți", full: [["castraveti"], ["castravete"]]),
        Term(display: "Portocale", full: [["portocale"]]),
    ]

    private static let unitDisplay: [String: String] = [
        "kg": "KG", "g": "G", "gr": "G", "ml": "ML", "cl": "CL", "l": "L", "lt": "L",
        "buc": "BUC", "bucati": "BUC",
    ]

    /// Cantități/procente: 1) multipack `6x0.5l`, 2) cantitate `500g`, 3) procent `1.5%`.
    private static let pattern =
        #"(?<![a-z0-9.,])(?:(\d+)\s*x\s*(\d+(?:[.,]\d+)?)\s*(kg|gr|g|ml|cl|lt|l)|(\d+(?:[.,]\d+)?)\s*(kg|gr|g|ml|cl|lt|l|bucati|buc)|(\d+(?:[.,]\d+)?)\s*%)(?![a-z0-9])"#

    /// Versiunea formatului cheii. Cheia NU se persistă: se recalculează din `canonicalName` + `variant`
    /// (sau din textul brut al liniei, la reprocesare). Dacă formatul cheii se schimbă, versiunea crește.
    public static let keyVersion = 1

    private struct Token {
        let text: String
        let dotAfter: Bool
    }

    /// Normalizează un nume brut de produs.
    ///
    /// `key`: nume canonic + tokeni de variantă sortați și deduplicați; volumul în ML, masa în G
    /// (deci 1L = 1000ML, 500G = 0,5KG), fără zerouri inutile.
    public static func normalize(_ rawName: String) -> NormalizedProduct {
        let lowered = rawName.lowercased()
        var percents: [String] = []
        var quantities: [String] = []
        var quantityKeys: [String] = []
        var remaining = ""

        if let regex = try? NSRegularExpression(pattern: pattern) {
            let full = NSRange(lowered.startIndex..., in: lowered)
            var cursor = lowered.startIndex
            for match in regex.matches(in: lowered, range: full) {
                guard let whole = Range(match.range, in: lowered) else { continue }
                remaining += lowered[cursor..<whole.lowerBound] + " "
                cursor = whole.upperBound
                func group(_ i: Int) -> String? {
                    guard let r = Range(match.range(at: i), in: lowered) else { return nil }
                    return String(lowered[r])
                }
                if let count = group(1), let size = group(2), let unit = group(3) {
                    quantities.append("\(count)x\(formatNumber(size))\(unitDisplay[unit] ?? unit.uppercased())")
                    quantityKeys.append("\(count)x\(canonicalQuantity(size, unit))")
                } else if let size = group(4), let unit = group(5) {
                    quantities.append("\(formatNumber(size))\(unitDisplay[unit] ?? unit.uppercased())")
                    quantityKeys.append(canonicalQuantity(size, unit))
                } else if let value = group(6) {
                    percents.append("\(formatNumber(value))%")
                }
            }
            remaining += lowered[cursor...]
        } else {
            remaining = lowered
        }

        let tokens = tokenize(remaining)
        var canonical = "Produs"
        var rest = tokens
        if let found = matchTerm(tokens) {
            canonical = found.display
            rest.removeSubrange(found.start..<(found.start + found.length))
        } else if let first = tokens.first {
            canonical = titleCase(first.text)
            rest.removeFirst()
        }

        let words = rest.map { titleCase($0.text) }
        let parts = words + percents + quantities
        let variant = parts.isEmpty ? nil : parts.joined(separator: " ")
        let keyTokens = Set(words.map(fold) + percents + quantityKeys).sorted()
        let key = ([fold(canonical)] + keyTokens).joined(separator: " ")
        return NormalizedProduct(canonicalName: canonical, variant: variant, key: key)
    }

    /// Potrivire cu produse existente: întâi după `key`, apoi același `canonicalName`
    /// cu similaritate Jaccard de token-uri din cheie ≥ 0,8 (cea mai mare; la egalitate, cheia mai mică).
    public static func match(_ product: NormalizedProduct, in existing: [NormalizedProduct]) -> NormalizedProduct? {
        if let exact = existing.first(where: { $0.key == product.key }) { return exact }
        let canonical = fold(product.canonicalName)
        let tokens = Set(similarityTokens(product))
        guard !tokens.isEmpty else { return nil }
        var best: (product: NormalizedProduct, score: Double)?
        for candidate in existing where fold(candidate.canonicalName) == canonical {
            let other = Set(similarityTokens(candidate))
            guard !other.isEmpty else { continue }
            let score = Double(tokens.intersection(other).count) / Double(tokens.union(other).count)
            guard score >= 0.8 else { continue }
            if let current = best {
                if score > current.score || (score == current.score && candidate.key < current.product.key) {
                    best = (candidate, score)
                }
            } else {
                best = (candidate, score)
            }
        }
        return best?.product
    }

    // MARK: - Helperi

    /// Tokenii cheii fără prefixul canonic (cantitățile sunt deja canonicalizate).
    private static func similarityTokens(_ product: NormalizedProduct) -> [String] {
        let prefix = fold(product.canonicalName)
        if product.key == prefix { return [] }
        if product.key.hasPrefix(prefix + " ") {
            return product.key.dropFirst(prefix.count + 1).split(separator: " ").map(String.init)
        }
        return fold(product.variant ?? "").split(separator: " ").map(String.init)
    }

    private static func tokenize(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var current = ""
        for ch in text {
            if ch.isLetter || ch.isNumber {
                current.append(ch)
            } else if !current.isEmpty {
                tokens.append(Token(text: current, dotAfter: ch == "."))
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(Token(text: current, dotAfter: false)) }
        return tokens
    }

    private static func isDictionaryWord(_ folded: String) -> Bool {
        terms.contains { term in term.full.contains { $0.first == folded } }
    }

    /// Primul termen din dicționar printre primii 3 tokeni; abrevierile doar pe prima poziție.
    private static func matchTerm(_ tokens: [Token]) -> (display: String, start: Int, length: Int)? {
        let folded = tokens.map { fold($0.text) }
        for start in 0..<min(3, tokens.count) {
            var best: (String, Int)?
            for term in terms {
                for form in term.full
                where start + form.count <= folded.count && Array(folded[start..<(start + form.count)]) == form {
                    if best == nil || form.count > best!.1 { best = (term.display, form.count) }
                }
                guard start == 0, best == nil else { continue }
                let word = folded[0]
                let nextIsWord = folded.count > 1 && isDictionaryWord(folded[1])
                if term.dotOnly.contains(word) && tokens[0].dotAfter {
                    best = (term.display, 1)
                } else if term.lenient.contains(word) && (tokens[0].dotAfter || !nextIsWord) {
                    best = (term.display, 1)
                }
            }
            if let best { return (best.0, start, best.1) }
        }
        return nil
    }

    /// Cantitate canonică pentru cheie: volum în ml, masă în g, fără zerouri inutile („1l” → „1000ml”).
    private static func canonicalQuantity(_ size: String, _ unit: String) -> String {
        let value = Decimal(string: size.replacingOccurrences(of: ",", with: ".")) ?? 0
        let (scaled, suffix): (Decimal, String)
        switch unit {
        case "kg": (scaled, suffix) = (value * 1000, "g")
        case "g", "gr": (scaled, suffix) = (value, "g")
        case "l", "lt": (scaled, suffix) = (value * 1000, "ml")
        case "cl": (scaled, suffix) = (value * 10, "ml")
        case "ml": (scaled, suffix) = (value, "ml")
        default: (scaled, suffix) = (value, "buc")
        }
        return "\(scaled)".replacingOccurrences(of: ".", with: ",") + suffix
    }

    /// „1.50” → „1,5”, „2.0” → „2”, „500” → „500”.
    private static func formatNumber(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: ".", with: ",")
        if text.contains(",") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(",") { text.removeLast() }
        }
        return text
    }

    private static func titleCase(_ word: String) -> String {
        word.prefix(1).uppercased() + word.dropFirst().lowercased()
    }

    private static func fold(_ text: String) -> String {
        var result = text.lowercased()
        for (from, to) in [("ă", "a"), ("â", "a"), ("î", "i"), ("ș", "s"), ("ş", "s"), ("ț", "t"), ("ţ", "t")] {
            result = result.replacingOccurrences(of: from, with: to)
        }
        result = result.folding(options: .diacriticInsensitive, locale: nil)
        return result.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
