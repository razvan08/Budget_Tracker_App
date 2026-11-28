import Foundation

/// M0: probă care demonstrează că datele din App Group supraviețuiesc update-urilor prin SideStore.
/// Va fi înlocuită de store-ul SwiftData în M1 (fișierul poate rămâne ca diagnostic).
struct UpdateProbe: Codable, Equatable, Sendable {
    var counter: Int
    var firstSeenBuild: String
    var lastSeenBuild: String
    var updateCount: Int
    var updatedAt: Date
}

enum ProbeStore {
    static func fileURL(in directory: URL = AppGroup.storageDirectory) -> URL {
        directory.appending(path: "update-probe.json")
    }

    static var currentBuild: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    static func load(from url: URL = fileURL()) -> UpdateProbe? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(UpdateProbe.self, from: data)
    }

    static func save(_ probe: UpdateProbe, to url: URL = fileURL()) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(probe).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Încarcă proba și înregistrează build-ul curent (detectează un update).
    static func loadRegisteringLaunch(build: String = currentBuild, url: URL = fileURL()) -> UpdateProbe {
        var probe = load(from: url)
            ?? UpdateProbe(counter: 0, firstSeenBuild: build, lastSeenBuild: build, updateCount: 0, updatedAt: .now)
        if probe.lastSeenBuild != build {
            probe.updateCount += 1
            probe.lastSeenBuild = build
        }
        try? save(probe, to: url)
        return probe
    }
}
