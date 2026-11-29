import BudgetCore
import Foundation
import Observation
import SwiftData

/// Starea ecranului „Acasă”: rezumatul lunii curente + limitele existente (pentru editor).
/// Toată logica de calcul vine din `BudgetStore` / BudgetCore.
@MainActor @Observable
final class DashboardModel {
    private(set) var summary: MonthlyBudgetSummary?
    private(set) var candidates: [BudgetLimitCandidate] = []
    private(set) var loadError: String?

    /// Limita recurentă (în fiecare lună), dacă există.
    var recurringLimit: Money? {
        candidates.filter { $0.month == nil }.min { $0.id.uuidString < $1.id.uuidString }?.limit
    }

    /// Limita specifică lunii curente, dacă există.
    var monthOverrideLimit: Money? {
        guard let key = summary?.monthKey else { return nil }
        return candidates.filter { $0.month == key }.min { $0.id.uuidString < $1.id.uuidString }?.limit
    }

    func reload(context: ModelContext, today: Date = .now) {
        let store = BudgetStore(context: context)
        do {
            candidates = try store.totalBudgetCandidates()
            summary = try store.monthlySummary(today: today)
            loadError = nil
        } catch {
            loadError = String(localized: "Nu am putut încărca bugetul. Încearcă din nou.")
        }
    }
}
