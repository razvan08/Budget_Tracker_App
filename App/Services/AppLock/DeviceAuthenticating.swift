import Foundation
import LocalAuthentication

/// Abstracție peste autentificarea dispozitivului, ca logica de blocare să fie testabilă cu un fake.
protocol DeviceAuthenticating: Sendable {
    /// `true` dacă dispozitivul poate autentifica proprietarul (biometrie sau cod setat).
    func canAuthenticate() -> Bool
    /// `false` la eșec sau anulare. Nu aruncă niciodată.
    func authenticate(reason: String) async -> Bool
}

/// Face ID / Touch ID cu fallback automat la codul telefonului (`.deviceOwnerAuthentication`).
/// Un `LAContext` nou pentru fiecare apel (un context folosit o dată rămâne „evaluat”). Nu se loghează nimic.
struct LocalDeviceAuthenticator: DeviceAuthenticating {
    init() {}

    func canAuthenticate() -> Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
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
