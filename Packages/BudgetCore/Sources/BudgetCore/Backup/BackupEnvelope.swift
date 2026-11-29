import Foundation

/// Erori la citirea / construirea unui fișier `.budgetbackup`.
public enum BackupEnvelopeError: Error, Sendable, Equatable {
    case tooShort
    case badMagic
    case unsupportedVersion(UInt8)
    case unsupportedKDF(UInt8)
    case invalidSaltLength(Int)
    case iterationsTooLow(UInt32)
    case emptySealed
}

/// Formatul binar (fără criptare, doar încadrare) al fișierului `.budgetbackup`:
///
/// ```
/// "BTBK" | version u8 (=1) | kdf u8 (=1, PBKDF2-HMAC-SHA256) | iterations u32 BE | salt[16] | sealed…
/// ```
/// `sealed` = AES-GCM combined (nonce + ciphertext + tag), opac aici.
public struct BackupEnvelope: Sendable, Equatable {
    public static let magic = Data("BTBK".utf8)
    public static let currentVersion: UInt8 = 1
    public static let kdfPBKDF2SHA256: UInt8 = 1
    public static let defaultIterations: UInt32 = 200_000
    public static let minimumIterations: UInt32 = 100_000
    public static let saltLength = 16
    /// Lungimea antetului: 4 + 1 + 1 + 4 + 16.
    public static let headerLength = 26

    public let iterations: UInt32
    public let salt: Data
    public let sealed: Data

    /// Validează parametrii: salt de 16 bytes, `iterations >= 100_000`, `sealed` nevid.
    public init(iterations: UInt32 = BackupEnvelope.defaultIterations, salt: Data, sealed: Data) throws {
        guard salt.count == BackupEnvelope.saltLength else {
            throw BackupEnvelopeError.invalidSaltLength(salt.count)
        }
        guard iterations >= BackupEnvelope.minimumIterations else {
            throw BackupEnvelopeError.iterationsTooLow(iterations)
        }
        guard !sealed.isEmpty else { throw BackupEnvelopeError.emptySealed }
        self.iterations = iterations
        self.salt = Data(salt)
        self.sealed = Data(sealed)
    }

    /// Bytes-ii fișierului.
    public func serialized() -> Data {
        var out = Data()
        out.reserveCapacity(BackupEnvelope.headerLength + sealed.count)
        out.append(BackupEnvelope.magic)
        out.append(BackupEnvelope.currentVersion)
        out.append(BackupEnvelope.kdfPBKDF2SHA256)
        var be = iterations.bigEndian
        withUnsafeBytes(of: &be) { out.append(contentsOf: $0) }
        out.append(salt)
        out.append(sealed)
        return out
    }

    /// Citește un fișier `.budgetbackup`; aruncă `BackupEnvelopeError` pentru orice abatere.
    public static func parse(_ data: Data) throws -> BackupEnvelope {
        let bytes = [UInt8](data)
        guard bytes.count >= headerLength else { throw BackupEnvelopeError.tooShort }
        guard Array(bytes[0..<4]) == Array(magic) else { throw BackupEnvelopeError.badMagic }
        guard bytes[4] == currentVersion else { throw BackupEnvelopeError.unsupportedVersion(bytes[4]) }
        guard bytes[5] == kdfPBKDF2SHA256 else { throw BackupEnvelopeError.unsupportedKDF(bytes[5]) }
        let iterations = bytes[6..<10].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let salt = Data(bytes[10..<(10 + saltLength)])
        let sealed = Data(bytes[headerLength...])
        return try BackupEnvelope(iterations: iterations, salt: salt, sealed: sealed)
    }
}
