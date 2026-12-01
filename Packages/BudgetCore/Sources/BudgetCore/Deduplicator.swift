import Foundation

/// Proveniența unei tranzacții.
public enum TransactionSource: String, Sendable, Codable, CaseIterable {
    case applePay, manual, receipt, `import`, recurring
}

/// Datele minime necesare pentru a decide dacă două tranzacții sunt aceeași.
public struct DedupCandidate: Sendable, Hashable {
    public var id: UUID
    public var amount: Money
    /// Cheia de comerciant, deja normalizată de apelant (nil/gol = necunoscut).
    public var merchantKey: String?
    public var date: Date
    public var source: TransactionSource

    public init(id: UUID, amount: Money, merchantKey: String?, date: Date, source: TransactionSource) {
        self.id = id
        self.amount = amount
        self.merchantKey = merchantKey
        self.date = date
        self.source = source
    }
}

/// Detectează dubluri (ex. Apple Pay trimis de două ori sau introdus și manual).
///
/// Rezultatul este o *sugestie*: UI-ul cere confirmarea utilizatorului și nu șterge niciodată
/// automat o tranzacție. Sumele se compară exact (un refund, cu semn opus, nu e dublură).
public struct Deduplicator: Sendable {
    /// Fereastra maximă (secunde, inclusiv) dintre două tranzacții considerate dubluri.
    public let window: TimeInterval

    /// - Parameter window: fereastra în secunde; o valoare ≤ 0 (sau NaN) devine 0, adică se
    ///   potrivesc doar tranzacțiile cu exact același timestamp.
    public init(window: TimeInterval = 600) {
        self.window = window > 0 ? window : 0
    }

    /// Returnează cea mai apropiată în timp tranzacție existentă care e dublură a lui `new`.
    ///
    /// Dublură = aceeași monedă și sumă exactă, |Δt| ≤ `window`, id diferit și
    /// merchant egal sau necunoscut (nil/gol) la cel puțin una dintre părți (nil/gol e compatibil cu orice).
    /// La egalitate de distanță câștigă id-ul mai mic (determinist).
    public func duplicate(of new: DedupCandidate, among existing: [DedupCandidate]) -> DedupCandidate? {
        var best: (candidate: DedupCandidate, distance: TimeInterval)?
        for other in existing where other.id != new.id && other.amount == new.amount {
            let distance = abs(other.date.timeIntervalSince(new.date))
            guard distance <= window, merchantsCompatible(new.merchantKey, other.merchantKey) else { continue }
            if let current = best {
                if distance < current.distance
                    || (distance == current.distance && other.id.uuidString < current.candidate.id.uuidString) {
                    best = (other, distance)
                }
            } else {
                best = (other, distance)
            }
        }
        return best?.candidate
    }

    private func merchantsCompatible(_ a: String?, _ b: String?) -> Bool {
        guard let a, !a.isEmpty, let b, !b.isEmpty else { return true }
        return a == b
    }
}
