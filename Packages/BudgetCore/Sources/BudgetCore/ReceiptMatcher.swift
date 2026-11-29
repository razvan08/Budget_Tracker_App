import Foundation

/// O tranzacție existentă care ar putea corespunde unui bon.
public struct TransactionCandidate: Sendable, Hashable {
    public var id: UUID
    public var amount: Money
    public var date: Date
    public var merchantName: String?

    public init(id: UUID, amount: Money, date: Date, merchantName: String?) {
        self.id = id
        self.amount = amount
        self.date = date
        self.merchantName = merchantName
    }
}

/// Rezultatul potrivirii unui bon: tranzacția și cât de sigură e legătura.
public struct ReceiptMatch: Sendable, Hashable {
    public enum Confidence: Int, Sendable, Hashable, Comparable {
        /// Comerciant necunoscut pe una dintre părți (doar sumă și dată).
        case low = 0
        /// Comerciant compatibil prin prefix de cuvânt.
        case medium = 1
        /// Comerciant egal (după normalizare).
        case high = 2

        public static func < (lhs: Confidence, rhs: Confidence) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var candidate: TransactionCandidate
    public var confidence: Confidence

    public init(candidate: TransactionCandidate, confidence: Confidence) {
        self.candidate = candidate
        self.confidence = confidence
    }
}

/// Potrivirea unui bon scanat cu o tranzacție deja înregistrată.
public enum ReceiptMatcher {
    /// Lungimea minimă (în caractere) a cheii mai scurte pentru compatibilitate prin prefix.
    static let minimumPrefixLength = 5

    /// Legare automată: doar potrivire cu încredere `.high` (comerciant egal) și neambiguă.
    public static func bestMatch(
        total: Money,
        date: Date,
        merchantName: String?,
        candidates: [TransactionCandidate],
        calendar: Calendar
    ) -> TransactionCandidate? {
        guard
            let result = match(
                total: total, date: date, merchantName: merchantName, candidates: candidates, calendar: calendar),
            result.confidence == .high
        else { return nil }
        return result.candidate
    }

    /// Aceeași zi ±1 (calendar injectat), total ±2% (inclusiv, în `Decimal`), aceeași monedă.
    /// Comerciantul: egal → `.high`; compatibil prin prefix de cuvânt (cheia mai scurtă ≥ 5 caractere)
    /// → `.medium`; lipsă pe una dintre părți → `.low`; altfel candidatul se exclude.
    /// Ordine: încredere, apoi diferență de sumă mai mică. Dacă ≥2 candidați au același scor maxim
    /// (aceeași încredere și aceeași diferență de sumă), rezultatul e ambiguu → `nil`.
    public static func match(
        total: Money,
        date: Date,
        merchantName: String?,
        candidates: [TransactionCandidate],
        calendar: Calendar
    ) -> ReceiptMatch? {
        let receiptKey = merchantName.map(MerchantNormalizer.normalize) ?? ""
        let limit = Decimal(total.minorUnits).magnitude * 2 / 100
        let receiptDay = calendar.startOfDay(for: date)

        var best: (candidate: TransactionCandidate, confidence: ReceiptMatch.Confidence, diff: Decimal)?
        var ambiguous = false
        for candidate in candidates where candidate.amount.currency == total.currency {
            let diff = (Decimal(candidate.amount.minorUnits) - Decimal(total.minorUnits)).magnitude
            guard diff <= limit else { continue }
            let candidateDay = calendar.startOfDay(for: candidate.date)
            guard let delta = calendar.dateComponents([.day], from: receiptDay, to: candidateDay).day,
                abs(delta) <= 1
            else { continue }

            let candidateKey = candidate.merchantName.map(MerchantNormalizer.normalize) ?? ""
            let confidence: ReceiptMatch.Confidence
            if receiptKey.isEmpty || candidateKey.isEmpty {
                confidence = .low
            } else if receiptKey == candidateKey {
                confidence = .high
            } else if isPrefixCompatible(receiptKey, candidateKey) {
                confidence = .medium
            } else {
                continue
            }

            if let current = best {
                if confidence > current.confidence || (confidence == current.confidence && diff < current.diff) {
                    best = (candidate, confidence, diff)
                    ambiguous = false
                } else if confidence == current.confidence && diff == current.diff {
                    ambiguous = true
                }
            } else {
                best = (candidate, confidence, diff)
            }
        }
        guard let best, !ambiguous else { return nil }
        return ReceiptMatch(candidate: best.candidate, confidence: best.confidence)
    }

    private static func isPrefixCompatible(_ a: String, _ b: String) -> Bool {
        let (short, long) = a.count <= b.count ? (a, b) : (b, a)
        return short.count >= minimumPrefixLength && long.hasPrefix(short + " ")
    }
}
