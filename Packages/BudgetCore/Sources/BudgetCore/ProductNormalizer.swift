import Foundation

/// Un produs de pe bon, normalizat: nume generic, variantă (marcă, cantitate, procente) și cheie de deduplicare.
public struct NormalizedProduct: Sendable, Hashable {
    /// Nume generic, capitalizat ca titlu (ex. „Lapte”).
    public var canonicalName: String
    /// Restul informației (ex. „Zuzex 1,5% 1L”); `nil` dacă nu rămâne nimic.
    public var variant: String?
    /// Cheie de deduplicare: canonical + variant, lowercase, fără diacritice, spații simple.
    public var key: String

    public init(canonicalName: String, variant: String? = nil, key: String) {
        self.canonicalName = canonicalName
        self.variant = variant
        self.key = key
    }
}

/// Normalizarea numelor de produse tipărite pe bonuri („LAPTE ZUZEX 1.5% 1L” → Lapte + „Zuzex 1,5% 1L”).
public enum ProductNormalizer {
    /// Termen generic: nume afișat + secvențe de tokeni (fără diacritice, lowercase) care îl desemnează.
    private struct Term {
        let display: String
        let forms: [[String]]
    }

    /// Dicționar intern, extensibil: adaugă o intrare nouă pentru un termen generic nou.
    private static let terms: [Term] = [
        Term(display: "Lapte", forms: [["lapte"], ["lap"], ["lapt"]]),
        Term(display: "Pâine", forms: [["paine"], ["pain"]]),
        Term(display: "Iaurt", forms: [["iaurt"], ["iau"], ["iaur"]]),
        Term(display: "Brânză", forms: [["branza"], ["bran"], ["br"]]),
        Term(display: "Ouă", forms: [["oua"], ["ou"]]),
        Term(display: "Apă", forms: [["apa"]]),
        Term(display: "Cafea", forms: [["cafea"], ["caf"]]),
        Term(display: "Zahăr", forms: [["zahar"], ["zah"]]),
        Term(display: "Făină", forms: [["faina"], ["fain"]]),
        Term(display: "Ulei", forms: [["ulei"], ["ul"]]),
        Term(display: "Unt", forms: [["unt"]]),
        Term(display: "Smântână", forms: [["smantana"], ["smant"], ["smnt"]]),
        Term(display: "Cașcaval", forms: [["cascaval"], ["casc"], ["cas"]]),
        Term(display: "Suc", forms: [["suc"]]),
        Term(display: "Bere", forms: [["bere"]]),
        Term(display: "Vin", forms: [["vin"]]),
        Term(display: "Banane", forms: [["banane"], ["banana"]]),
        Term(display: "Mere", forms: [["mere"]]),
        Term(display: "Roșii", forms: [["rosii"], ["rosie"]]),
        Term(display: "Cartofi", forms: [["cartofi"], ["cartof"], ["cart"]]),
        Term(display: "Ceapă", forms: [["ceapa"]]),
        Term(display: "Pui", forms: [["pui"]]),
        Term(display: "Porc", forms: [["porc"]]),
        Term(display: "Vită", forms: [["vita"], ["vit"]]),
        Term(display: "Șampon", forms: [["sampon"], ["samp"]]),
        Term(display: "Detergent", forms: [["detergent"], ["deterg"], ["det"]]),
        Term(display: "Hârtie igienică", forms: [["hartie", "igienica"], ["hartie", "igien"], ["hartie", "ig"], ["h", "igienica"]]),
        Term(display: "Șuncă", forms: [["sunca"]]),
        Term(display: "Salam", forms: [["salam"]]),
        Term(display: "Ciocolată", forms: [["ciocolata"], ["cioc"]]),
        Term(display: "Orez", forms: [["orez"]]),
        Term(display: "Sare", forms: [["sare"]]),
        Term(display: "Morcovi", forms: [["morcovi"], ["morcov"]]),
        Term(display: "Castraveți", forms: [["castraveti"], ["castravete"]]),
        Term(display: "Portocale", forms: [["portocale"]]),
    ]

    private static let unitDisplay: [String: String] = [
        "kg": "KG", "g": "G", "gr": "G", "ml": "ML", "cl": "CL", "l": "L", "lt": "L",
        "buc": "BUC", "bucati": "BUC",
    ]

    /// Cantități/procente: 1) multipack `6x0.5l`, 2) cantitate `500g`, 3) procent `1.5%`.
    private static let pattern =
        #"(?<![a-z0-9.,])(?:(\d+)\s*x\s*(\d+(?:[.,]\d+)?)\s*(kg|gr|g|ml|cl|lt|l)|(\d+(?:[.,]\d+)?)\s*(kg|gr|g|ml|cl|lt|l|bucati|buc)|(\d+(?:[.,]\d+)?)\s*%)(?![a-z0-9])"#

    /// Normalizează un nume brut de produs.
    public static func normalize(_ rawName: String) -> NormalizedProduct {
        let lowered = rawName.lowercased()
        var percents: [String] = []
        var quantities: [String] = []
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
                } else if let size = group(4), let unit = group(5) {
                    quantities.append("\(formatNumber(size))\(unitDisplay[unit] ?? unit.uppercased())")
                } else if let value = group(6) {
                    percents.append("\(formatNumber(value))%")
                }
            }
            remaining += lowered[cursor...]
        } else {
            remaining = lowered
        }

        let tokens = remaining.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
        var canonical: String?
        var rest = tokens
        if let (display, length) = matchTerm(tokens) {
            canonical = display
            rest = Array(tokens.dropFirst(length))
        } else if let first = tokens.first {
            canonical = titleCase(first)
            rest = Array(tokens.dropFirst())
        }

        let parts = rest.map(titleCase) + percents + quantities
        let variant = parts.isEmpty ? nil : parts.joined(separator: " ")
        let name = canonical ?? titleCase(rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        return NormalizedProduct(canonicalName: name, variant: variant, key: makeKey(name, variant))
    }

    /// Potrivire cu produse existente: întâi după `key`, apoi același `canonicalName`
    /// cu similaritate Jaccard de token-uri pe `variant` ≥ 0,8 (cea mai mare; la egalitate, cheia mai mică).
    public static func match(_ product: NormalizedProduct, in existing: [NormalizedProduct]) -> NormalizedProduct? {
        if let exact = existing.first(where: { $0.key == product.key }) { return exact }
        let canonical = fold(product.canonicalName)
        let tokens = Set(variantTokens(product.variant))
        guard !tokens.isEmpty else { return nil }
        var best: (product: NormalizedProduct, score: Double)?
        for candidate in existing where fold(candidate.canonicalName) == canonical {
            let other = Set(variantTokens(candidate.variant))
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

    private static func variantTokens(_ variant: String?) -> [String] {
        guard let variant else { return [] }
        return fold(variant).split(separator: " ").map(String.init)
    }

    private static func matchTerm(_ tokens: [String]) -> (String, Int)? {
        let folded = tokens.map(fold)
        var best: (String, Int)?
        for term in terms {
            for form in term.forms where folded.count >= form.count && Array(folded.prefix(form.count)) == form {
                if best == nil || form.count > best!.1 { best = (term.display, form.count) }
            }
        }
        return best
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

    private static func makeKey(_ canonical: String, _ variant: String?) -> String {
        fold(variant.map { canonical + " " + $0 } ?? canonical)
    }
}
