import Foundation

/// Un comerciant cunoscut (din istoric / seed) cu variantele lui de scriere și categoria implicită.
public struct KnownMerchant: Sendable, Hashable {
    public var canonicalName: String
    public var aliases: [String]
    public var defaultCategoryID: UUID?

    public init(canonicalName: String, aliases: [String] = [], defaultCategoryID: UUID? = nil) {
        self.canonicalName = canonicalName
        self.aliases = aliases
        self.defaultCategoryID = defaultCategoryID
    }
}

/// Starea unei tranzacții capturate automat.
public enum CaptureStatus: String, Sendable, Hashable {
    /// Lipsește suma, comerciantul sau categoria: așteaptă confirmarea utilizatorului.
    case pending
    /// Complet determinată, poate fi salvată direct.
    case confirmed
}

/// De unde provine categoria aleasă.
public enum CategorySource: Sendable, Hashable {
    /// O regulă de categorisire (id-ul regulii).
    case rule(UUID)
    /// Categoria implicită a comerciantului cunoscut.
    case merchantDefault
    case none
}

/// Tranzacția rezultată din intrarea brută Shortcuts, gata de salvat.
public struct CapturedPayment: Sendable, Equatable {
    /// `nil` dacă suma nu s-a putut parsa, e ≤ 0 sau e negativă (rambursare).
    public var amount: Money?
    /// Textul brut al sumei, trimmed (mereu păstrat).
    public var rawAmountText: String
    public var rawMerchant: String?
    public var merchantName: String?
    public var merchantKey: String?
    public var isKnownMerchant: Bool
    public var cardLabel: String?
    public var categoryID: UUID?
    public var categorySource: CategorySource
    public var status: CaptureStatus
    public var date: Date

    public init(amount: Money?, rawAmountText: String, rawMerchant: String?, merchantName: String?,
                merchantKey: String?, isKnownMerchant: Bool, cardLabel: String?, categoryID: UUID?,
                categorySource: CategorySource, status: CaptureStatus, date: Date) {
        self.amount = amount
        self.rawAmountText = rawAmountText
        self.rawMerchant = rawMerchant
        self.merchantName = merchantName
        self.merchantKey = merchantKey
        self.isKnownMerchant = isKnownMerchant
        self.cardLabel = cardLabel
        self.categoryID = categoryID
        self.categorySource = categorySource
        self.status = status
        self.date = date
    }
}

public enum CaptureOutcome: Sendable, Equatable {
    case duplicate(of: UUID)
    case log(CapturedPayment)
}

/// Decizia pură pentru automatizarea Shortcuts „Transaction” (Apple Pay): dublură sau tranzacție de salvat.
public enum PaymentCapture {
    /// Numărul maxim de cifre acceptat într-o sumă (protecție la depășire `Int64`).
    private static let maxAmountDigits = 15

    /// Nu aruncă și nu crapă pe niciun input.
    ///
    /// Venitul/rambursarea (semn negativ) nu e suportat: suma devine `nil` și tranzacția `pending`.
    public static func evaluate(amountText: String, merchantText: String?, card: String?, now: Date,
                                knownMerchants: [KnownMerchant], rules: RulesEngine,
                                recent: [DedupCandidate], deduplicator: Deduplicator = Deduplicator(),
                                defaultCurrency: Currency = .ron) -> CaptureOutcome {
        let rawAmount = trimmed(amountText)
        let amount = parseAmount(rawAmount, defaultCurrency: defaultCurrency)

        // Comerciant
        let rawMerchant = nonEmpty(merchantText)
        var merchantName: String?
        var known: KnownMerchant?
        if let rawMerchant {
            let aliases = knownMerchants.map { MerchantAlias(canonicalName: $0.canonicalName, aliases: $0.aliases) }
            if let hit = MerchantNormalizer.match(rawMerchant, in: aliases),
               let index = aliases.firstIndex(of: hit) {
                known = knownMerchants[index]
                merchantName = nonEmpty(knownMerchants[index].canonicalName)
            }
            if merchantName == nil {
                merchantName = nonEmpty(MerchantNormalizer.displayName(rawMerchant))
            }
        }
        let merchantKey = merchantName.map(MerchantNormalizer.normalize).flatMap { $0.isEmpty ? nil : $0 }

        // Categorie: regulă > implicit comerciant > nimic
        var categoryID: UUID?
        var source = CategorySource.none
        if let merchantName, let match = rules.categorize(merchant: merchantName, amount: amount) {
            categoryID = match.categoryID
            source = .rule(match.rule.id)
        } else if let id = known?.defaultCategoryID {
            categoryID = id
            source = .merchantDefault
        }

        // Dedup doar cu sumă
        if let amount {
            let candidate = DedupCandidate(id: UUID(), amount: amount, merchantKey: merchantKey,
                                           date: now, source: .applePay)
            if let dup = deduplicator.duplicate(of: candidate, among: recent) {
                return .duplicate(of: dup.id)
            }
        }

        let confirmed = amount != nil && merchantName != nil && categoryID != nil
        return .log(CapturedPayment(
            amount: amount, rawAmountText: rawAmount, rawMerchant: rawMerchant, merchantName: merchantName,
            merchantKey: merchantKey, isKnownMerchant: known != nil, cardLabel: nonEmpty(card),
            categoryID: categoryID, categorySource: source, status: confirmed ? .confirmed : .pending,
            date: now))
    }

    private static func parseAmount(_ text: String, defaultCurrency: Currency) -> Money? {
        guard !text.isEmpty else { return nil }
        // AmountParser păstrează valoarea absolută; semnul negativ (rambursare) îl tratăm aici.
        if text.contains(where: { $0 == "-" || $0 == "\u{2212}" || $0 == "\u{2013}" }) { return nil }
        guard text.filter(\.isNumber).count <= maxAmountDigits else { return nil }
        guard let money = AmountParser.parse(text, defaultCurrency: defaultCurrency), money.minorUnits > 0 else {
            return nil
        }
        return money
    }

    private static func trimmed(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s else { return nil }
        let t = trimmed(s)
        return t.isEmpty ? nil : t
    }
}
