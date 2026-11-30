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
    static let enabledKey = SharedKeys.appLockEnabled

    private(set) var isEnabled: Bool
    private(set) var isLocked: Bool
    /// Reevaluată la init și la `didBecomeActive()`; observabilă din UI.
    private(set) var isAvailable: Bool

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
        let availability = authenticator.availability()
        var enabled = defaults.bool(forKey: Self.enabledKey)
        // Cod șters cât lock-ul era activ: nu ne putem autentifica niciodată, deci dezactivăm (altfel blocaj permanent).
        if enabled && availability == .noPasscode {
            enabled = false
            defaults.set(false, forKey: Self.enabledKey)
        }
        self.isEnabled = enabled
        self.isLocked = enabled
        self.isAvailable = availability == .available
    }

    func didEnterBackground() {
        lastBackgroundAt = now()
    }

    func didBecomeActive() {
        refreshAvailability()
        // Fără `.background` de la ultima activare (ex. revenire din prompt-ul Face ID) nu reevaluăm:
        // `AppLockPolicy` tratează `nil` ca pornire la rece (blocare), caz acoperit deja de `init`.
        guard let last = lastBackgroundAt else { return }
        isLocked = isEnabled && (isLocked || AppLockPolicy.shouldLock(
            isEnabled: isEnabled,
            lastBackgroundAt: last,
            now: now()
        ))
        lastBackgroundAt = nil
    }

    /// Cere autentificare. Un singur prompt odată: apelurile concurente întorc `false` fără prompt nou.
    /// Dacă telefonul nu mai are cod, lock-ul se dezactivează și rezultatul e `true` (deblocat).
    @discardableResult
    func unlock() async -> Bool {
        refreshAvailability()
        guard isLocked else { return true }
        guard !isAuthenticating else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let ok = await authenticator.authenticate(
            reason: String(localized: "Deblochează Buget pentru a vedea datele tale.")
        )
        if ok {
            isLocked = false
            return true
        }
        // Eșecul poate veni din ștergerea codului în timpul prompt-ului.
        refreshAvailability()
        return !isLocked
    }

    /// Pornirea și oprirea cer autentificare reușită; la eșec starea rămâne neschimbată.
    /// Excepție: oprirea fără prompt DOAR când telefonul nu mai are cod (`.noPasscode`).
    /// O indisponibilitate tranzitorie (`.unavailable`) refuză, ca blocarea să nu poată fi ocolită.
    @discardableResult
    func setEnabled(_ on: Bool) async -> Bool {
        if on == isEnabled { return true }
        guard !isAuthenticating else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }

        let availability = authenticator.availability()
        isAvailable = availability == .available
        let ok: Bool
        switch (on, availability) {
        case (true, .available):
            ok = await authenticator.authenticate(
                reason: String(localized: "Confirmă pentru a activa blocarea aplicației.")
            )
        case (false, .available):
            ok = await authenticator.authenticate(
                reason: String(localized: "Confirmă pentru a dezactiva blocarea aplicației.")
            )
        case (false, .noPasscode):
            ok = true
        default:
            ok = false
        }
        guard ok else { return false }

        persistEnabled(on)
        isLocked = false
        lastBackgroundAt = nil
        return true
    }

    private func refreshAvailability() {
        let availability = authenticator.availability()
        isAvailable = availability == .available
        if isEnabled && availability == .noPasscode {
            persistEnabled(false)
            isLocked = false
        }
    }

    private func persistEnabled(_ on: Bool) {
        isEnabled = on
        defaults.set(on, forKey: Self.enabledKey)
        // Widget-urile redactează sumele cât blocarea e pornită (ADR-0003).
        WidgetSnapshotService.shared.reloadWidgetsOnly()
    }
}
