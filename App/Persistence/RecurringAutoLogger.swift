import BudgetCore
import Foundation
import SwiftData

/// Materializarea leneșă a abonamentelor (ADR-0005): creează tranzacții `pending` (source `recurring`) pentru
/// scadențele regulilor confirmate, idempotent. Cursorul este `RecurringRule.nextDate`, iar id-ul tranzacției
/// este determinist (`OccurrenceID`). Nu schimbă schema. Decizia (creează / acoperită / veche) vine din
/// `RecurringOccurrencePlanner` (BudgetCore); aici se face doar citirea contextului și persistența.
@MainActor
struct RecurringAutoLogger {
    /// Cutover: data primei rulări a versiunii cu înregistrare automată (`Date` în UserDefaults App Group).
    nonisolated static let sinceKey = "recurringAutoLog.since"
    /// Comutatorul din Setări (`Bool`, implicit `true`).
    nonisolated static let enabledKey = "recurringAutoLog.enabled"

    let context: ModelContext
    let defaults: UserDefaults

    init(context: ModelContext, defaults: UserDefaults = RecurringAutoLogger.sharedDefaults) {
        self.context = context
        self.defaults = defaults
    }

    // MARK: - Setări (UserDefaults App Group)

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: AppGroup.identifier) ?? .standard
    }

    static func isEnabled(defaults: UserDefaults = RecurringAutoLogger.sharedDefaults) -> Bool {
        (defaults.object(forKey: enabledKey) as? Bool) ?? true
    }

    static func setEnabled(_ enabled: Bool, defaults: UserDefaults = RecurringAutoLogger.sharedDefaults) {
        defaults.set(enabled, forKey: enabledKey)
    }

    /// Returnează data de cutover; la prima rulare o setează la `now` (o singură dată).
    @discardableResult
    static func ensureSince(now: Date, defaults: UserDefaults = RecurringAutoLogger.sharedDefaults) -> Date {
        if let stored = defaults.object(forKey: sinceKey) as? Date { return stored }
        defaults.set(now, forKey: sinceKey)
        return now
    }

    // MARK: - Materializare

    /// Creează tranzacțiile `pending` pentru scadențele regulilor confirmate (cu comerciant) și avansează cursoarele.
    /// Returnează id-urile tranzacțiilor create. Dezactivat (comutator oprit) ⇒ nu face nimic; apelantul folosește
    /// atunci `RecurringStore.rollForward`. Un singur `save()`, `rollback()` la eroare.
    @discardableResult
    func materialize(now: Date, calendar: Calendar = .current, since: Date) throws -> [UUID] {
        guard Self.isEnabled(defaults: defaults) else { return [] }
        let confirmed = true
        let descriptor = FetchDescriptor<BudgetRecurringRule>(
            predicate: #Predicate { $0.isConfirmed == confirmed }, sortBy: [SortDescriptor(\.nextDate)])
        let rules = try context.fetch(descriptor).filter { $0.merchant != nil }
        return try run(rules: rules, now: now, since: since, calendar: calendar)
    }

    /// Pentru acțiunea din notificare: materializează ocurența `(ruleID, due)`.
    /// Tranzacția există deja ⇒ îi returnează id-ul. Cursorul a trecut deja de `due` și tranzacția nu există
    /// (ștearsă, acoperită de o plată, regulă dezactivată) ⇒ `nil`, fără efecte.
    func materializeOccurrence(ruleID: UUID, due: Date, calendar: Calendar = .current) throws -> UUID? {
        guard Self.isEnabled(defaults: defaults) else { return nil }
        var descriptor = FetchDescriptor<BudgetRecurringRule>(predicate: #Predicate { $0.id == ruleID })
        descriptor.fetchLimit = 1
        guard let rule = try context.fetch(descriptor).first, rule.isConfirmed, rule.merchant != nil else { return nil }
        let occurrenceID = OccurrenceID.make(ruleID: rule.id, dueDay: due, calendar: calendar)
        if try transactionExists(id: occurrenceID) { return occurrenceID }
        guard calendar.isDate(rule.nextDate, inSameDayAs: due) else { return nil }
        return try run(rules: [rule], now: due, since: .distantPast, calendar: calendar).first
    }

    // MARK: - Intern

    private func run(rules: [BudgetRecurringRule], now: Date, since: Date, calendar: Calendar) throws -> [UUID] {
        guard !rules.isEmpty else { return [] }
        do {
            let entries = ManualEntryStore(context: context)
            let engine = try entries.rulesEngine()
            let existing = try plannerTransactions(now: now, calendar: calendar)

            var byID: [UUID: BudgetRecurringRule] = [:]
            var plannerRules: [PlannerRule] = []
            for rule in rules {
                guard let merchant = rule.merchant else { continue }
                byID[rule.id] = rule
                plannerRules.append(PlannerRule(
                    id: rule.id,
                    merchantKey: merchant.id.uuidString,
                    cadence: Cadence(rawValue: rule.cadenceRaw) ?? .monthly,
                    expectedAmount: Money(minorUnits: rule.expectedAmountMinor, currency: Currency(rawValue: rule.currency)),
                    nextDate: rule.nextDate))
            }
            let outputs = RecurringOccurrencePlanner.plan(
                rules: plannerRules, existing: existing, now: now, since: since, calendar: calendar)

            var created: [UUID] = []
            for output in outputs {
                guard let rule = byID[output.ruleID], let merchant = rule.merchant else { continue }
                for action in output.actions {
                    guard case .create(let occurrenceID, let amount, let due) = action else { continue }
                    // Fetch ÎNAINTE de insert: `.unique` face upsert și ar suprascrie editările utilizatorului.
                    if try transactionExists(id: occurrenceID) { continue }
                    let tx = BudgetTransaction(
                        id: occurrenceID,
                        amountMinor: amount.minorUnits,
                        currency: amount.currency.rawValue,
                        amountBaseMinor: entries.baseMinor(for: amount),
                        date: due,
                        source: .recurring,
                        status: .pending)
                    context.insert(tx)
                    tx.merchant = merchant
                    tx.category = try category(for: merchant, amount: amount, engine: engine, entries: entries)
                    created.append(occurrenceID)
                }
                if rule.nextDate != output.newNextDate {
                    rule.nextDate = output.newNextDate
                }
            }
            if context.hasChanges { try context.save() }
            return created
        } catch {
            context.rollback()
            throw error
        }
    }

    private func category(
        for merchant: BudgetMerchant, amount: Money, engine: RulesEngine, entries: ManualEntryStore
    ) throws -> BudgetCategory? {
        if let fallback = merchant.defaultCategory { return fallback }
        let match = engine.categorize(merchant: merchant.canonicalName, amount: amount)
        return try entries.fetchCategory(id: match?.categoryID)
    }

    private func transactionExists(id: UUID) throws -> Bool {
        var descriptor = FetchDescriptor<BudgetTransaction>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try !context.fetch(descriptor).isEmpty
    }

    /// Tranzacțiile din ultimele ~50 de zile (și cele viitoare apropiate), cu sumele în moneda de bază.
    private func plannerTransactions(now: Date, calendar: Calendar) throws -> [PlannerTransaction] {
        let days = RecurringAutoLog.maxLookbackDays + RecurringAutoLog.windowDays + 2
        let today = calendar.startOfDay(for: now)
        let cutoff = calendar.date(byAdding: .day, value: -days, to: today)
            ?? today.addingTimeInterval(-Double(days) * 86_400)
        var descriptor = FetchDescriptor<BudgetTransaction>(predicate: #Predicate { $0.date >= cutoff })
        descriptor.relationshipKeyPathsForPrefetching = [\.merchant]
        return try context.fetch(descriptor).compactMap(Self.plannerTransaction(from:))
    }

    /// Proiecția unei tranzacții pentru planificator / reconciliere: cheia = `Merchant.id`
    /// (rezervă: `MerchantNormalizer` pe `rawMerchant`); suma în moneda de bază. `nil` fără cheie.
    static func plannerTransaction(from tx: BudgetTransaction) -> PlannerTransaction? {
        let key: String
        if let merchant = tx.merchant {
            key = merchant.id.uuidString
        } else if let raw = tx.rawMerchant {
            key = MerchantNormalizer.normalize(raw)
        } else {
            return nil
        }
        guard !key.isEmpty else { return nil }
        return PlannerTransaction(
            id: tx.id,
            merchantKey: key,
            amount: Money(minorUnits: tx.amountBaseMinor, currency: BudgetStore.baseCurrency),
            date: tx.date,
            source: tx.source.core)
    }

    // MARK: - Corecția sumei

    /// Setează `expectedAmountMinor` al regulii confirmate a comerciantului la suma reală, pentru scadențele
    /// următoare. No-op fără comerciant/regulă, la sumă ≤ 0 sau la monedă diferită de cea a regulii.
    /// Nu salvează: apelantul include modificarea în propriul `save()`.
    static func updateExpectedAmount(merchant: BudgetMerchant?, to amount: Money) {
        guard let merchant, amount.minorUnits > 0 else { return }
        guard let rule = merchant.recurringRules.first(where: { $0.isConfirmed }) else { return }
        guard rule.currency == amount.currency.rawValue else { return }
        if rule.expectedAmountMinor != amount.minorUnits {
            rule.expectedAmountMinor = amount.minorUnits
        }
    }
}
