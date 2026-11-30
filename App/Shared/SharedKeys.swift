import Foundation

/// Chei UserDefaults (App Group) citite și de aplicație, și de extensii.
enum SharedKeys {
    /// Bool: blocarea cu Face ID/cod e pornită. Widget-urile redactează sumele când e `true`.
    static let appLockEnabled = "appLock.isEnabled"
}
