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
            var merchant: BudgetMerchant?
            if let name = payment.merchantName, let key = payment.merchantKey {
                merchant = try entries.findOrCreateMerchant(named: name, key: key)
            }
            let category = try entries.fetchCategory(id: payment.categoryID)

            // Abonamente auto-înregistrate (ADR-0005): plata reală actualizează tranzacția `recurring` pending
            // potrivită; peste una deja confirmată se salvează `pending` cu notă de posibilă dublură.
            var duplicateNote: String?
            if let amount, let merchant {
                let probe = PlannerTransaction(
                    id: UUID(), merchantKey: merchant.id.uuidString,
                    amount: Money(minorUnits: entries.baseMinor(for: amount), currency: BudgetStore.baseCurrency),
                    date: payment.date, source: .applePay)
                let recurring = try recurringTransactions(near: payment.date)
                let pending = recurring.filter { $0.status == .pending }.compactMap(RecurringAutoLogger.plannerTransaction(from:))
                if let matchedID = RecurringMatch.reconcile(payment: probe, pendingRecurring: pending, calendar: .current),
                   let existing = recurring.first(where: { $0.id == matchedID }) {
                    existing.amountMinor = amount.minorUnits
                    existing.currency = amount.currency.rawValue
                    existing.amountBaseMinor = probe.amount.minorUnits
                    existing.date = payment.date
                    existing.source = .applePay
                    existing.rawMerchant = payment.rawMerchant
                    existing.cardLabel = payment.cardLabel.map { String($0.prefix(Self.maxCardLabelLength)) }
                    if existing.category == nil { existing.category = category }
                    existing.status = payment.status == .confirmed ? .confirmed : .pending
                    existing.updatedAt = Date()
                    RecurringAutoLogger.updateExpectedAmount(merchant: merchant, to: amount)
                    try context.save()
                    return .logged(id: existing.id, amount: amount, merchantName: merchant.canonicalName,
                                   categoryName: existing.category?.name, status: existing.status)
                }
                let confirmed = recurring.filter { $0.status == .confirmed }.compactMap(RecurringAutoLogger.plannerTransaction(from:))
                if RecurringMatch.reconcile(payment: probe, pendingRecurring: confirmed, calendar: .current) != nil {
                    duplicateNote = String(localized: "Posibilă dublură cu abonamentul")
                }
            }

            let tx = BudgetTransaction(
                amountMinor: amount?.minorUnits ?? 0,
                currency: amount?.currency.rawValue ?? Currency.ron.rawValue,
                amountBaseMinor: amount.map { entries.baseMinor(for: $0) } ?? 0,
                date: payment.date,
                source: .applePay,
                status: payment.status == .confirmed && duplicateNote == nil ? .confirmed : .pending,
                note: amount == nil && !payment.rawAmountText.isEmpty ? payment.rawAmountText : duplicateNote,
                rawMerchant: payment.rawMerchant,
                cardLabel: payment.cardLabel.map { String($0.prefix(Self.maxCardLabelLength)) })
            context.insert(tx)
            tx.merchant = merchant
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

    /// Tranzacțiile `recurring` din jurul datei plății (fereastra de potrivire e ±3 zile; aici cu rezervă).
    private func recurringTransactions(near date: Date) throws -> [BudgetTransaction] {
        let recurring = TransactionSource.recurring.rawValue
        let lower = date.addingTimeInterval(-5 * 86_400)
        let upper = date.addingTimeInterval(5 * 86_400)
        var descriptor = FetchDescriptor<BudgetTransaction>(
            predicate: #Predicate { $0.sourceRaw == recurring && $0.date >= lower && $0.date <= upper })
        descriptor.relationshipKeyPathsForPrefetching = [\.merchant]
        return try context.fetch(descriptor)
    }

    private func recentCandidates(now: Date) throws -> [DedupCandidate] {
        let cutoff = now.addingTimeInterval(-Self.dedupWindow)
        let descriptor = FetchDescriptor<BudgetTransaction>(predicate: #Predicate { $0.date >= cutoff })
        // Tranzacțiile `recurring` nu sunt dubluri ale plății reale: se reconciliază separat (ADR-0005).
        return try context.fetch(descriptor).filter { $0.source != .recurring }.map { tx in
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
