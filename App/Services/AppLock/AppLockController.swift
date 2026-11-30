import BudgetCore
import Foundation
import Observation

/// Stare și reguli pentru blocarea aplicației (opțional, oprit implicit).
///
/// Ciclul de viață (apelat din `scenePhase`):
/// - `didEnterBackground()` se cheamă DOAR pentru `.background`, nu pentru `.inactive`.
///   Prompt-ul Face ID, centrul de notificări și app switcher-ul trec aplicația prin `.inactive`,
///   deci un `didBecomeActive()` imediat după prompt nu are un `lastBackgroundAt` și nu reblochează.
/// - `didBecomeActive()` blochează dacă a trecut perioada de grație de la ultimul `.background`.
/// - Pornirea la rece: `isLocked == isEnabled`.
///
/// Ecranul blurat din app switcher e responsabilitatea UI-ului (pe `.inactive`); controllerul nu îl gestionează.
@MainActor
@Observable
final class AppLockController {
    static let enabledKey = "appLock.isEnabled"

    private(set) var isEnabled: Bool
    private(set) var isLocked: Bool

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let authenticator: any DeviceAuthenticating
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var lastBackgroundAt: Date?
    @ObservationIgnored private var isAuthenticating = false

    init(
        defaults: UserDefaults = UserDefaults(suiteName: AppGroup.identifier) ?? .standard,
        authenticator: any DeviceAuthenticating = LocalDeviceAuthenticator(),
        now: @escaping @MainActor () -> Date = { .now }
    ) {
        self.defaults = defaults
        self.authenticator = authenticator
        self.now = now
        let enabled = defaults.bool(forKey: Self.enabledKey)
        self.isEnabled = enabled
        self.isLocked = enabled
    }

    var isAvailable: Bool { authenticator.canAuthenticate() }

    func didEnterBackground() {
        lastBackgroundAt = now()
    }

    func didBecomeActive() {
        // Fără `.background` de la ultima activare (ex. revenire din prompt-ul Face ID) nu reevaluăm:
        // `AppLockPolicy` tratează `nil` ca pornire la rece (blocare), caz acoperit deja de `init`.
        guard let last = lastBackgroundAt else { return }
        isLocked = isLocked || AppLockPolicy.shouldLock(
            isEnabled: isEnabled,
            lastBackgroundAt: last,
            now: now()
        )
        lastBackgroundAt = nil
    }

    /// Cere autentificare. Un singur prompt odată: apelurile concurente întorc `false` fără prompt nou.
    @discardableResult
    func unlock() async -> Bool {
        guard isLocked else { return true }
        guard !isAuthenticating else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let ok = await authenticator.authenticate(
            reason: String(localized: "Deblochează Buget pentru a vedea datele tale.")
        )
        if ok { isLocked = false }
        return ok
    }

    /// Pornirea și oprirea cer autentificare reușită; la eșec starea rămâne neschimbată.
    /// Excepție: dacă dispozitivul nu mai poate autentifica deloc (cod șters), oprirea e permisă ca să nu rămână utilizatorul blocat.
    @discardableResult
    func setEnabled(_ on: Bool) async -> Bool {
        if on == isEnabled { return true }
        guard !isAuthenticating else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }

        let ok: Bool
        if on {
            guard authenticator.canAuthenticate() else { return false }
            ok = await authenticator.authenticate(
                reason: String(localized: "Confirmă pentru a activa blocarea aplicației.")
            )
        } else if authenticator.canAuthenticate() {
            ok = await authenticator.authenticate(
                reason: String(localized: "Confirmă pentru a dezactiva blocarea aplicației.")
            )
        } else {
            ok = true
        }
        guard ok else { return false }

        isEnabled = on
        defaults.set(on, forKey: Self.enabledKey)
        isLocked = false
        lastBackgroundAt = nil
        return true
    }
}
