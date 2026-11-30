import Foundation
import Testing
@testable import BudgetCore

@Suite("AppLockPolicy")
struct AppLockPolicyTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func defaultGraceIs60() {
        #expect(AppLockPolicy.defaultGracePeriod == 60)
    }

    @Test func disabledNeverLocks() {
        #expect(!AppLockPolicy.shouldLock(isEnabled: false, lastBackgroundAt: nil, now: now))
        #expect(!AppLockPolicy.shouldLock(isEnabled: false, lastBackgroundAt: now.addingTimeInterval(-3600), now: now))
    }

    @Test func coldStartLocks() {
        #expect(AppLockPolicy.shouldLock(isEnabled: true, lastBackgroundAt: nil, now: now))
    }

    @Test func within59sDoesNotLock() {
        #expect(!AppLockPolicy.shouldLock(isEnabled: true, lastBackgroundAt: now.addingTimeInterval(-59), now: now))
    }

    @Test func exactly60sLocks() {
        #expect(AppLockPolicy.shouldLock(isEnabled: true, lastBackgroundAt: now.addingTimeInterval(-60), now: now))
    }

    @Test func clockMovedBackwardsLocks() {
        #expect(AppLockPolicy.shouldLock(isEnabled: true, lastBackgroundAt: now.addingTimeInterval(5), now: now))
    }

    @Test func zeroGraceLocksImmediately() {
        #expect(AppLockPolicy.shouldLock(isEnabled: true, lastBackgroundAt: now, now: now, gracePeriod: 0))
    }
}
