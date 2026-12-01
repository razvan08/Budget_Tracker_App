import BudgetCore
import Foundation
import Testing
@testable import Budget

private final class FakeAuthenticator: DeviceAuthenticating, @unchecked Sendable {
    /// Scenariul pentru apelul următor.
    enum Script: Sendable {
        /// Întoarce `result` (după `delay`, dacă e setat).
        case answer(DeviceAuthResult)
        /// Atârnă până la `cancel()`, apoi întoarce `.cancelled`.
        case hangUntilCancel
        /// Atârnă „pentru totdeauna”, ignorând `cancel()` (sistem care nu mai răspunde).
        case hangForever
    }

    private struct CallWaiter {
        let id: UUID
        let target: Int
        let continuation: CheckedContinuation<Bool, Never>
    }

    private let lock = NSLock()
    private var _result: DeviceAuthResult
    private var _availability: DeviceAuthAvailability
    private var _delay = false
    private var _calls = 0
    private var _cancels = 0
    private var _active = 0
    private var _maxActive = 0
    private var _scripts: [Script] = []
    /// Apeluri `hangUntilCancel` deja înregistrate, în așteptarea lui `cancel()`.
    private var _waiters: [CheckedContinuation<Void, Never>] = []
    /// Fiecare apel `hangUntilCancel` primește un bilet la pornire; `cancel()` anulează toate biletele emise până atunci,
    /// chiar dacă apelul nu și-a înregistrat încă continuarea (fără cursă între `cancel()` și înregistrare).
    private var _nextTicket = 0
    private var _cancelFloor = 0
    private var _callWaiters: [CallWaiter] = []

    init(result: Bool = true, availability: DeviceAuthAvailability = .available, delay: Bool = false) {
        _result = result ? .success : .failed
        _availability = availability
        _delay = delay
    }

    var calls: Int { lock.withLock { _calls } }
    var cancels: Int { lock.withLock { _cancels } }
    var maxConcurrent: Int { lock.withLock { _maxActive } }
    func set(result: Bool) { lock.withLock { _result = result ? .success : .failed } }
    func set(availability: DeviceAuthAvailability) { lock.withLock { _availability = availability } }
    /// Scenarii consumate în ordine, câte unul per apel; după epuizare se folosește `result`.
    func enqueue(_ scripts: Script...) { lock.withLock { _scripts.append(contentsOf: scripts) } }
    func availability() -> DeviceAuthAvailability { lock.withLock { _availability } }

    /// Așteaptă (fără polling) ca cel puțin `n` apeluri `authenticate` să fi început; `false` la expirarea timpului de siguranță.
    func waitForCalls(_ n: Int, timeout: Duration = .seconds(10)) async -> Bool {
        let id = UUID()
        let timer = Task { [self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            let expired: CheckedContinuation<Bool, Never>? = lock.withLock {
                guard let i = _callWaiters.firstIndex(where: { $0.id == id }) else { return nil }
                return _callWaiters.remove(at: i).continuation
            }
            expired?.resume(returning: false)
        }
        let started = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            let immediate = lock.withLock { () -> Bool in
                if _calls >= n { return true }
                _callWaiters.append(CallWaiter(id: id, target: n, continuation: c))
                return false
            }
            if immediate { c.resume(returning: true) }
        }
        timer.cancel()
        return started
    }

    func cancel() {
        let waiters: [CheckedContinuation<Void, Never>] = lock.withLock {
            _cancels += 1
            _cancelFloor = _nextTicket
            defer { _waiters = [] }
            return _waiters
        }
        for w in waiters { w.resume() }
    }

    func authenticate(reason: String) async -> DeviceAuthResult {
        let (script, delay, ticket, ready): (Script?, Bool, Int, [CheckedContinuation<Bool, Never>]) = lock.withLock {
            _calls += 1
            _active += 1
            _maxActive = max(_maxActive, _active)
            let script = _scripts.isEmpty ? nil : _scripts.removeFirst()
            var ticket = -1
            if case .hangUntilCancel = script {
                ticket = _nextTicket
                _nextTicket += 1
            }
            let satisfied = _callWaiters.filter { _calls >= $0.target }
            _callWaiters.removeAll { _calls >= $0.target }
            return (script, _delay, ticket, satisfied.map(\.continuation))
        }
        for c in ready { c.resume(returning: true) }
        defer { lock.withLock { _active -= 1 } }
        switch script {
        case .hangUntilCancel:
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                let alreadyCancelled = lock.withLock { () -> Bool in
                    if ticket < _cancelFloor { return true }
                    _waiters.append(c)
                    return false
                }
                if alreadyCancelled { c.resume() }
            }
            return .cancelled
        case .hangForever:
            // `Task.cancel()` al apelantului îl eliberează (curățare în teste), altfel nu răspunde niciodată.
            try? await Task.sleep(for: .seconds(3600))
            return .cancelled
        case .answer(let r):
            return r
        case nil:
            if delay { try? await Task.sleep(for: .milliseconds(50)) }
            return lock.withLock { _result }
        }
    }
}

@MainActor
private final class Clock {
    var date = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(_ seconds: TimeInterval) { date.addTimeInterval(seconds) }
}

@MainActor
@Suite("AppLockController", .serialized)
struct AppLockControllerTests {
    private struct Env {
        let suite = "AppLockControllerTests.\(UUID().uuidString)"
        let defaults: UserDefaults
        let auth: FakeAuthenticator
        let clock: Clock

        @MainActor
        init(
            authResult: Bool = true,
            enabledPersisted: Bool = false,
            availability: DeviceAuthAvailability = .available,
            delay: Bool = false
        ) throws {
            defaults = try #require(UserDefaults(suiteName: suite))
            if enabledPersisted { defaults.set(true, forKey: AppLockController.enabledKey) }
            auth = FakeAuthenticator(result: authResult, availability: availability, delay: delay)
            clock = Clock()
        }

        @MainActor
        func makeController() -> AppLockController {
            let clock = clock
            return AppLockController(
                defaults: defaults, authenticator: auth, now: { clock.date },
                autoUnlockDelay: .zero, isApplicationActive: { true })
        }

        func cleanUp() { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
    }

    @Test("Implicit dezactivat: nu se blochează niciodată")
    func disabledByDefault() throws {
        let env = try Env()
        defer { env.cleanUp() }
        let c = env.makeController()
        #expect(!c.isEnabled)
        #expect(!c.isLocked)
        c.didEnterBackground()
        env.clock.advance(3600)
        c.didBecomeActive()
        #expect(!c.isLocked)
    }

    @Test("setEnabled cu autentificare reușită: activ și persistat")
    func enableSucceeds() async throws {
        let env = try Env()
        defer { env.cleanUp() }
        let c = env.makeController()
        let ok = await c.setEnabled(true)
        #expect(ok)
        #expect(c.isEnabled)
        #expect(!c.isLocked)
        #expect(env.defaults.bool(forKey: AppLockController.enabledKey))
    }

    @Test("setEnabled cu autentificare eșuată: neschimbat")
    func enableFails() async throws {
        let env = try Env(authResult: false)
        defer { env.cleanUp() }
        let c = env.makeController()
        let ok = await c.setEnabled(true)
        #expect(!ok)
        #expect(!c.isEnabled)
        #expect(!env.defaults.bool(forKey: AppLockController.enabledKey))
    }

    @Test("Dezactivarea eșuată lasă blocarea activă")
    func disableFails() async throws {
        let env = try Env(authResult: false, enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        let ok = await c.setEnabled(false)
        #expect(!ok)
        #expect(c.isEnabled)
        #expect(env.defaults.bool(forKey: AppLockController.enabledKey))
    }

    @Test("Background 30 s: nu blochează")
    func shortBackground() async throws {
        let env = try Env()
        defer { env.cleanUp() }
        let c = env.makeController()
        await c.setEnabled(true)
        c.didEnterBackground()
        env.clock.advance(30)
        c.didBecomeActive()
        #expect(!c.isLocked)
    }

    @Test("Background 61 s: blochează")
    func longBackground() async throws {
        let env = try Env()
        defer { env.cleanUp() }
        let c = env.makeController()
        await c.setEnabled(true)
        c.didEnterBackground()
        env.clock.advance(61)
        c.didBecomeActive()
        #expect(c.isLocked)
    }

    @Test("didBecomeActive după prompt (fără background) nu reblochează")
    func activeAfterPromptDoesNotRelock() async throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        #expect(await c.unlock())
        env.clock.advance(600)
        c.didBecomeActive()
        #expect(!c.isLocked)
    }

    @Test("unlock reușit deblochează")
    func unlockSucceeds() async throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        #expect(c.isLocked)
        #expect(await c.unlock())
        #expect(!c.isLocked)
    }

    @Test("unlock eșuat rămâne blocat")
    func unlockFails() async throws {
        let env = try Env(authResult: false, enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        #expect(!(await c.unlock()))
        #expect(c.isLocked)
        env.auth.set(result: true)
        #expect(await c.unlock())
        #expect(!c.isLocked)
    }

    @Test("Init cu enabled persistat pornește blocat")
    func persistedEnabledStartsLocked() throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        #expect(c.isEnabled)
        #expect(c.isLocked)
    }

    @Test("unlock fără cod pe telefon: deblocat și dezactivat")
    func unlockWithoutPasscodeDisables() async throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        #expect(c.isLocked)
        env.auth.set(availability: .noPasscode)
        #expect(await c.unlock())
        #expect(!c.isLocked)
        #expect(!c.isEnabled)
        #expect(!env.defaults.bool(forKey: AppLockController.enabledKey))
        #expect(env.auth.calls == 0)
    }

    @Test("didBecomeActive fără cod dezactivează lock-ul")
    func becomeActiveWithoutPasscodeDisables() async throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        env.auth.set(availability: .noPasscode)
        c.didBecomeActive()
        #expect(!c.isEnabled)
        #expect(!c.isLocked)
        #expect(!c.isAvailable)
    }

    @Test("Init enabled fără cod: nu rămâne blocat")
    func initEnabledWithoutPasscode() throws {
        let env = try Env(enabledPersisted: true, availability: .noPasscode)
        defer { env.cleanUp() }
        let c = env.makeController()
        #expect(!c.isLocked)
        #expect(!c.isEnabled)
        #expect(!env.defaults.bool(forKey: AppLockController.enabledKey))
    }

    @Test("setEnabled(false) cu eroare tranzitorie: refuzat")
    func disableWhileTransientlyUnavailable() async throws {
        let env = try Env(enabledPersisted: true, availability: .unavailable)
        defer { env.cleanUp() }
        let c = env.makeController()
        #expect(!(await c.setEnabled(false)))
        #expect(c.isEnabled)
        #expect(c.isLocked)
        #expect(env.auth.calls == 0)
    }

    @Test("setEnabled(false) fără cod: permis fără prompt")
    func disableWithoutPasscode() async throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        env.auth.set(availability: .noPasscode)
        #expect(await c.setEnabled(false))
        #expect(!c.isEnabled)
        #expect(env.auth.calls == 0)
    }

    @Test("setEnabled(true) fără cod: false")
    func enableWithoutPasscode() async throws {
        let env = try Env(availability: .noPasscode)
        defer { env.cleanUp() }
        let c = env.makeController()
        #expect(!(await c.setEnabled(true)))
        #expect(!c.isEnabled)
        #expect(!c.isAvailable)
    }

    @Test("unlock concurent: un singur prompt")
    func concurrentUnlockSinglePrompt() async throws {
        let env = try Env(enabledPersisted: true, delay: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        async let a = c.unlock()
        async let b = c.unlock()
        let results = await [a, b]
        #expect(env.auth.calls == 1)
        #expect(results.filter { $0 }.count == 1)
        #expect(!c.isLocked)
    }

    @Test("Evaluare atârnată (ignoră cancel) + tap pe Deblochează: se deblochează")
    func hungEvaluationThenUserTap() async throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        env.auth.enqueue(.hangForever)
        let hung = Task { await c.unlock() }
        defer { hung.cancel() }  // și la un #expect eșuat: eliberează task-ul atârnat
        #expect(await env.auth.waitForCalls(1))
        // Fără cerere de la utilizator, un apel concurent nu pornește nimic.
        #expect(!(await c.unlock()))
        #expect(env.auth.calls == 1)
        // Tap pe buton: anulează și pornește una nouă (rezultat implicit: succes).
        #expect(await c.unlock(userInitiated: true))
        #expect(env.auth.cancels == 1)
        #expect(env.auth.calls == 2)
        #expect(!c.isLocked)
    }

    @Test("setEnabled cu evaluare atârnată: anulează evaluarea și comută")
    func setEnabledWithHungEvaluation() async throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        env.auth.enqueue(.hangForever)
        let hung = Task { await c.unlock() }
        defer { hung.cancel() }
        #expect(await env.auth.waitForCalls(1))
        let ok = await c.setEnabled(false)
        #expect(ok)
        #expect(env.auth.cancels == 1)
        #expect(env.auth.calls == 2)
        #expect(!c.isEnabled)
        #expect(!c.isLocked)
        #expect(!env.defaults.bool(forKey: AppLockController.enabledKey))
    }

    @Test("Tap pe Deblochează anulează prompt-ul în curs; niciodată două simultan")
    func userTapCancelsPendingPrompt() async throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        env.auth.enqueue(.hangUntilCancel)
        let first = Task { await c.unlock() }
        defer { env.auth.cancel() }  // eliberează un apel rămas atârnat dacă un #expect eșuează
        #expect(await env.auth.waitForCalls(1))
        #expect(await c.unlock(userInitiated: true))
        _ = await first.value
        #expect(env.auth.maxConcurrent == 1)
        #expect(!c.isLocked)
    }

    @Test("Evaluarea veche anulată nu eliberează starea celei noi")
    func staleEvaluationDoesNotClobber() async throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        env.auth.enqueue(.hangUntilCancel, .hangUntilCancel)
        let first = Task { await c.unlock() }
        defer { env.auth.cancel() }
        #expect(await env.auth.waitForCalls(1))
        let second = Task { await c.unlock(userInitiated: true) }
        #expect(await env.auth.waitForCalls(2))
        // Prima s-a întors (anulată); a doua încă rulează: un apel nou fără cerere de utilizator rămâne „busy”.
        _ = await first.value
        let calls = env.auth.calls
        #expect(!(await c.unlock()))
        #expect(env.auth.calls == calls)
        env.auth.cancel()
        _ = await second.value
        #expect(c.isLocked)
    }

    @Test("autoUnlock: anulare de sistem => o singură reîncercare, apoi deblocat")
    func autoUnlockRetriesOnceAfterCancel() async throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        env.auth.enqueue(.answer(.cancelled))
        await c.autoUnlock()
        #expect(env.auth.calls == 2)
        #expect(!c.isLocked)
    }

    @Test("autoUnlock: două anulări => doar o reîncercare, rămâne blocat")
    func autoUnlockRetriesOnlyOnce() async throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        env.auth.enqueue(.answer(.cancelled), .answer(.cancelled), .answer(.cancelled))
        await c.autoUnlock()
        #expect(env.auth.calls == 2)
        #expect(c.isLocked)
    }

    @Test("autoUnlock: anulare de utilizator (eșec) nu se reîncearcă")
    func autoUnlockNoRetryOnUserFailure() async throws {
        let env = try Env(authResult: false, enabledPersisted: true)
        defer { env.cleanUp() }
        let c = env.makeController()
        await c.autoUnlock()
        #expect(env.auth.calls == 1)
        #expect(c.isLocked)
    }

    @Test("autoUnlock: nu pornește cât aplicația nu e activă")
    func autoUnlockSkipsWhenInactive() async throws {
        let env = try Env(enabledPersisted: true)
        defer { env.cleanUp() }
        let c = AppLockController(
            defaults: env.defaults, authenticator: env.auth,
            autoUnlockDelay: .zero, isApplicationActive: { false })
        await c.autoUnlock()
        #expect(env.auth.calls == 0)
        #expect(c.isLocked)
    }
}
