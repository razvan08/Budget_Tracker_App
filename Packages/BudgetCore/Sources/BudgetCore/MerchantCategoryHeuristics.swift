import Foundation

/// Sugestie de categorie pentru un comerciant necunoscut.
public struct CategorySuggestion: Sendable, Equatable {
    public var categoryID: UUID
    /// Încredere în intervalul 0...1 (nu sumă de bani).
    public var confidence: Double
    public var source: Source

    public enum Source: Sendable, Equatable {
        /// Dicționar de cuvinte-cheie (fallback fără Apple Intelligence).
        case heuristic
        /// Răspuns al modelului on-device (Foundation Models).
        case model
    }

    public init(categoryID: UUID, confidence: Double, source: Source) {
        self.categoryID = categoryID
        self.confidence = confidence
        self.source = source
    }
}

/// Fallback pe cuvinte-cheie pentru categorisirea comercianților, folosit când Foundation Models lipsește.
public enum MerchantCategoryHeuristics {
    /// Încredere pentru branduri cunoscute.
    public static let brandConfidence = 0.9
    /// Încredere pentru branduri scurte/ambigue („dm”, „metro”, „bolt”, „orange” …).
    public static let ambiguousBrandConfidence = 0.85
    /// Încredere pentru cuvinte generice („farmacia”, „hotel”).
    public static let genericConfidence = 0.6

    // Id-uri ale subcategoriilor din `CategorySeed` (stabile, nu se schimbă niciodată).
    private static func seed(_ suffix: String) -> UUID {
        guard let u = UUID(uuidString: "C0A7E600-0000-4000-8000-000000" + suffix) else {
            preconditionFailure("UUID seed invalid: \(suffix)")
        }
        return u
    }
    private static let supermarket = seed("000101"), restaurant = seed("000201"), cafenea = seed("000202")
    private static let livrare = seed("000203"), fastFood = seed("000204"), combustibil = seed("000301")
    private static let transportPublic = seed("000302"), taxi = seed("000303"), parcare = seed("000304")
    private static let farmacie = seed("000501"), electronice = seed("000602"), haine = seed("000601")
    private static let casa = seed("000603"), cosmetice = seed("000604"), abonamente = seed("000701")
    private static let cinema = seed("000702"), cazare = seed("000801"), bilete = seed("000802")
    private static let telefon = seed("000407"), internetTv = seed("000406"), carti = seed("000902")
    private static let animale = seed("001100")

    private struct Rule: Sendable {
        let tokens: [String]
        let category: UUID
        let isBrand: Bool
        let confidence: Double
    }

    private static let ambiguousBrands: Set<String> = [
        "dm", "mol", "stb", "cfr", "metro", "bolt", "hbo", "digi", "orange", "profi", "penny",
    ]

    private static func brands(_ category: UUID, _ names: [String]) -> [Rule] {
        names.map { Rule(tokens: $0.split(separator: " ").map(String.init), category: category, isBrand: true,
                 confidence: ambiguousBrands.contains($0) ? ambiguousBrandConfidence : brandConfidence) }
    }
    private static func generics(_ category: UUID, _ names: [String]) -> [Rule] {
        names.map { Rule(tokens: $0.split(separator: " ").map(String.init), category: category, isBrand: false, confidence: genericConfidence) }
    }

    private static let rules: [Rule] = [
        brands(supermarket, ["lidl", "kaufland", "carrefour", "mega image", "auchan", "profi", "penny", "selgros", "metro"]),
        brands(cafenea, ["starbucks", "5 to go", "tucano"]),
        brands(fastFood, ["mcdonalds", "kfc", "burger king", "subway"]),
        brands(livrare, ["glovo", "tazz", "bolt food", "foodpanda"]),
        brands(taxi, ["uber", "bolt", "free now", "freenow"]),
        brands(combustibil, ["petrom", "omv", "rompetrol", "lukoil", "mol", "socar"]),
        brands(transportPublic, ["metrorex", "stb"]),
        brands(bilete, ["cfr", "wizz", "tarom", "blue air", "ryanair"]),
        brands(farmacie, ["catena", "dr max", "help net", "sensiblu"]),
        brands(electronice, ["emag", "altex", "flanco", "media galaxy"]),
        brands(casa, ["dedeman", "ikea", "leroy merlin", "hornbach", "brico"]),
        brands(cosmetice, ["dm", "douglas", "sephora", "notino"]),
        brands(abonamente, ["netflix", "spotify", "hbo", "disney", "youtube", "apple bill", "icloud"]),
        brands(cinema, ["cinema city", "happy cinema", "iabilet"]),
        brands(cazare, ["booking", "airbnb"]),
        brands(telefon, ["orange", "vodafone", "telekom", "digi"]),
        brands(carti, ["carturesti", "libris", "elefant"]),
        brands(animale, ["animax", "zooplus"]),
        generics(farmacie, ["farmacia", "farmacie"]),
        generics(combustibil, ["benzinarie", "benzinaria"]),
        generics(parcare, ["parcare", "parcarea"]),
        generics(restaurant, ["restaurant", "pizzeria", "pizza"]),
        generics(cafenea, ["cafe", "cafenea", "cafeneaua"]),
        generics(cazare, ["hotel", "pensiunea"]),
    ].flatMap { $0 }

    /// Sugestie pentru un nume de comerciant (brut sau canonic), pe baza cuvintelor-cheie; `nil` dacă nu e sigur.
    /// `amount` nu este folosit (nicio regulă clară bazată pe sumă).
    public static func suggest(merchant: String, amount: Money? = nil) -> CategorySuggestion? {
        let bounded = String(merchant.prefix(200))
        let normalizedTokens = tokens(MerchantNormalizer.normalize(bounded))
        let rawTokens = tokens(fold(bounded))
        guard !normalizedTokens.isEmpty || !rawTokens.isEmpty else { return nil }

        var best: (rule: Rule, score: Int)?
        for rule in rules {
            guard matches(rule, in: normalizedTokens) || matches(rule, in: rawTokens) else { continue }
            // Mai multe cuvinte potrivite și brand > generic.
            let score = rule.tokens.count * 10 + (rule.isBrand ? 5 : 0)
            if best == nil || score > best!.score { best = (rule, score) }
        }
        guard let found = best else { return nil }
        return CategorySuggestion(
            categoryID: found.rule.category,
            confidence: found.rule.confidence,
            source: .heuristic)
    }

    private static func fold(_ s: String) -> String {
        var t = s.lowercased()
        t.removeAll { $0 == "'" || $0 == "\u{2019}" || $0 == "\u{2018}" || $0 == "`" }
        for (a, b) in [("ă", "a"), ("â", "a"), ("î", "i"), ("ș", "s"), ("ş", "s"), ("ț", "t"), ("ţ", "t")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.folding(options: .diacriticInsensitive, locale: nil)
    }

    private static func tokens(_ s: String) -> [String] {
        s.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
    }

    /// Secvență consecutivă de tokeni; brandurile cer egalitate, cuvintele generice acceptă prefix.
    private static func matches(_ rule: Rule, in tokens: [String]) -> Bool {
        let n = rule.tokens.count
        guard n > 0, tokens.count >= n else { return false }
        for start in 0...(tokens.count - n) {
            var ok = true
            for k in 0..<n {
                let t = tokens[start + k], p = rule.tokens[k]
                if rule.isBrand ? (t != p) : !(t == p || t.hasPrefix(p)) { ok = false; break }
            }
            if ok { return true }
        }
        return false
    }
}

/// Catalogul de categorii permise pentru un model (validarea răspunsului AICategorizer).
public enum CategoryCatalog {
    public struct Entry: Sendable, Equatable {
        public var id: UUID
        public var name: String
        public var parentName: String?

        public init(id: UUID, name: String, parentName: String? = nil) {
            self.id = id
            self.name = name
            self.parentName = parentName
        }
    }

    /// Potrivire pe `name`, insensibilă la majuscule/diacritice/spații marginale; `nil` dacă nu există.
    public static func match(name: String, in entries: [Entry]) -> Entry? {
        let key = canon(name)
        guard !key.isEmpty else { return nil }
        return entries.first { canon($0.name) == key }
    }

    private static func canon(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }
}
