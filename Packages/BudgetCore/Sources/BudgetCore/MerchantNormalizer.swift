import Foundation

/// Normalizarea numelor brute de comercianți (Apple Pay / notificări) la o cheie canonică de potrivire.
public enum MerchantNormalizer {
    private static let processorPrefixes: Set<String> = ["sumup", "paypal", "sq", "zettle", "izettle", "payu", "pos"]
    /// Tokeni juridici neambigui, eliminați oriunde (dacă rămâne cel puțin un alt token).
    private static let legalTokens: Set<String> = ["srl", "ltd", "gmbh"]
    /// Secvențe juridice eliminate doar la finalul numelui (`S.A.`, `S.C.`, `SA`, `SC`, `S.R.L.`).
    private static let trailingLegalSequences: [[String]] = [["s", "r", "l"], ["s", "a"], ["s", "c"], ["sa"], ["sc"]]
    /// `SC` / `S.C.` la începutul numelui (ex. „SC Exemplu SRL”).
    private static let leadingLegalSequences: [[String]] = [["s", "c"], ["sc"]]
    /// Secvențe de tokenuri (după tokenizare) care sunt orașe; cele mai lungi primele.
    private static let citySuffixes: [[String]] = [
        ["cluj", "napoca"], ["bucuresti"], ["cluj"], ["iasi"], ["timisoara"], ["constanta"], ["brasov"],
    ]
    private static let apostrophes: Set<Character> = ["'", "\u{2019}", "\u{2018}", "`"]

    /// Cheie canonică: lowercase, fără diacritice și apostrofuri („McDonald's” → „mcdonalds”),
    /// fără prefixe de procesator, sufixe juridice finale, coduri numerice, oraș final, domenii.
    /// Dacă toți tokenii conțin cifre („3M”, „O2”), aceștia sunt păstrați.
    public static func normalize(_ raw: String) -> String {
        var text = raw.lowercased()
        text.removeAll { apostrophes.contains($0) }
        // Cale rapidă: textul ASCII nu are diacritice de înlocuit/pliat, iar domeniile cer un punct.
        if !text.utf8.allSatisfy({ $0 < 0x80 }) {
            for (from, to) in [("ă", "a"), ("â", "a"), ("î", "i"), ("ș", "s"), ("ş", "s"), ("ț", "t"), ("ţ", "t")] {
                text = text.replacingOccurrences(of: from, with: to)
            }
            text = text.folding(options: .diacriticInsensitive, locale: nil)
        }
        if text.utf8.contains(UInt8(ascii: ".")) {
            text = text.replacingOccurrences(
                of: #"\.(com|ro|net|eu|org)(?![a-z0-9])"#, with: "", options: .regularExpression)
        }

        let all = text.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
        let withoutDigits = all.filter { !$0.contains(where: \.isNumber) }
        var tokens = withoutDigits.isEmpty ? all : withoutDigits
        if tokens.count > 1, let first = tokens.first, processorPrefixes.contains(first) { tokens.removeFirst() }
        let withoutLegal = tokens.filter { !legalTokens.contains($0) }
        if !withoutLegal.isEmpty { tokens = withoutLegal }
        for seq in leadingLegalSequences where tokens.count > seq.count && Array(tokens.prefix(seq.count)) == seq {
            tokens.removeFirst(seq.count)
            break
        }
        var changed = true
        while changed {
            changed = false
            for city in citySuffixes where tokens.count > city.count && Array(tokens.suffix(city.count)) == city {
                tokens.removeLast(city.count)
                changed = true
                break
            }
            for seq in trailingLegalSequences where tokens.count > seq.count && Array(tokens.suffix(seq.count)) == seq {
                tokens.removeLast(seq.count)
                changed = true
                break
            }
        }
        return tokens.joined(separator: " ")
    }

    /// Nume afișabil (Title Case din cheia normalizată), ex. „Lidl Discount”.
    public static func displayName(_ raw: String) -> String {
        normalize(raw).split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// Cel mai lung match (exact, apoi prefix de cuvânt) al comerciantului în lista cunoscută; determinist.
    public static func match(_ raw: String, in known: [MerchantAlias]) -> MerchantAlias? {
        let key = normalize(raw)
        guard !key.isEmpty else { return nil }
        var best: (alias: MerchantAlias, rank: Int, length: Int)?
        for entry in known {
            for name in ([entry.canonicalName] + entry.aliases).map(normalize) where !name.isEmpty {
                let exact = key == name
                let rank = exact ? 1 : 0
                guard exact || key.hasPrefix(name + " ") else { continue }
                let candidate = (alias: entry, rank: rank, length: name.count)
                if let current = best {
                    let better = (rank, name.count) > (current.rank, current.length)
                        || ((rank, name.count) == (current.rank, current.length)
                            && candidate.alias.canonicalName < current.alias.canonicalName)
                    if better { best = candidate }
                } else {
                    best = candidate
                }
            }
        }
        return best?.alias
    }
}

/// Un comerciant cunoscut și variantele lui de scriere.
public struct MerchantAlias: Sendable, Hashable {
    public var canonicalName: String
    public var aliases: [String]

    public init(canonicalName: String, aliases: [String] = []) {
        self.canonicalName = canonicalName
        self.aliases = aliases
    }
}
