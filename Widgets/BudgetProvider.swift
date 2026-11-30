import BudgetCore
import Foundation
import WidgetKit

struct BudgetEntry: TimelineEntry {
    let date: Date
    /// `nil` = fișier lipsă, corupt sau versiune necunoscută → „Deschide aplicația”.
    let snapshot: WidgetSnapshot?
    /// `appLock.isEnabled`: sumele se redactează indiferent de ecran.
    let isLocked: Bool

    /// Starea de afișare, recalculată pentru data intrării (ADR-0003).
    var state: WidgetBudgetState {
        guard let snapshot else { return .stale }
        return WidgetBudgetPresenter.state(
            monthKey: snapshot.monthKey, currency: snapshot.currency,
            spentMinor: snapshot.spentMinor, limitMinor: snapshot.limitMinor,
            at: date, calendar: .current)
    }
}

struct BudgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BudgetEntry {
        BudgetEntry.sample(at: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (BudgetEntry) -> Void) {
        completion(context.isPreview ? BudgetEntry.sample(at: .now) : Self.entries(from: .now)[0])
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<BudgetEntry>) -> Void) {
        completion(Timeline(entries: Self.entries(from: .now), policy: .atEnd))
    }

    private static func entries(from now: Date) -> [BudgetEntry] {
        let snapshot = WidgetSnapshotFile.load()
        let locked = UserDefaults(suiteName: AppGroup.identifier)?.bool(forKey: SharedKeys.appLockEnabled) ?? false
        let dates = WidgetBudgetPresenter.timelineDates(from: now, calendar: .current)
        let all = dates.map { BudgetEntry(date: $0, snapshot: snapshot, isLocked: locked) }
        return all.isEmpty ? [BudgetEntry(date: now, snapshot: snapshot, isLocked: locked)] : all
    }
}
