import BudgetCore
import Foundation
import SwiftData

/// Postează notificările locale de alertă de buget (cele mai mari praguri nou atinse).
protocol BudgetAlertPosting: Sendable {
    func isAuthorized() async -> Bool
    func post(_ draft: NotificationDraft) async
}

/// Implementarea reală: nu cere permisiunea (există din M3); `post` verifică din nou autorizarea.
struct SystemBudgetAlertPoster: BudgetAlertPosting {
    func isAuthorized() async -> Bool {
        let status = await TransactionNotifier.authorizationStatus()
        return status == .authorized || status == .provisional
    }

    func post(_ draft: NotificationDraft) async {
        await TransactionNotifier.post(draft)
    }
}

enum BudgetAlertService {
    /// Best-effort: orice eroare e înghițită (fără logare). Cheile se marchează ca trimise și fără
    /// autorizare, ca să nu vină un val de alerte vechi când utilizatorul acordă permisiunea.
    @MainActor
    static func evaluate(
        container: ModelContainer, now: Date = .now, calendar: Calendar = .current,
        ledger: BudgetAlertLedger = .shared(), poster: any BudgetAlertPosting = SystemBudgetAlertPoster()
    ) async {
        let context = ModelContext(container)
        guard let plan = try? makePlan(context: context, now: now, calendar: calendar, ledger: ledger) else { return }
        guard !plan.alerts.isEmpty || !plan.alsoMarkSent.isEmpty else { return }

        if await poster.isAuthorized() {
            for alert in plan.alerts {
                let name = alert.categoryID.flatMap { plan.names[$0] }
                await poster.post(BudgetAlertContent.make(for: alert, categoryName: name))
            }
        }
        var keys = plan.alsoMarkSent
        for alert in plan.alerts { keys.insert(alert.key) }
        ledger.markSent(keys, currentMonthKey: plan.monthKey)
    }

    private struct Plan {
        var alerts: [BudgetAlert]
        var alsoMarkSent: Set<String>
        var names: [UUID: String]
        var monthKey: String
    }

    @MainActor
    private static func makePlan(
        context: ModelContext, now: Date, calendar: Calendar, ledger: BudgetAlertLedger
    ) throws -> Plan {
        let statuses = try CategoryBudgetStore(context: context).statuses(today: now, calendar: calendar)
        let budgetStore = BudgetStore(context: context)
        let summary = try budgetStore.monthlySummary(today: now, calendar: calendar)
        let monthKey = MonthPeriod(containing: now, calendar: calendar).key
        let totalID = BudgetResolver.effective(try budgetStore.totalBudgetCandidates(), monthKey: monthKey)?.id
        let result = BudgetAlertPlanner.plan(
            categoryStatuses: statuses, total: summary, totalBudgetID: totalID, alreadySent: ledger.sent())
        var names: [UUID: String] = [:]
        for node in try SpendingStore(context: context).categoryNodes() { names[node.id] = node.name }
        return Plan(alerts: result.alerts, alsoMarkSent: result.alsoMarkSent, names: names, monthKey: monthKey)
    }
}
