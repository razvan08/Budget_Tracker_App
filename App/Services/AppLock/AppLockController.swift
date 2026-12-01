import BudgetCore
import Foundation
import Observation
import UIKit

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
    @ObservationIgnored private let autoUnlockDelay: Duration
    @ObservationIgnored private let isApplicationActive: @MainActor () -> Bool
    @ObservationIgnored private var isAuthenticating = false
    /// Crește la fiecare evaluare nouă; o evaluare veche (anulată/atârnată) care se întoarce târziu
    /// nu mai are voie să elibereze `isAuthenticating` al celei noi.
    @ObservationIgnored private var generation = 0

    init(
        defaults: UserDefaults = UserDefaults(suiteName: AppGroup.identifier) ?? .standard,
        authenticator: any DeviceAuthenticating = LocalDeviceAuthenticator(),
        now: @escaping @MainActor () -> Date = { .now },
        autoUnlockDelay: Duration = .milliseconds(450),
        isApplicationActive: @escaping @MainActor () -> Bool = { UIApplication.shared.applicationState == .active }
    ) {
        self.autoUnlockDelay = autoUnlockDelay
        self.isApplicationActive = isApplicationActive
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

    private enum Outcome { case unlocked, cancelled, failed, busy, superseded }

    /// Cere autentificare.
    /// - `userInitiated == false` (implicit): un singur prompt odată; dacă e deja unul în curs întoarce `false` fără prompt nou.
    /// - `userInitiated == true` (butonul „Deblochează”): anulează evaluarea în curs (posibil blocată) și pornește una nouă,
    ///   ca butonul să funcționeze ÎNTOTDEAUNA.
    /// Dacă telefonul nu mai are cod, lock-ul se dezactivează și rezultatul e `true` (deblocat).
    @discardableResult
    func unlock(userInitiated: Bool = false) async -> Bool {
        let outcome = await evaluate(userInitiated: userInitiated)
        return outcome == .unlocked || !isLocked
    }

    /// Face ID automat la revenirea în foreground / lansare (inclusiv din notificare).
    /// Așteaptă ca rutarea notificării și tranziția scenei să se termine, pornește doar dacă aplicația e activă
    /// și reîncearcă o singură dată dacă sistemul a anulat evaluarea cât aplicația e încă activă și blocată.
    func autoUnlock() async {
        for attempt in 0..<2 {
            guard isLocked else { return }
            if autoUnlockDelay > .zero { try? await Task.sleep(for: autoUnlockDelay) }
            guard !Task.isCancelled, isLocked, isApplicationActive() else { return }
            let outcome = await evaluate(userInitiated: false)
            guard outcome == .cancelled, attempt == 0 else { return }
        }
    }

    private func evaluate(userInitiated: Bool) async -> Outcome {
        refreshAvailability()
        guard isLocked else { return .unlocked }
        if isAuthenticating {
            guard userInitiated else { return .busy }
            authenticator.cancel()
        }
        isAuthenticating = true
        generation += 1
        let mine = generation
        let result = await authenticator.authenticate(
            reason: String(localized: "Deblochează Buget pentru a vedea datele tale.")
        )
        if generation == mine { isAuthenticating = false }
        if result == .success {
            isLocked = false
            return .unlocked
        }
        // O evaluare înlocuită de una nouă nu mai atinge starea (cea nouă decide).
        guard generation == mine else { return .superseded }
        // Eșecul poate veni din ștergerea codului în timpul prompt-ului.
        refreshAvailability()
        if !isLocked { return .unlocked }
        return result == .cancelled ? .cancelled : .failed
    }

    /// Pornirea și oprirea cer autentificare reușită; la eșec starea rămâne neschimbată.
    /// Excepție: oprirea fără prompt DOAR când telefonul nu mai are cod (`.noPasscode`).
    /// O indisponibilitate tranzitorie (`.unavailable`) refuză, ca blocarea să nu poată fi ocolită.
    @discardableResult
    func setEnabled(_ on: Bool) async -> Bool {
        if on == isEnabled { return true }
        // Inițiat de utilizator (comutator în Setări): o evaluare în curs, posibil atârnată, se anulează
        // și este înlocuită, ca în `evaluate(userInitiated: true)`; comutatorul nu rămâne blocat.
        if isAuthenticating { authenticator.cancel() }
        isAuthenticating = true
        generation += 1
        let mine = generation
        defer { if generation == mine { isAuthenticating = false } }

        let availability = authenticator.availability()
        isAvailable = availability == .available
        let ok: Bool
        switch (on, availability) {
        case (true, .available):
            ok = await authenticator.authenticate(
                reason: String(localized: "Confirmă pentru a activa blocarea aplicației.")
            ) == .success
        case (false, .available):
            ok = await authenticator.authenticate(
                reason: String(localized: "Confirmă pentru a dezactiva blocarea aplicației.")
            ) == .success
        case (false, .noPasscode):
            ok = true
        default:
            ok = false
        }
        // Înlocuit între timp de o evaluare/comutare mai nouă: aceea decide starea.
        guard ok, generation == mine else { return false }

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
