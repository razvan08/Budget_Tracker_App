import SwiftUI
import Testing
@testable import Budget

@Suite("LockOverlay")
struct LockOverlayTests {
    @Test("Blocarea are prioritate peste scut")
    func lockWins() {
        for phase in [ScenePhase.active, .inactive, .background] {
            #expect(LockOverlay.resolve(scenePhase: phase, isLocked: true) == .lock)
        }
    }

    @Test("Scut când nu e activă și nu e blocat")
    func shieldWhenNotActive() {
        #expect(LockOverlay.resolve(scenePhase: .inactive, isLocked: false) == .shield)
        #expect(LockOverlay.resolve(scenePhase: .background, isLocked: false) == .shield)
    }

    @Test("Nimic când e activă și deblocată")
    func noneWhenActive() {
        #expect(LockOverlay.resolve(scenePhase: .active, isLocked: false) == .none)
    }
}
