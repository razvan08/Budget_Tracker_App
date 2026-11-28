import Foundation

/// Normalizarea numelor brute de comercianți (Apple Pay / notificări) la o cheie canonică de potrivire.
public enum MerchantNormalizer {
    private static let processorPrefixes: Set<String> = ["sumup", "paypal", "sq", "zettle", "izettle", "payu", "pos"]
    private static let legalSuffixes: Set<String> = ["srl", "sa", "sc", "ltd", "gmbh"]
    /// Secvențe de tokenuri (după tokenizare) care sunt orașe; cele mai lungi primele.
    private static let citySuffixes: [[String]] = [
        ["cluj", "napoca"], ["bucuresti"], ["cluj"], ["iasi"], ["timisoara"], ["constanta"], ["brasov"],
    ]
    private static let legalSequences: [[String]] = [["s", "r", "l"], ["s", "a"], ["s", "c"]]

    /// Cheie canonică: lowercase, fără diacritice, prefixe de procesator, sufixe juridice, coduri, oraș final, domenii.
    public static func normalize(_ raw: String) -> String {
        var text = raw.lowercased()
        for (from, to) in [("ă", "a"), ("â", "a"), ("î", "i"), ("ș", "s"), ("ş", "s"), ("ț", "t"), ("ţ", "t")] {
            text = text.replacingOccurrences(of: from, with: to)
        }
        text = text.folding(options: .diacriticInsensitive, locale: nil)
        text = text.replacingOccurrences(
            of: #"\.(com|ro|net|eu|org)(?![a-z0-9])"#, with: "", options: .regularExpression)

        var tokens = text.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
        tokens.removeAll { $0.contains(where: \.isNumber) }
        tokens = removingSequences(legalSequences, from: tokens)
        if tokens.count > 1, let first = tokens.first, processorPrefixes.contains(first) { tokens.removeFirst() }
        let withoutLegal = tokens.filter { !legalSuffixes.contains($0) }
        if !withoutLegal.isEmpty { tokens = withoutLegal }
        for city in citySuffixes where tokens.count > city.count && Array(tokens.suffix(city.count)) == city {
            tokens.removeLast(city.count)
            break
        }
        return tokens.joined(separator: " ")
    }

    private static func removingSequences(_ seqs: [[String]], from tokens: [String]) -> [String] {
        var out: [String] = []
        var i = 0
        outer: while i < tokens.count {
            for seq in seqs where i + seq.count <= tokens.count && Array(tokens[i..<i + seq.count]) == seq {
                i += seq.count
                continue outer
            }
            out.append(tokens[i])
            i += 1
        }
        return out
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
