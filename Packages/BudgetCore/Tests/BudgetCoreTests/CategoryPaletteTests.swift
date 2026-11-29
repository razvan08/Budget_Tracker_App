import Testing
import Foundation
@testable import BudgetCore

@Suite struct CategoryPaletteTests {
    @Test func stableForFixedUUID() {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
        // Valori de referință calculate independent (FNV-1a 64); dacă se schimbă, se schimbă culorile categoriilor.
        #expect(CategoryPalette.index(for: id, count: 1000) == 221)
        #expect(CategoryPalette.index(for: id, count: 10) == 1)
        let other = UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!
        #expect(CategoryPalette.index(for: other, count: 1000) == 33)
        #expect(CategoryPalette.index(for: other, count: 10) == 3)
    }

    @Test func alwaysInRange() {
        for count in [1, 2, 7, 12] {
            for _ in 0..<200 {
                let i = CategoryPalette.index(for: UUID(), count: count)
                #expect((0..<count).contains(i))
            }
        }
    }

    @Test func plausibleDistribution() {
        var buckets = [Int](repeating: 0, count: 8)
        for n in 0..<800 {
            var bytes = [UInt8](repeating: 0, count: 16)
            bytes[15] = UInt8(n & 0xff); bytes[14] = UInt8(n >> 8)
            let id = UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                                 bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
            buckets[CategoryPalette.index(for: id, count: 8)] += 1
        }
        #expect(buckets.allSatisfy { $0 > 40 })
    }
}
