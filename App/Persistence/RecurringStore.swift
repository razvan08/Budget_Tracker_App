import BudgetCore
import Foundation
import SwiftData

/// Regulă recurentă pentru UI (valoare imutabilă, fără referințe SwiftData).
struct RecurringRuleItem: Sendable, Hashable, Identifiable {
    var id: UUID
    var merchantID: UUID?
    var merchantName: String?
    var expectedAmount: Money
    var cadence: RecurrenceCadence
    var nextDate: Date
    var isConfirmed: Bool
}

enum RecurringStoreError: Error, Equatable {
    /// `merchantKey` nu este un UUID valid.
    case invalidMerchantKey
    /// Niciun comerciant cu acest id.
    case merchantNotFound
}

/// Persistența abonamentelor: observații pentru detector + reguli confirmate/respinse.
/// Nu schimbă schema (schema curentă prin typealias-uri). Regula pentru un comerciant e unică (upsert).
@MainActor
struct RecurringStore {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Citire

    /// Tranzacțiile confirmate din ultimele `months` luni (până la `asOf` inclusiv), cu sumă pozitivă și comerciant.
    func observations(months: Int = 26, asOf: Date, calendar: Calendar) throws -> [RecurrenceObservation] {
        let shifted: Date? = calendar.date(byAdding: .month, value: -months, to: asOf)
        let start: Date = shifted ?? asOf
        let confirmed = TransactionStatus.confirmed.rawValue
        var descriptor = FetchDescriptor<BudgetTransaction>(
            predicate: #Predicate {
                $0.statusRaw == confirmed && $0.amountBaseMinor > 0 && $0.date >= start && $0.date <= asOf
            },
            sortBy: [SortDescriptor(\.date)])
        descriptor.relationshipKeyPathsForPrefetching = [\.merchant]
        var result: [RecurrenceObservation] = []
        for tx in try context.fetch(descriptor) {
            guard let merchant = tx.merchant else { continue }
            let amount = Money(minorUnits: tx.amountBaseMinor, currency: BudgetStore.baseCurrency)
            result.append(RecurrenceObservation(
                transactionID: tx.id,
                merchantKey: merchant.id.uuidString,
                merchantName: merchant.canonicalName,
                amount: amount,
                date: tx.date))
        }
        return result
    }

    func rules() throws -> [RecurringRuleItem] {
        var descriptor = FetchDescriptor<BudgetRecurringRule>(sortBy: [SortDescriptor(\.nextDate)])
        descriptor.relationshipKeyPathsForPrefetching = [\.merchant]
        return try context.fetch(descriptor).map { rule in
            let currency = Currency(rawValue: rule.currency)
            return RecurringRuleItem(
                id: rule.id,
                merchantID: rule.merchant?.id,
                merchantName: rule.merchant?.canonicalName,
                expectedAmount: Money(minorUnits: rule.expectedAmountMinor, currency: currency),
                cadence: rule.cadence,
                nextDate: rule.nextDate,
                isConfirmed: rule.isConfirmed)
        }
    }

    // MARK: - Scriere

    /// Creează sau actualizează regula comerciantului cu cadența, suma tipică și `nextDate` ale candidatului.
    func confirm(_ candidate: RecurrenceCandidate) throws {
        let merchant = try merchant(forKey: candidate.merchantKey)
        let cadence = RecurrenceCadence(rawValue: candidate.cadence.rawValue) ?? .monthly
        do {
            if let existing = merchant.recurringRules.first {
                existing.expectedAmountMinor = candidate.typicalAmount.minorUnits
                existing.currency = candidate.typicalAmount.currency.rawValue
                existing.cadence = cadence
                existing.nextDate = candidate.nextDate
                existing.isConfirmed = true
            } else {
                let rule = BudgetRecurringRule(
                    expectedAmountMinor: candidate.typicalAmount.minorUnits,
                    currency: candidate.typicalAmount.currency.rawValue,
                    cadence: cadence,
                    nextDate: candidate.nextDate,
                    isConfirmed: true)
                context.insert(rule)
                rule.merchant = merchant
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Marchează comerciantul „nu e abonament”: regulă cu `isConfirmed == false` (creată sau actualizată).
    func dismiss(merchantKey: String) throws {
        let merchant = try merchant(forKey: merchantKey)
        do {
            if let existing = merchant.recurringRules.first {
                existing.isConfirmed = false
            } else {
                let rule = BudgetRecurringRule(
                    expectedAmountMinor: 0,
                    currency: BudgetStore.baseCurrency.rawValue,
                    isConfirmed: false)
                context.insert(rule)
                rule.merchant = merchant
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Șterge regula; id inexistent = no-op (idempotent).
    func delete(ruleID: UUID) throws {
        var descriptor = FetchDescriptor<BudgetRecurringRule>(predicate: #Predicate { $0.id == ruleID })
        descriptor.fetchLimit = 1
        do {
            guard let rule = try context.fetch(descriptor).first else { return }
            context.delete(rule)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Avansează `nextDate` al regulilor confirmate cu data înainte de începutul zilei `now` (plata de azi rămâne).
    /// Ancora lunii nu derapează între apeluri: `RecurrenceDetector.advance` tratează ultima zi a lunii ca 31
    /// (31 ian → 28 feb → 31 mar), fără câmp persistat. Numărul de pași se calculează direct, nu în buclă lungă.
    func rollForward(now: Date, calendar: Calendar) throws {
        let threshold = calendar.startOfDay(for: now)
        let confirmed = true
        let descriptor = FetchDescriptor<BudgetRecurringRule>(
            predicate: #Predicate { $0.isConfirmed == confirmed && $0.nextDate < threshold })
        do {
            for rule in try context.fetch(descriptor) {
                let cadence = Cadence(rawValue: rule.cadenceRaw) ?? .monthly
                rule.nextDate = Self.advanced(rule.nextDate, cadence: cadence, to: threshold, calendar: calendar)
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Cheile comercianților respinși (`isConfirmed == false`), ca UI-ul să filtreze candidații.
    func dismissedMerchantKeys() throws -> Set<String> {
        let confirmed = false
        let descriptor = FetchDescriptor<BudgetRecurringRule>(
            predicate: #Predicate { $0.isConfirmed == confirmed })
        var keys: Set<String> = []
        for rule in try context.fetch(descriptor) {
            if let merchant = rule.merchant {
                keys.insert(merchant.id.uuidString)
            }
        }
        return keys
    }

    // MARK: - Intern

    private func merchant(forKey key: String) throws -> BudgetMerchant {
        guard let id = UUID(uuidString: key) else { throw RecurringStoreError.invalidMerchantKey }
        var descriptor = FetchDescriptor<BudgetMerchant>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let found = try context.fetch(descriptor).first else { throw RecurringStoreError.merchantNotFound }
        return found
    }

    /// Prima dată `>= threshold` din secvența `start + n * cadență` (n >= 1).
    nonisolated private static func advanced(
        _ start: Date, cadence: Cadence, to threshold: Date, calendar: Calendar
    ) -> Date {
        let unit: Calendar.Component
        let step: Int
        switch cadence {
        case .weekly: unit = .day; step = 7
        case .biweekly: unit = .day; step = 14
        case .monthly: unit = .month; step = 1
        case .quarterly: unit = .month; step = 3
        case .yearly: unit = .year; step = 1
        }
        let whole: Int = calendar.dateComponents([unit], from: start, to: threshold).value(for: unit) ?? 0
        var n = max(1, whole / step)
        var date = RecurrenceDetector.advance(start, cadence: cadence, steps: n, calendar: calendar)
        var guardCount = 0
        while date < threshold && guardCount < 12 {
            n += 1
            guardCount += 1
            date = RecurrenceDetector.advance(start, cadence: cadence, steps: n, calendar: calendar)
        }
        return date
    }
}
