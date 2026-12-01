import Foundation
import LocalAuthentication

enum DeviceAuthAvailability: Sendable, Equatable {
    /// Se poate autentifica (biometrie sau cod).
    case available
    /// Telefonul nu mai are cod setat: autentificarea nu va mai fi posibilă niciodată până la setarea unui cod.
    case noPasscode
    /// Indisponibil din alt motiv, posibil tranzitoriu (blocat după încercări greșite, eroare de sistem).
    case unavailable
}

/// Rezultatul unei autentificări. `cancelled` = anulare de sistem/aplicație (tranziție de scenă, `invalidate()`),
/// nu o decizie a utilizatorului: merită reîncercat; `failed` include anularea de către utilizator.
enum DeviceAuthResult: Sendable, Equatable {
    case success, cancelled, failed
}

/// Abstracție peste autentificarea dispozitivului, ca logica de blocare să fie testabilă cu un fake.
protocol DeviceAuthenticating: Sendable {
    /// Starea curentă a autentificării pe dispozitiv (biometrie sau cod).
    func availability() -> DeviceAuthAvailability
    /// Nu aruncă niciodată.
    func authenticate(reason: String) async -> DeviceAuthResult
    /// Anulează evaluarea în curs (dacă există); apelul `authenticate` respectiv se termină cu `.cancelled`
    /// (sau, dacă sistemul nu mai răspunde, poate să nu se mai termine niciodată — apelantul nu trebuie să depindă de el).
    func cancel()
}

/// Face ID / Touch ID cu fallback automat la codul telefonului (`.deviceOwnerAuthentication`).
/// Un `LAContext` nou pentru fiecare apel (un context folosit o dată rămâne „evaluat”); ținem contextul curent
/// ca să-l putem invalida. Nu se loghează nimic.
final class LocalDeviceAuthenticator: DeviceAuthenticating, @unchecked Sendable {
    private let lock = NSLock()
    private var current: LAContext?

    init() {}

    func availability() -> DeviceAuthAvailability {
        var error: NSError?
        if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) { return .available }
        if let error, error.domain == LAError.errorDomain, error.code == LAError.passcodeNotSet.rawValue {
            return .noPasscode
        }
        return .unavailable
    }

    func authenticate(reason: String) async -> DeviceAuthResult {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return .failed }
        let previous = swapCurrent(context)
        previous?.invalidate()
        defer { clearCurrent(ifSameAs: context) }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return ok ? .success : .failed
        } catch let error as LAError {
            switch error.code {
            case .systemCancel, .appCancel, .notInteractive: return .cancelled
            default: return .failed
            }
        } catch {
            return .failed
        }
    }

    func cancel() {
        swapCurrent(nil)?.invalidate()
    }

    private func swapCurrent(_ new: LAContext?) -> LAContext? {
        lock.lock()
        defer { lock.unlock() }
        let old = current
        current = new
        return old
    }

    private func clearCurrent(ifSameAs context: LAContext) {
        lock.lock()
        defer { lock.unlock() }
        if current === context { current = nil }
    }
}
