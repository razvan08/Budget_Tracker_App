import Foundation

/// Un comerciant cunoscut, cu statistici de utilizare, pentru sugestii la introducerea unei cheltuieli.
public struct MerchantCandidate: Sendable, Hashable {
    public var id: UUID
    public var name: String
    public var aliases: [String]
    public var useCount: Int
    public var lastUsed: Date?
    public var defaultCategoryID: UUID?

    public init(id: UUID = UUID(), name: String, aliases: [String] = [], useCount: Int = 0,
                lastUsed: Date? = nil, defaultCategoryID: UUID? = nil) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.useCount = useCount
        self.lastUsed = lastUsed
        self.defaultCategoryID = defaultCategoryID
    }
}

/// Sugestii deterministe de comercianți și categorii.
public enum MerchantSuggester {
    /// Timpul de înjumătățire aproximativ al recenței (zile).
    private static let decayDays = 30.0

    /// Scor frecvență × recență: `useCount` ponderat cu o decădere exponențială (~30 zile).
    static func score(_ c: MerchantCandidate, now: Date) -> Double {
        let recency: Double
        if let last = c.lastUsed {
            let days = max(0, now.timeIntervalSince(last) / 86_400)
            recency = exp(-days / decayDays)
        } else {
            recency = 0
        }
        return Double(max(0, c.useCount)) * (0.25 + 0.75 * recency)
    }

    /// Clasa potrivirii: 0 = prefix, 1 = început de cuvânt, 2 = conține; `nil` = nepotrivit.
    private static func matchClass(query: String, candidate: MerchantCandidate) -> Int? {
        var best: Int?
        for name in ([candidate.name] + candidate.aliases).map(MerchantNormalizer.normalize) where !name.isEmpty {
            let cls: Int
            if name.hasPrefix(query) {
                cls = 0
            } else if name.split(separator: " ").contains(where: { $0.hasPrefix(query) }) {
                cls = 1
            } else if name.contains(query) {
                cls = 2
            } else {
                continue
            }
            best = min(best ?? cls, cls)
        }
        return best
    }

    /// Sugerează până la `limit` comercianți. Interogare goală → cei mai frecvenți/recenți;
    /// altfel doar potriviri (prefix > început de cuvânt > conține), apoi scor, apoi alfabetic.
    public static func suggest(query: String, candidates: [MerchantCandidate], now: Date, limit: Int = 5) -> [MerchantCandidate] {
        guard limit > 0 else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let q = MerchantNormalizer.normalize(trimmed)

        func ordered(_ items: [(MerchantCandidate, Int)]) -> [MerchantCandidate] {
            let scored = items.map { (c: $0.0, cls: $0.1, score: score($0.0, now: now),
                                      key: MerchantNormalizer.normalize($0.0.name)) }
            return scored.sorted { a, b in
                if a.cls != b.cls { return a.cls < b.cls }
                if a.score != b.score { return a.score > b.score }
                if a.key != b.key { return a.key < b.key }
                if a.c.name != b.c.name { return a.c.name < b.c.name }
                return a.c.id.uuidString < b.c.id.uuidString
            }.prefix(limit).map(\.c)
        }

        if trimmed.isEmpty { return ordered(candidates.map { ($0, 0) }) }
        guard !q.isEmpty else { return [] }
        return ordered(candidates.compactMap { c in matchClass(query: q, candidate: c).map { (c, $0) } })
    }

    /// Categoria sugerată: întâi cea implicită a comerciantului, apoi regulile de categorisire.
    public static func suggestCategory(merchantName: String, candidate: MerchantCandidate?,
                                       rules: RulesEngine, amount: Money?) -> UUID? {
        if let id = candidate?.defaultCategoryID { return id }
        return rules.categorize(merchant: merchantName, amount: amount)?.categoryID
    }
}
