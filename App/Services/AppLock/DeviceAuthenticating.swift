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

/// Abstracție peste autentificarea dispozitivului, ca logica de blocare să fie testabilă cu un fake.
protocol DeviceAuthenticating: Sendable {
    /// Starea curentă a autentificării pe dispozitiv (biometrie sau cod).
    func availability() -> DeviceAuthAvailability
    /// `false` la eșec sau anulare. Nu aruncă niciodată.
    func authenticate(reason: String) async -> Bool
}

/// Face ID / Touch ID cu fallback automat la codul telefonului (`.deviceOwnerAuthentication`).
/// Un `LAContext` nou pentru fiecare apel (un context folosit o dată rămâne „evaluat”). Nu se loghează nimic.
struct LocalDeviceAuthenticator: DeviceAuthenticating {
    init() {}

    func availability() -> DeviceAuthAvailability {
        var error: NSError?
        if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) { return .available }
        if let error, error.domain == LAError.errorDomain, error.code == LAError.passcodeNotSet.rawValue {
            return .noPasscode
        }
        return .unavailable
    }

    func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}
