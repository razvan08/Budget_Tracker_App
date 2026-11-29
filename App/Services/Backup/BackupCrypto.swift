import BudgetCore
import CommonCrypto
import CryptoKit
import Foundation

/// Erori ale criptării / citirii unui fișier de backup.
enum BackupError: Error, Equatable, LocalizedError {
    /// Parola goală e refuzată.
    case emptyPassword
    /// Parolă greșită SAU fișier alterat/trunchiat (AES-GCM nu le poate distinge, iar noi nu le distingem intenționat).
    case wrongPasswordOrCorrupted
    /// Antet ilizibil: nu e un fișier `.budgetbackup` (magic, versiune, KDF, salt, iterații).
    case invalidFile
    /// Număr de iterații în afara intervalului acceptat.
    case invalidIterations
    case keyDerivationFailed
    case sealFailed
    /// Payload decriptat dar ilizibil (JSON invalid).
    case invalidPayload
    /// Referințe incoerente descoperite la restaurare (după `validate()`).
    case inconsistentPayload

    var errorDescription: String? {
        switch self {
        case .emptyPassword: String(localized: "Parola nu poate fi goală.")
        case .wrongPasswordOrCorrupted: String(localized: "Parolă greșită sau fișier de backup alterat.")
        case .invalidFile: String(localized: "Fișierul nu este un backup valid.")
        case .invalidIterations: String(localized: "Parametri de criptare invalizi.")
        case .keyDerivationFailed, .sealFailed: String(localized: "Criptarea a eșuat.")
        case .invalidPayload: String(localized: "Conținutul backup-ului nu poate fi citit.")
        case .inconsistentPayload: String(localized: "Backup-ul conține date incoerente.")
        }
    }
}

/// PBKDF2-HMAC-SHA256 (CommonCrypto) + AES-GCM (CryptoKit) peste `BackupEnvelope`.
/// Antetul (magic, versiune, KDF, iterații, salt) e autentificat ca date asociate AES-GCM.
/// `seal`/`open` sunt CPU-intensive (PBKDF2): apelează-le în afara main actor (ex. `Task.detached`).
enum BackupCrypto {
    static let keyLength = 32
    /// Plafon anti-DoS pentru un fișier cu antet malițios (iterațiile vin din fișier).
    static let maximumIterations: UInt32 = 2_000_000

    /// Parola e normalizată NFC (aceeași parolă tastată pe tastaturi diferite) și codificată UTF-8.
    static func deriveKey(password: String, salt: Data, iterations: UInt32) throws -> SymmetricKey {
        guard !password.isEmpty else { throw BackupError.emptyPassword }
        let passwordBytes = Array(password.precomposedStringWithCanonicalMapping.utf8)
        var derived = [UInt8](repeating: 0, count: keyLength)
        let status: Int32 = passwordBytes.withUnsafeBufferPointer { pw in
            pw.withMemoryRebound(to: Int8.self) { pw8 in
                salt.withUnsafeBytes { (saltRaw: UnsafeRawBufferPointer) in
                    derived.withUnsafeMutableBufferPointer { out in
                        CCKeyDerivationPBKDF(
                            CCPBKDFAlgorithm(kCCPBKDF2),
                            pw8.baseAddress, pw8.count,
                            saltRaw.bindMemory(to: UInt8.self).baseAddress, saltRaw.count,
                            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                            iterations,
                            out.baseAddress, out.count)
                    }
                }
            }
        }
        guard status == Int32(kCCSuccess) else { throw BackupError.keyDerivationFailed }
        return SymmetricKey(data: derived)
    }

    /// Antetul envelope-ului, identic cu prefixul lui `BackupEnvelope.serialized()` (verificat în teste).
    static func header(iterations: UInt32, salt: Data) -> Data {
        var out = Data()
        out.append(BackupEnvelope.magic)
        out.append(BackupEnvelope.currentVersion)
        out.append(BackupEnvelope.kdfPBKDF2SHA256)
        var be = iterations.bigEndian
        withUnsafeBytes(of: &be) { out.append(contentsOf: $0) }
        out.append(salt)
        return out
    }

    /// Criptează `plaintext` și întoarce bytes-ii fișierului `.budgetbackup` (salt random nou la fiecare apel).
    /// `iterations` e injectabil doar pentru teste (minimul impus de envelope rămâne 100_000).
    static func seal(_ plaintext: Data, password: String,
                     iterations: UInt32 = BackupEnvelope.defaultIterations) throws -> Data {
        guard !password.isEmpty else { throw BackupError.emptyPassword }
        guard iterations >= BackupEnvelope.minimumIterations, iterations <= maximumIterations else {
            throw BackupError.invalidIterations
        }
        var generator = SystemRandomNumberGenerator()
        let salt = Data((0..<BackupEnvelope.saltLength).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
        let key = try deriveKey(password: password, salt: salt, iterations: iterations)
        let box: AES.GCM.SealedBox
        do { box = try AES.GCM.seal(plaintext, using: key, authenticating: header(iterations: iterations, salt: salt)) } catch { throw BackupError.sealFailed }
        guard let combined = box.combined else { throw BackupError.sealFailed }
        do {
            return try BackupEnvelope(iterations: iterations, salt: salt, sealed: combined).serialized()
        } catch {
            throw BackupError.sealFailed
        }
    }

    /// Decriptează un fișier `.budgetbackup`. Parolă greșită și fișier alterat dau aceeași eroare.
    static func open(_ data: Data, password: String) throws -> Data {
        guard !password.isEmpty else { throw BackupError.emptyPassword }
        let envelope: BackupEnvelope
        do { envelope = try BackupEnvelope.parse(data) } catch { throw BackupError.invalidFile }
        guard envelope.iterations <= maximumIterations else { throw BackupError.invalidFile }
        let key = try deriveKey(password: password, salt: envelope.salt, iterations: envelope.iterations)
        do {
            let box = try AES.GCM.SealedBox(combined: envelope.sealed)
            return try AES.GCM.open(box, using: key, authenticating: header(iterations: envelope.iterations, salt: envelope.salt))
        } catch {
            throw BackupError.wrongPasswordOrCorrupted
        }
    }
}
