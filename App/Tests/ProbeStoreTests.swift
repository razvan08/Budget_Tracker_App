import Foundation
import Testing
@testable import Budget

@Suite("ProbeStore")
struct ProbeStoreTests {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "probe-\(UUID().uuidString).json")
    }

    @Test func roundTrip() throws {
        let url = tempURL()
        let probe = UpdateProbe(counter: 7, firstSeenBuild: "0.1.0 (1)", lastSeenBuild: "0.1.0 (1)",
                                updateCount: 0, updatedAt: Date(timeIntervalSince1970: 1_700_000_000))
        try ProbeStore.save(probe, to: url)
        #expect(ProbeStore.load(from: url) == probe)
    }

    @Test func detectsUpdateAndKeepsCounter() throws {
        let url = tempURL()
        var first = ProbeStore.loadRegisteringLaunch(build: "0.1.0 (1)", url: url)
        first.counter = 42
        try ProbeStore.save(first, to: url)

        let afterUpdate = ProbeStore.loadRegisteringLaunch(build: "0.1.1 (2)", url: url)
        #expect(afterUpdate.counter == 42)
        #expect(afterUpdate.updateCount == 1)
        #expect(afterUpdate.firstSeenBuild == "0.1.0 (1)")
        #expect(afterUpdate.lastSeenBuild == "0.1.1 (2)")
    }
}
