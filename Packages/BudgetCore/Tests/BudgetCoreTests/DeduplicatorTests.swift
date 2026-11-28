import Foundation
import Testing
@testable import BudgetCore

@Suite("Deduplicator")
struct DeduplicatorTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let dedup = Deduplicator()

    func cand(_ n: UInt8 = 1, minor: Int64 = 4599, _ cur: Currency = .ron, merchant: String? = "lidl",
              dt: TimeInterval = 0, source: TransactionSource = .applePay) -> DedupCandidate {
        DedupCandidate(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, n)),
                       amount: Money(minorUnits: minor, currency: cur), merchantKey: merchant,
                       date: t0.addingTimeInterval(dt), source: source)
    }

    @Test func exactWindowIncludedAndJustOutsideExcluded() {
        #expect(dedup.duplicate(of: cand(1), among: [cand(2, dt: 600)]) != nil)
        #expect(dedup.duplicate(of: cand(1), among: [cand(2, dt: -600)]) != nil)
        #expect(dedup.duplicate(of: cand(1), among: [cand(2, dt: 601)]) == nil)
        #expect(Deduplicator(window: 60).duplicate(of: cand(1), among: [cand(2, dt: 61)]) == nil)
    }

    @Test func differentAmountOrCurrencyIsNotDuplicate() {
        #expect(dedup.duplicate(of: cand(1), among: [cand(2, minor: 4600)]) == nil)
        #expect(dedup.duplicate(of: cand(1), among: [cand(2, .eur)]) == nil)
    }

    @Test func merchantRules() {
        #expect(dedup.duplicate(of: cand(1), among: [cand(2, merchant: "kaufland")]) == nil)
        #expect(dedup.duplicate(of: cand(1, merchant: nil), among: [cand(2)]) != nil)
        #expect(dedup.duplicate(of: cand(1), among: [cand(2, merchant: nil)]) != nil)
        #expect(dedup.duplicate(of: cand(1), among: [cand(2, merchant: "")]) != nil)
        #expect(dedup.duplicate(of: cand(1, merchant: nil), among: [cand(2, merchant: nil)]) != nil)
    }

    @Test func excludesSameId() {
        #expect(dedup.duplicate(of: cand(1), among: [cand(1)]) == nil)
    }

    @Test func picksClosestInTime() {
        let result = dedup.duplicate(of: cand(1), among: [cand(2, dt: 300), cand(3, dt: -100), cand(4, dt: 500)])
        #expect(result?.id == cand(3).id)
    }

    @Test func tieBreaksByOrderedIdRegardlessOfInputOrder() {
        let a = cand(5, dt: 100, source: .manual), b = cand(3, dt: -100)
        #expect(dedup.duplicate(of: cand(1), among: [a, b])?.id == b.id)
        #expect(dedup.duplicate(of: cand(1), among: [b, a])?.id == b.id)
    }

    @Test func emptyListHasNoDuplicate() {
        #expect(dedup.duplicate(of: cand(1), among: []) == nil)
    }
}
