import Foundation
import Testing
@testable import Budget

@Suite("BudgetAlertLedger")
struct BudgetAlertLedgerTests {
    private func makeDefaults() -> (defaults: UserDefaults, name: String) {
        let name = "test-\(UUID())"
        return (UserDefaults(suiteName: name)!, name)
    }

    private func key(_ month: String, _ threshold: Int, id: UUID = UUID()) -> String {
        "\(id.uuidString)|\(month)|\(threshold)"
    }

    @Test func markSentThenSent() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let ledger = BudgetAlertLedger(defaults: defaults)
        #expect(ledger.sent().isEmpty)
        let a = key("2026-03", 80)
        let b = key("2026-03", 100)
        ledger.markSent([a], currentMonthKey: "2026-03")
        ledger.markSent([b], currentMonthKey: "2026-03")
        #expect(ledger.sent() == [a, b])
    }

    @Test func prunesKeysOlderThanThreeMonths() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let ledger = BudgetAlertLedger(defaults: defaults)
        let old = key("2026-01", 80)
        let edge = key("2026-02", 80)
        let current = key("2026-04", 100)
        ledger.markSent([old, edge], currentMonthKey: "2026-02")
        #expect(ledger.sent() == [old, edge])
        ledger.markSent([current], currentMonthKey: "2026-04")
        #expect(ledger.sent() == [edge, current])
    }

    @Test func pruneCrossesYearBoundary() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let ledger = BudgetAlertLedger(defaults: defaults)
        let dropped = key("2025-10", 80)
        let kept = key("2025-11", 80)
        ledger.markSent([dropped, kept], currentMonthKey: "2025-11")
        ledger.markSent([key("2026-01", 80)], currentMonthKey: "2026-01")
        let result = ledger.sent()
        #expect(result.contains(kept))
        #expect(!result.contains(dropped))
        #expect(result.count == 2)
    }
}
