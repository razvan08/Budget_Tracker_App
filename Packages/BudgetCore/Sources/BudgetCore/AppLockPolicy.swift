import Foundation

/// Politica de blocare a aplicației (Face ID / parolă) la revenirea din fundal.
///
/// Logică pură: `now` este injectat, fără `Date()` ascuns.
public enum AppLockPolicy {
    /// Perioada de grație implicită, în secunde, în care aplicația nu se reblochează.
    public static let defaultGracePeriod: TimeInterval = 60

    /// Decide dacă aplicația trebuie blocată.
    ///
    /// - Returns: `false` dacă `isEnabled` este `false`. Altfel `true` dacă
    ///   `lastBackgroundAt == nil` (pornire la rece), dacă
    ///   `now - lastBackgroundAt >= gracePeriod` sau dacă `lastBackgroundAt > now`
    ///   (ceas dat înapoi).
    public static func shouldLock(
        isEnabled: Bool,
        lastBackgroundAt: Date?,
        now: Date,
        gracePeriod: TimeInterval = defaultGracePeriod
    ) -> Bool {
        guard isEnabled else { return false }
        guard let last = lastBackgroundAt else { return true }
        if last > now { return true }
        return now.timeIntervalSince(last) >= gracePeriod
    }
}
