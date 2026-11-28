import Foundation

/// Regulă de categorisire pe baza numelui normalizat al comerciantului.
public struct CategorizationRule: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Hashable, Codable { case exact, contains, prefix, regex }

    public var id: UUID
    public var pattern: String
    public var kind: Kind
    public var categoryID: UUID
    public var priority: Int
    public var minAmount: Money?
    public var maxAmount: Money?

    public init(id: UUID = UUID(), pattern: String, kind: Kind, categoryID: UUID, priority: Int = 0,
                minAmount: Money? = nil, maxAmount: Money? = nil) {
        self.id = id
        self.pattern = pattern
        self.kind = kind
        self.categoryID = categoryID
        self.priority = priority
        self.minAmount = minAmount
        self.maxAmount = maxAmount
    }

    /// `true` dacă regula nu e regex, sau dacă pattern-ul regex e nevid și compilabil.
    /// O regulă regex invalidă nu se potrivește niciodată.
    public var isValidRegex: Bool {
        guard kind == .regex else { return true }
        guard !pattern.isEmpty else { return false }
        return (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])) != nil
    }

    fileprivate var specificity: Int {
        switch kind {
        case .exact: 3
        case .prefix: 2
        case .contains: 1
        case .regex: 0
        }
    }
}

/// Rezultatul potrivirii unei reguli.
public struct RuleMatch: Sendable, Hashable {
    public let rule: CategorizationRule
    public var categoryID: UUID { rule.categoryID }
}

/// Motor de reguli: prima potrivire în ordinea priority ↓, specificitate ↓, pattern mai lung, id.
///
/// Toate potrivirile rulează pe *cheia normalizată* a comerciantului (`MerchantNormalizer.normalize`:
/// lowercase, fără diacritice). Pattern-urile `.exact`/`.prefix`/`.contains` sunt normalizate la fel;
/// regex-ul NU e normalizat, ci se aplică (case-insensitive) pe cheia normalizată, deci trebuie scris
/// pentru text fără diacritice. `.prefix` și `.contains` lucrează pe subșir de caractere (intenționat,
/// nu pe limite de cuvânt). Regex-urile se precompilează în `init`.
public struct RulesEngine: Sendable {
    private struct Compiled: @unchecked Sendable {
        let rule: CategorizationRule
        let pattern: String
        /// Imuabil după construcție (`NSRegularExpression` e thread-safe la folosire).
        let regex: NSRegularExpression?
    }

    private let ordered: [Compiled]

    public init(rules: [CategorizationRule]) {
        let sorted = rules.sorted { a, b in
            if a.priority != b.priority { return a.priority > b.priority }
            if a.specificity != b.specificity { return a.specificity > b.specificity }
            if a.pattern.count != b.pattern.count { return a.pattern.count > b.pattern.count }
            return a.id.uuidString < b.id.uuidString
        }
        ordered = sorted.map { rule in
            if rule.kind == .regex {
                let regex = rule.pattern.isEmpty
                    ? nil : try? NSRegularExpression(pattern: rule.pattern, options: [.caseInsensitive])
                return Compiled(rule: rule, pattern: rule.pattern, regex: regex)
            }
            return Compiled(rule: rule, pattern: MerchantNormalizer.normalize(rule.pattern), regex: nil)
        }
    }

    public func categorize(merchant: String, amount: Money?) -> RuleMatch? {
        let key = MerchantNormalizer.normalize(merchant)
        return ordered.first { Self.matches($0, key: key, amount: amount) }.map { RuleMatch(rule: $0.rule) }
    }

    /// Regulă `.exact` cu priority 0, pentru învățare din corecții manuale.
    /// `nil` dacă cheia normalizată a comerciantului e goală.
    public static func learnedRule(merchant: String, categoryID: UUID, id: UUID = UUID()) -> CategorizationRule? {
        let key = MerchantNormalizer.normalize(merchant)
        guard !key.isEmpty else { return nil }
        return CategorizationRule(id: id, pattern: key, kind: .exact, categoryID: categoryID, priority: 0)
    }

    private static func matches(_ compiled: Compiled, key: String, amount: Money?) -> Bool {
        let rule = compiled.rule
        guard amountAllowed(rule, amount) else { return false }
        if rule.kind == .regex {
            guard let regex = compiled.regex else { return false }
            return regex.firstMatch(in: key, range: NSRange(key.startIndex..., in: key)) != nil
        }
        let pattern = compiled.pattern
        guard !pattern.isEmpty else { return false }
        switch rule.kind {
        case .exact: return key == pattern
        case .prefix: return key.hasPrefix(pattern)
        case .contains: return key.contains(pattern)
        case .regex: return false
        }
    }

    private static func amountAllowed(_ rule: CategorizationRule, _ amount: Money?) -> Bool {
        if rule.minAmount == nil && rule.maxAmount == nil { return true }
        guard let amount else { return false }
        if let min = rule.minAmount { guard min.currency == amount.currency, amount.minorUnits >= min.minorUnits else { return false } }
        if let max = rule.maxAmount { guard max.currency == amount.currency, amount.minorUnits <= max.minorUnits else { return false } }
        return true
    }
}
