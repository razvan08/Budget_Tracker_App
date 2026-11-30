import BudgetCore
import Foundation
import Testing
@testable import Budget

private final class FakeAuthenticator: DeviceAuthenticating, @unchecked Sendable {
    private let lock = NSLock()
    private var _result: Bool
    private var _available: Bool
    private var _calls = 0

    init(result: Bool = true, available: Bool = true) {
        _result = result
        _available = available
    }

    var calls: Int { lock.withLock { _calls } }
    func set(result: Bool) { lock.withLock { _result = result } }
    func canAuthenticate() -> Bool { lock.withLock { _available } }
    func authenticate(reason: String) async -> Bool {
        lock.withLock {
            _calls += 1
            return _result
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
        init(authResult: Bool = true, enabledPersisted: Bool = false) throws {
            defaults = try #require(UserDefaults(suiteName: suite))
            if enabledPersisted { defaults.set(true, forKey: AppLockController.enabledKey) }
            auth = FakeAuthenticator(result: authResult)
            clock = Clock()
        }

        @MainActor
        func makeController() -> AppLockController {
            let clock = clock
            return AppLockController(defaults: defaults, authenticator: auth, now: { clock.date })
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
}
