import BudgetCore
import Foundation

/// Conținutul notificării unui abonament scadent (ADR-0005). Logică pură, fără tipuri `UN*`.
/// `userInfo` conține doar id-uri și data scadenței — fără sume sau nume de comercianți.
enum RecurringNotificationContent {
    static let identifierPrefix = "recurring."
    static let ruleIDKey = "ruleID"
    static let dueKey = "due"

    static func identifier(occId: UUID) -> String { identifierPrefix + occId.uuidString }

    /// `hasCategory`: tranzacția are categorie (ex. `merchant.defaultCategory`) ⇒ `TRANSACTION_PENDING`
    /// (Confirmă / Schimbă categoria); altfel `TRANSACTION_LOGGED` (doar „Schimbă categoria”).
    static func make(
        merchantName: String, amount: Money, due: Date, occId: UUID, ruleID: UUID?, hasCategory: Bool
    ) -> NotificationDraft {
        var userInfo = [
            TransactionNotificationContent.txIDKey: occId.uuidString,
            dueKey: due.formatted(.iso8601),
        ]
        if let ruleID { userInfo[ruleIDKey] = ruleID.uuidString }
        let formatted = MoneyFormatter.format(amount)
        return NotificationDraft(
            title: String(localized: "\(merchantName) · \(formatted) azi"),
            body: String(localized: "Confirmă sau modifică suma"),
            categoryIdentifier: hasCategory
                ? TransactionNotificationContent.pendingCategory : TransactionNotificationContent.loggedCategory,
            userInfo: userInfo,
            identifier: identifier(occId: occId))
    }
}

/// O regulă care poate primi o notificare programată.
struct ReminderCandidate: Sendable, Equatable {
    let ruleID: UUID
    let merchantName: String
    let amount: Money
    let nextDate: Date
    let hasCategory: Bool
}

struct ReminderPlan: Sendable, Equatable {
    let candidate: ReminderCandidate
    let occId: UUID
    let triggerDate: Date
}

/// Selecția și calculul datei de trigger (pur, testabil).
enum RecurringReminderPlanner {
    /// Limita iOS e 64 de cereri; lăsăm loc pentru restul aplicației.
    static let cap = 50
    static let reminderHour = 10

    /// 10:00 în ziua `day`.
    static func triggerDate(for day: Date, calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: reminderHour, minute: 0, second: 0, of: day)
    }

    /// Trigger doar în viitor; cele mai apropiate `cap`, în ordine cronologică (egalitate: după `ruleID`).
    static func plan(candidates: [ReminderCandidate], now: Date, calendar: Calendar, cap: Int = cap) -> [ReminderPlan] {
        var plans: [ReminderPlan] = []
        for candidate in candidates {
            guard candidate.amount.minorUnits > 0,
                  let trigger = triggerDate(for: candidate.nextDate, calendar: calendar), trigger > now else { continue }
            let occId = OccurrenceID.make(ruleID: candidate.ruleID, dueDay: candidate.nextDate, calendar: calendar)
            plans.append(ReminderPlan(candidate: candidate, occId: occId, triggerDate: trigger))
        }
        plans.sort {
            $0.triggerDate != $1.triggerDate
                ? $0.triggerDate < $1.triggerDate
                : $0.candidate.ruleID.uuidString < $1.candidate.ruleID.uuidString
        }
        return Array(plans.prefix(max(0, cap)))
    }

    /// Pentru o scadență de azi deja materializată și încă neconfirmată, înainte de 10:00: ora triggerului
    /// (același identificator `recurring.<occId>`); altfel `nil` (după 10:00 se postează imediat).
    static func todayTrigger(due: Date, now: Date, calendar: Calendar) -> Date? {
        guard calendar.isDate(due, inSameDayAs: now),
              let trigger = triggerDate(for: due, calendar: calendar), now < trigger else { return nil }
        return trigger
    }

    /// Ocurență de azi, materializată după 10:00 ⇒ notificarea programată a trecut deja, se postează imediat.
    static func shouldPostImmediately(due: Date, now: Date, calendar: Calendar) -> Bool {
        guard calendar.isDate(due, inSameDayAs: now),
              let trigger = triggerDate(for: due, calendar: calendar) else { return false }
        return now >= trigger
    }
}
