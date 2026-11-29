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

/// Potrivirea unui bon scanat cu o tranzacție deja înregistrată.
public enum ReceiptMatcher {
    /// Aceeași zi ±1 (calendar injectat), total ±2% (inclusiv), aceeași monedă, comerciant egal sau compatibil
    /// (sau necunoscut pe una dintre părți, cu scor mai mic). Ordine: comerciant egal > compatibil > necunoscut,
    /// apoi diferență de sumă mai mică, dată mai apropiată, UUID. `nil` dacă nu există candidat.
    public static func bestMatch(
        total: Money,
        date: Date,
        merchantName: String?,
        candidates: [TransactionCandidate],
        calendar: Calendar
    ) -> TransactionCandidate? {
        let receiptKey = merchantName.map(MerchantNormalizer.normalize) ?? ""
        let limit = Decimal(total.minorUnits).magnitude * 2 / 100
        let receiptDay = calendar.startOfDay(for: date)

        var best: (candidate: TransactionCandidate, tier: Int, diff: Decimal, days: Int)?
        for candidate in candidates where candidate.amount.currency == total.currency {
            let diff = (Decimal(candidate.amount.minorUnits) - Decimal(total.minorUnits)).magnitude
            guard diff <= limit else { continue }
            let candidateDay = calendar.startOfDay(for: candidate.date)
            guard let delta = calendar.dateComponents([.day], from: receiptDay, to: candidateDay).day,
                abs(delta) <= 1
            else { continue }

            let candidateKey = candidate.merchantName.map(MerchantNormalizer.normalize) ?? ""
            let tier: Int
            if receiptKey.isEmpty || candidateKey.isEmpty {
                tier = 1
            } else if receiptKey == candidateKey {
                tier = 3
            } else if receiptKey.hasPrefix(candidateKey + " ") || candidateKey.hasPrefix(receiptKey + " ") {
                tier = 2
            } else {
                continue
            }

            let entry = (candidate: candidate, tier: tier, diff: diff, days: abs(delta))
            if let current = best {
                if isBetter(entry, than: current) { best = entry }
            } else {
                best = entry
            }
        }
        return best?.candidate
    }

    private static func isBetter(
        _ a: (candidate: TransactionCandidate, tier: Int, diff: Decimal, days: Int),
        than b: (candidate: TransactionCandidate, tier: Int, diff: Decimal, days: Int)
    ) -> Bool {
        if a.tier != b.tier { return a.tier > b.tier }
        if a.diff != b.diff { return a.diff < b.diff }
        if a.days != b.days { return a.days < b.days }
        return a.candidate.id.uuidString < b.candidate.id.uuidString
    }
}
