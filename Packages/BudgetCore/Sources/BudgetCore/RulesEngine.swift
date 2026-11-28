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
public struct RulesEngine: Sendable {
    private let ordered: [CategorizationRule]

    public init(rules: [CategorizationRule]) {
        ordered = rules.sorted { a, b in
            if a.priority != b.priority { return a.priority > b.priority }
            if a.specificity != b.specificity { return a.specificity > b.specificity }
            if a.pattern.count != b.pattern.count { return a.pattern.count > b.pattern.count }
            return a.id.uuidString < b.id.uuidString
        }
    }

    public func categorize(merchant: String, amount: Money?) -> RuleMatch? {
        let key = MerchantNormalizer.normalize(merchant)
        return ordered.first { Self.matches($0, key: key, amount: amount) }.map(RuleMatch.init(rule:))
    }

    /// Regulă `.exact` cu priority 0, pentru învățare din corecții manuale.
    public static func learnedRule(merchant: String, categoryID: UUID, id: UUID = UUID()) -> CategorizationRule {
        CategorizationRule(id: id, pattern: MerchantNormalizer.normalize(merchant), kind: .exact,
                           categoryID: categoryID, priority: 0)
    }

    private static func matches(_ rule: CategorizationRule, key: String, amount: Money?) -> Bool {
        guard amountAllowed(rule, amount) else { return false }
        if rule.kind == .regex {
            guard !rule.pattern.isEmpty,
                  let regex = try? NSRegularExpression(pattern: rule.pattern, options: [.caseInsensitive])
            else { return false }
            return regex.firstMatch(in: key, range: NSRange(key.startIndex..., in: key)) != nil
        }
        let pattern = MerchantNormalizer.normalize(rule.pattern)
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
