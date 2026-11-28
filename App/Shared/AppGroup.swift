import Foundation

/// Containerul partajat între aplicație, widget-uri și App Intents.
/// Toate datele persistente trăiesc aici, ca să supraviețuiască update-urilor și să fie vizibile în extensii.
enum AppGroup {
    /// ID-ul declarat în project.yml. FROZEN — nu se schimbă.
    static let declaredIdentifier = "group.com.razvan08.budgettracker"

    /// AltStore/SideStore rescriu ID-ul la semnare (ex. adaugă Team ID) și actualizează `ALTAppGroups` în Info.plist.
    static var identifier: String {
        if let groups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String],
           let first = groups.first(where: { $0.hasPrefix(declaredIdentifier) }) ?? groups.first {
            return first
        }
        return declaredIdentifier
    }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    /// `false` doar în build-uri nesemnate de simulator/teste. Pe telefon trebuie să fie `true`.
    static var isAvailable: Bool { containerURL != nil }

    /// `<container>/Library/Application Support` — locul store-ului SwiftData și al snapshot-urilor.
    static var storageDirectory: URL {
        let base = containerURL
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = containerURL == nil
            ? base
            : base.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
