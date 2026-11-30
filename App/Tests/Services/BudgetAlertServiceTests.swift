import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@Suite("BudgetAlertContent")
struct BudgetAlertContentTests {
    private let categoryID = UUID()

    private func alert(_ threshold: Int, category: UUID?) -> BudgetAlert {
        BudgetAlert(budgetID: UUID(), categoryID: category, monthKey: "2026-03", threshold: threshold)
    }

    @Test func categoryAt80() {
        let a = alert(80, category: categoryID)
        let draft = BudgetAlertContent.make(for: a, categoryName: "Alimente")
        // Comparăm cu același lookup localizat: simulatorul din CI poate rula în engleză.
        #expect(draft.title == String(localized: "Alertă de buget"))
        let name = "Alimente"
        #expect(draft.body == String(localized: "Ai folosit \(80)% din bugetul pentru \(name)."))
        #expect(draft.identifier == a.key)
        #expect(draft.threadIdentifier == "budget-alerts")
        #expect(draft.categoryIdentifier == "BUDGET_ALERT")
    }

    @Test func categoryAt100() {
        let draft = BudgetAlertContent.make(for: alert(100, category: categoryID), categoryName: "Alimente")
        #expect(draft.title == String(localized: "Alertă de buget"))
        let name = "Alimente"
        #expect(draft.body == String(localized: "Ai depășit bugetul pentru \(name)."))
    }

    @Test func totalBudget() {
        let at80 = BudgetAlertContent.make(for: alert(80, category: nil), categoryName: nil)
        let at100 = BudgetAlertContent.make(for: alert(100, category: nil), categoryName: nil)
        #expect(at80.body == String(localized: "Ai folosit \(80)% din bugetul lunar."))
        #expect(at100.body == String(localized: "Ai depășit bugetul lunar."))
    }

    @Test func exceededBodyHasNoDigits() {
        let draft = BudgetAlertContent.make(for: alert(100, category: categoryID), categoryName: "Alimente")
        #expect(!draft.body.contains { $0.isNumber })
    }
}

private actor FakePoster: BudgetAlertPosting {
    private let authorized: Bool
    private(set) var posted: [NotificationDraft] = []

    init(authorized: Bool) { self.authorized = authorized }

    func isAuthorized() async -> Bool { authorized }
    func post(_ draft: NotificationDraft) async { posted.append(draft) }
    func count() -> Int { posted.count }
}

@MainActor
@Suite("BudgetAlertService")
struct BudgetAlertServiceTests {
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private var now: Date { Self.calendar.date(from: DateComponents(year: 2026, month: 3, day: 20, hour: 12))! }

    private func makeLedger() -> BudgetAlertLedger {
        let name = "BudgetAlertServiceTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return BudgetAlertLedger(defaults: defaults)
    }

    /// Total 100,00 lei și „Alimente” 100,00 lei, cheltuit 85,00 lei în „Alimente”: două alerte la 80%.
    private func makeContainer() throws -> ModelContainer {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let food = BudgetCategory(name: "Alimente")
        context.insert(food)
        let tx = BudgetTransaction(amountMinor: 8_500, date: now.addingTimeInterval(-86_400))
        context.insert(tx)
        tx.category = food
        try context.save()
        try BudgetStore(context: context).setRecurringTotal(Money(minorUnits: 10_000))
        try CategoryBudgetStore(context: context).setRecurring(Money(minorUnits: 10_000), categoryID: food.id)
        return container
    }

    @Test func secondEvaluationSendsNothing() async throws {
        let container = try makeContainer()
        let ledger = makeLedger()
        let poster = FakePoster(authorized: true)
        await BudgetAlertService.evaluate(
            container: container, now: now, calendar: Self.calendar, ledger: ledger, poster: poster)
        let first = await poster.count()
        #expect(first == 2)
        await BudgetAlertService.evaluate(
            container: container, now: now, calendar: Self.calendar, ledger: ledger, poster: poster)
        let second = await poster.count()
        #expect(second == 2)
        #expect(ledger.sent().count == 2)
    }

    @Test func unauthorizedMarksWithoutPosting() async throws {
        let container = try makeContainer()
        let ledger = makeLedger()
        let denied = FakePoster(authorized: false)
        await BudgetAlertService.evaluate(
            container: container, now: now, calendar: Self.calendar, ledger: ledger, poster: denied)
        let deniedCount = await denied.count()
        #expect(deniedCount == 0)
        #expect(ledger.sent().count == 2)

        let granted = FakePoster(authorized: true)
        await BudgetAlertService.evaluate(
            container: container, now: now, calendar: Self.calendar, ledger: ledger, poster: granted)
        let grantedCount = await granted.count()
        #expect(grantedCount == 0)
    }
}
