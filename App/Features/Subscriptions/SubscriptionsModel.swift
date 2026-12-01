import BudgetCore
import Foundation
import Observation
import SwiftData

/// Plățile unei zile din calendarul abonamentelor.
struct SubscriptionDay: Identifiable, Equatable {
    var day: Date
    var payments: [UpcomingPayment]

    var id: Date { day }

    var total: Money {
        let currency = payments.first?.amount.currency ?? BudgetStore.baseCurrency
        return Money(minorUnits: payments.reduce(Int64(0)) { $0 + $1.amount.minorUnits }, currency: currency)
    }
}

/// Funcții pure (testabile) folosite de `SubscriptionsModel`.
enum SubscriptionsLogic {
    /// Orizontul calendarului, în zile.
    static let calendarDays = 30

    /// Regula confirmată → candidat, ca `RecurrenceDetector.upcoming` să o poată proiecta.
    /// `nil` pentru reguli neconfirmate, fără comerciant sau în altă monedă decât cea de bază. `RecurrenceCadence` și `Cadence` au rawValue comun.
    static func candidate(from rule: RecurringRuleItem) -> RecurrenceCandidate? {
        guard rule.isConfirmed, let merchantID = rule.merchantID,
              rule.expectedAmount.currency == BudgetStore.baseCurrency else { return nil }
        return RecurrenceCandidate(
            merchantKey: merchantID.uuidString,
            merchantName: rule.merchantName,
            cadence: Cadence(rawValue: rule.cadence.rawValue) ?? .monthly,
            typicalAmount: rule.expectedAmount,
            amountVaries: false,
            lastDate: rule.nextDate,
            nextDate: rule.nextDate,
            occurrences: 0,
            confidence: 1)
    }

    /// Sugestiile: candidații detectați, fără comercianții respinși sau cu regulă confirmată.
    static func suggestions(
        _ detected: [RecurrenceCandidate], dismissed: Set<String>, confirmed: Set<String>
    ) -> [RecurrenceCandidate] {
        detected.filter { !dismissed.contains($0.merchantKey) && !confirmed.contains($0.merchantKey) }
    }

    /// Plățile grupate pe zi calendaristică, în ordine cronologică.
    static func groupByDay(_ payments: [UpcomingPayment], calendar: Calendar) -> [SubscriptionDay] {
        let grouped = Dictionary(grouping: payments) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted().map { day in
            SubscriptionDay(
                day: day,
                payments: (grouped[day] ?? []).sorted { $0.merchantKey < $1.merchantKey })
        }
    }

    /// `[azi 00:00, azi + 30 zile)`.
    static func window(now: Date, calendar: Calendar) -> (from: Date, to: Date) {
        let from = calendar.startOfDay(for: now)
        let to = calendar.date(byAdding: .day, value: calendarDays, to: from) ?? from.addingTimeInterval(86_400 * 30)
        return (from, to)
    }
}

/// Starea ecranului „Abonamente”. Calculele vin din `RecurrenceDetector` / `RecurringStore`.
@MainActor @Observable
final class SubscriptionsModel {
    private(set) var confirmed: [RecurringRuleItem] = []
    private(set) var suggestions: [RecurrenceCandidate] = []
    private(set) var calendarDays: [SubscriptionDay] = []
    private(set) var monthlyCost = Money.zero
    private(set) var errorMessage: String?
    /// Crește la fiecare confirmare reușită (declanșează haptic-ul).
    private(set) var confirmTick = 0

    /// Sursa comutatorului / cutover-ului și dacă se ating notificările (testele: defaults efemer, fără notificări).
    private let autoLog: AutoLogConfig
    /// Sincronizarea notificărilor în curs; un reload nou o anulează pe cea precedentă.
    private var syncTask: Task<Void, Never>?

    init(autoLog: AutoLogConfig = AutoLogConfig()) {
        self.autoLog = autoLog
    }

    func reload(context: ModelContext, now: Date = .now, calendar: Calendar = .current) {
        do {
            let store = RecurringStore(context: context)
            // Comutator pornit: materializează scadențele (ADR-0005); oprit: `rollForward`.
            let applied = RecurringAutoLogRunner.applyData(
                context: context, now: now, calendar: calendar, defaults: autoLog.defaults)
            syncTask?.cancel()
            syncTask = nil
            if autoLog.syncNotifications {
                let created = applied.created
                let defaults = autoLog.defaults
                syncTask = Task {
                    guard !Task.isCancelled else { return }
                    await RecurringAutoLogRunner.syncNotifications(
                        created: created, context: context, now: now, calendar: calendar, defaults: defaults)
                }
            }
            let currency = BudgetStore.baseCurrency
            let rules = try store.rules().filter { $0.isConfirmed && $0.merchantID != nil }
            let detected = RecurrenceDetector.detect(
                try store.observations(asOf: now, calendar: calendar), asOf: now, calendar: calendar,
                currency: currency)
            let confirmedKeys = Set(rules.compactMap { $0.merchantID?.uuidString })
            let projectable = rules.compactMap(SubscriptionsLogic.candidate(from:))
            let window = SubscriptionsLogic.window(now: now, calendar: calendar)

            suggestions = SubscriptionsLogic.suggestions(
                detected, dismissed: try store.dismissedMerchantKeys(), confirmed: confirmedKeys)
            confirmed = rules
            calendarDays = SubscriptionsLogic.groupByDay(
                RecurrenceDetector.upcoming(projectable, from: window.from, to: window.to, calendar: calendar),
                calendar: calendar)
            monthlyCost = RecurrenceDetector.monthlyCost(projectable, currency: currency)
            errorMessage = applied.error == nil
                ? nil : String(localized: "Nu am putut actualiza datele abonamentelor. Încearcă din nou.")
        } catch {
            errorMessage = String(localized: "Nu am putut încărca abonamentele. Încearcă din nou.")
        }
    }

    func confirm(
        _ candidate: RecurrenceCandidate, context: ModelContext, now: Date = .now, calendar: Calendar = .current
    ) {
        perform(context: context, now: now, calendar: calendar, haptic: true) {
            try $0.confirm(candidate)
        }
    }

    func dismiss(
        _ candidate: RecurrenceCandidate, context: ModelContext, now: Date = .now, calendar: Calendar = .current
    ) {
        perform(context: context, now: now, calendar: calendar, haptic: false) {
            try $0.dismiss(merchantKey: candidate.merchantKey)
        }
    }

    func delete(
        _ rule: RecurringRuleItem, context: ModelContext, now: Date = .now, calendar: Calendar = .current
    ) {
        perform(context: context, now: now, calendar: calendar, haptic: false) {
            try $0.delete(ruleID: rule.id)
        }
    }

    private func perform(
        context: ModelContext, now: Date, calendar: Calendar, haptic: Bool,
        _ action: (RecurringStore) throws -> Void
    ) {
        do {
            try action(RecurringStore(context: context))
            if haptic { confirmTick += 1 }
            reload(context: context, now: now, calendar: calendar)
        } catch {
            errorMessage = String(localized: "Nu am putut actualiza abonamentul. Încearcă din nou.")
        }
    }
}
