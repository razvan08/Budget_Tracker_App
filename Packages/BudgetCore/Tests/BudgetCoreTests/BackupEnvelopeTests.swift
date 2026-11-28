import Testing
import Foundation
@testable import BudgetCore

@Suite struct BackupEnvelopeTests {
    let salt = Data((0..<16).map { UInt8($0) })
    let sealed = Data([1, 2, 3, 4, 5, 0xFF])

    @Test func roundTrip() throws {
        let env = try BackupEnvelope(iterations: 300_000, salt: salt, sealed: sealed)
        let bytes = env.serialized()
        #expect(Array(bytes.prefix(4)) == Array("BTBK".utf8))
        #expect(bytes[4] == 1 && bytes[5] == 1)
        #expect(Array(bytes[6..<10]) == [0x00, 0x04, 0x93, 0xE0])
        #expect(bytes.count == BackupEnvelope.headerLength + sealed.count)
        #expect(try BackupEnvelope.parse(bytes) == env)
    }

    @Test func defaults() {
        #expect(BackupEnvelope.defaultIterations == 200_000)
        #expect(BackupEnvelope.saltLength == 16)
    }

    @Test func parseWorksOnDataSlice() throws {
        let env = try BackupEnvelope(salt: salt, sealed: sealed)
        let padded = Data([9, 9, 9]) + env.serialized()
        #expect(try BackupEnvelope.parse(padded.dropFirst(3)) == env)
    }

    @Test func errors() throws {
        let good = try BackupEnvelope(salt: salt, sealed: sealed).serialized()

        #expect(throws: BackupEnvelopeError.tooShort) { try BackupEnvelope.parse(Data()) }
        #expect(throws: BackupEnvelopeError.tooShort) { try BackupEnvelope.parse(good.prefix(25)) }

        var bad = good; bad[0] = 0x58
        #expect(throws: BackupEnvelopeError.badMagic) { try BackupEnvelope.parse(bad) }

        bad = good; bad[4] = 2
        #expect(throws: BackupEnvelopeError.unsupportedVersion(2)) { try BackupEnvelope.parse(bad) }

        bad = good; bad[5] = 7
        #expect(throws: BackupEnvelopeError.unsupportedKDF(7)) { try BackupEnvelope.parse(bad) }

        bad = good; bad.replaceSubrange(6..<10, with: [0, 1, 0x86, 0x9F]) // 99_999
        #expect(throws: BackupEnvelopeError.iterationsTooLow(99_999)) { try BackupEnvelope.parse(bad) }

        #expect(throws: BackupEnvelopeError.emptySealed) { try BackupEnvelope.parse(good.prefix(26)) }
    }

    @Test func initValidation() {
        #expect(throws: BackupEnvelopeError.invalidSaltLength(15)) {
            try BackupEnvelope(salt: Data(count: 15), sealed: sealed)
        }
        #expect(throws: BackupEnvelopeError.iterationsTooLow(1)) {
            try BackupEnvelope(iterations: 1, salt: salt, sealed: sealed)
        }
        #expect(throws: BackupEnvelopeError.emptySealed) {
            try BackupEnvelope(salt: salt, sealed: Data())
        }
    }
}
