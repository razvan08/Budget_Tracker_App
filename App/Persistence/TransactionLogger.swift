import BudgetCore
import Foundation
import SwiftData

/// Rezultatul înregistrării unei plăți capturate automat (Shortcuts „Transaction” / Apple Pay).
enum TransactionLogResult: Sendable, Equatable {
    case logged(id: UUID, amount: Money?, merchantName: String?, categoryName: String?, status: TransactionStatus)
    case duplicate
}

/// Înregistrează o plată capturată: decizia (dublură / salvare, categorie, status) vine din
/// `PaymentCapture` (BudgetCore); aici se face doar citirea contextului și persistența.
@MainActor
struct TransactionLogger {
    let context: ModelContext

    /// Fereastra de deduplicare (secunde), aceeași cu `Deduplicator()`.
    private static let maxCardLabelLength = 40
    private static let dedupWindow: TimeInterval = 600

    func log(amountText: String, merchantText: String?, card: String?, now: Date) throws -> TransactionLogResult {
        do {
            let entries = ManualEntryStore(context: context)
            let outcome = PaymentCapture.evaluate(
                amountText: amountText, merchantText: merchantText, card: card, now: now,
                knownMerchants: try knownMerchants(), rules: try entries.rulesEngine(),
                recent: try recentCandidates(now: now))

            let payment: CapturedPayment
            switch outcome {
            case .duplicate:
                return .duplicate
            case .log(let captured):
                payment = captured
            }

            let amount = payment.amount
            let tx = BudgetTransaction(
                amountMinor: amount?.minorUnits ?? 0,
                currency: amount?.currency.rawValue ?? Currency.ron.rawValue,
                amountBaseMinor: amount.map { entries.baseMinor(for: $0) } ?? 0,
                date: payment.date,
                source: .applePay,
                status: payment.status == .confirmed ? .confirmed : .pending,
                note: amount == nil && !payment.rawAmountText.isEmpty ? payment.rawAmountText : nil,
                rawMerchant: payment.rawMerchant,
                cardLabel: payment.cardLabel.map { String($0.prefix(Self.maxCardLabelLength)) })
            context.insert(tx)

            if let name = payment.merchantName, let key = payment.merchantKey {
                tx.merchant = try entries.findOrCreateMerchant(named: name, key: key)
            }
            let category = try entries.fetchCategory(id: payment.categoryID)
            tx.category = category

            try context.save()
            return .logged(id: tx.id, amount: amount, merchantName: tx.merchant?.canonicalName ?? payment.merchantName,
                           categoryName: category?.name, status: tx.status)
        } catch {
            context.rollback()
            throw error
        }
    }

    private func knownMerchants() throws -> [KnownMerchant] {
        try context.fetch(FetchDescriptor<BudgetMerchant>()).map {
            KnownMerchant(canonicalName: $0.canonicalName, aliases: $0.aliases, defaultCategoryID: $0.defaultCategory?.id)
        }
    }

    private func recentCandidates(now: Date) throws -> [DedupCandidate] {
        let cutoff = now.addingTimeInterval(-Self.dedupWindow)
        let descriptor = FetchDescriptor<BudgetTransaction>(predicate: #Predicate { $0.date >= cutoff })
        return try context.fetch(descriptor).map { tx in
            let name = tx.merchant?.canonicalName ?? tx.rawMerchant ?? ""
            let key = MerchantNormalizer.normalize(name)
            return DedupCandidate(
                id: tx.id,
                amount: Money(minorUnits: tx.amountMinor, currency: Currency(rawValue: tx.currency)),
                merchantKey: key.isEmpty ? nil : key,
                date: tx.date,
                source: tx.source.core)
        }
    }
}
