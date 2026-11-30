import Foundation
import SwiftData

/// Conținutul markerului `Budget.store.version`, scris lângă store după o deschidere reușită.
struct StoreVersionMarker: Codable, Equatable {
    var schemaVersion: String
    var appBuild: String
    var writtenAt: Date
}

/// Versiune de schemă comparabilă („1.0.0”). Un marker ilizibil/necunoscut = `nil` = tratat ca necunoscut.
struct StoreVersion: Comparable, CustomStringConvertible {
    let components: [Int]

    init(_ version: Schema.Version) { components = [version.major, version.minor, version.patch] }

    init?(_ string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        components = parts.compactMap { $0 }
    }

    var description: String { components.map(String.init).joined(separator: ".") }

    static func < (lhs: StoreVersion, rhs: StoreVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for i in 0..<count {
            let a = i < lhs.components.count ? lhs.components[i] : 0
            let b = i < rhs.components.count ? rhs.components[i] : 0
            if a != b { return a < b }
        }
        return false
    }

    static func == (lhs: StoreVersion, rhs: StoreVersion) -> Bool { !(lhs < rhs) && !(rhs < lhs) }
}

/// Categoria de retenție a unui snapshot (ADR-0004 §2a). Fiecare categorie are propria limită.
enum StoreSnapshotCategory: Equatable, Sendable {
    /// Conține `.pinned`: snapshot dinaintea unei migrări (singura cale de rollback).
    case pinned
    /// Nefixat, eticheta `premerge` (înainte de o unire de produse).
    case premerge
    /// Restul: `pre_import`, `manual`, snapshot-uri vechi fără marcaj.
    case other
}

struct StoreSnapshotInfo: Equatable {
    let url: URL
    var name: String { url.lastPathComponent }
    /// Versiunea datelor din snapshot (din marker), sau „unknown” dacă markerul lipsea.
    var version: String {
        let parts = name.components(separatedBy: "-")
        return parts.count > 2 ? String(parts[2].dropFirst()) : "unknown"
    }
    /// Snapshot fixat: conține fișierul gol `.pinned` (scris înainte ca directorul să apară sub numele final).
    var isPinned: Bool {
        FileManager.default.fileExists(atPath: url.appending(path: StoreSnapshot.pinnedMarkerName).path)
    }
    var category: StoreSnapshotCategory {
        if isPinned { return .pinned }
        return version == StoreSnapshot.premergeLabel ? .premerge : .other
    }
}

enum StoreSnapshotError: Error, LocalizedError {
    case snapshotFailed(underlying: any Error)
    case restoreFailed(underlying: any Error)
    case snapshotIncomplete

    var errorDescription: String? {
        switch self {
        case .snapshotFailed: String(localized: "Nu s-a putut crea copia de siguranță a datelor. Aplicația nu deschide datele pentru a nu le risca.")
        case .restoreFailed: String(localized: "Restaurarea copiei de siguranță a eșuat.")
        case .snapshotIncomplete: String(localized: "Copia de siguranță este incompletă.")
        }
    }
}

/// Copie de siguranță a fișierelor store-ului înainte de o migrare + marker de versiune.
/// Folosește FILE-uri brute (`Budget.store`, `-wal`, `-shm`), deci se apelează doar cât store-ul e ÎNCHIS.
/// Copierea celor trei fișiere e consistentă doar cât timp niciun alt proces (widget, intent) nu scrie în store;
/// la pornirea app-ului, înainte de `ModelContainer`, e cazul uzual. Best-effort în rest.
///
/// Retenție pe categorii (ADR-0004 §2a): fixat (`.pinned`, doar din `snapshotIfNeeded`) → ultimele 2; `premerge` → ultimele 2;
/// restul → ultimele 3 (`retentionLimit`). După crearea unui snapshot retenția rulează DOAR în categoria lui și nu
/// atinge snapshot-ul tocmai creat, deci un `forceSnapshot` nu poate șterge niciodată un snapshot fixat.
struct StoreSnapshot {
    /// Limita categoriei `other` (pre_import, manual, fără marcaj).
    static let retentionLimit = 3
    /// Limita categoriei `premerge`.
    static let premergeRetentionLimit = 2
    /// Limita categoriei fixate: 2, ca rollback-ul V1 să supraviețuiască unei restaurări manuale urmate de un snapshot
    /// `unknown` (al doilea fixat). Un fixat vechi se evacuează doar la al 3-lea fixat nou și complet.
    static let pinnedRetentionLimit = 2
    static let premergeLabel = "premerge"
    static let pinnedMarkerName = ".pinned"
    static let snapshotsDirectoryName = "Snapshots"

    let storeURL: URL
    private let fileManager: FileManager
    private let now: () -> Date
    private let appBuild: String

    init(storeURL: URL, fileManager: FileManager = .default, now: @escaping () -> Date = Date.init,
         appBuild: String = StoreSnapshot.currentAppBuild) {
        self.storeURL = storeURL
        self.fileManager = fileManager
        self.now = now
        self.appBuild = appBuild
    }

    static var currentAppBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
    }

    // MARK: - Căi

    private var directory: URL { storeURL.deletingLastPathComponent() }
    var snapshotsDirectory: URL { directory.appending(path: Self.snapshotsDirectoryName, directoryHint: .isDirectory) }
    var markerURL: URL { URL(fileURLWithPath: storeURL.path + ".version") }
    private var storeFileURLs: [URL] {
        [storeURL, URL(fileURLWithPath: storeURL.path + "-wal"), URL(fileURLWithPath: storeURL.path + "-shm")]
    }

    // MARK: - Marker

    func readMarker() -> StoreVersionMarker? {
        guard let data = try? Data(contentsOf: markerURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(StoreVersionMarker.self, from: data)
    }

    func writeMarker(version: Schema.Version) throws {
        let marker = StoreVersionMarker(schemaVersion: StoreVersion(version).description, appBuild: appBuild, writtenAt: now())
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(marker).write(to: markerURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: - Snapshot

    /// Store inexistent → nimic. Marker lipsă/ilizibil sau mai vechi decât `currentVersion` → snapshot.
    /// Orice eșec aruncă `snapshotFailed`: apelantul NU trebuie să deschidă store-ul.
    /// Dacă există deja un snapshot pentru aceeași versiune sursă (markerul nu a avansat, ex. migrare eșuată
    /// urmată de „Reîncearcă”), se REFOLOSEȘTE: o copie nouă ar putea porni dintr-un store deja alterat.
    /// Snapshot-ul de dinaintea unei migrări e FIXAT (`.pinned`) și nu mai e evacuat de uniri/importuri; dacă cel
    /// refolosit vine dintr-o versiune fără marcaj, i se adaugă marcajul (best-effort).
    @discardableResult
    func snapshotIfNeeded(currentVersion: Schema.Version) throws -> StoreSnapshotInfo? {
        guard fileManager.fileExists(atPath: storeURL.path) else { return nil }
        let previous = readMarker().flatMap { StoreVersion($0.schemaVersion) }
        if let previous, previous >= StoreVersion(currentVersion) { return nil }
        let label = previous?.description ?? "unknown"
        if let existing = snapshots().last(where: { $0.version == label }) {
            if !existing.isPinned {
                // Fail-closed: un snapshot de migrare nefixat ar putea fi evacuat, deci eroarea se propagă.
                do {
                    try Data().write(to: existing.url.appending(path: Self.pinnedMarkerName),
                                     options: [.completeFileProtectionUntilFirstUserAuthentication])
                } catch {
                    throw StoreSnapshotError.snapshotFailed(underlying: error)
                }
            }
            return existing
        }
        return try createSnapshot(label: label, pinned: true)
    }

    /// Snapshot forțat (ex. înainte de un import de backup), indiferent de marker. Store inexistent → `nil`
    /// (nu e nimic de protejat). `label` e sanitizat (doar litere/cifre/`.`; restul `_`), deoarece numele
    /// directorului folosește `-` ca separator. NU fixează niciodată; intră în retenția categoriei sale
    /// (`premerge` → 2, restul → `retentionLimit`) și nu poate evacua un snapshot fixat.
    /// Același avertisment ca la restul clasei: copiază fișiere brute; apelantul trebuie să fi salvat contextul.
    @discardableResult
    func forceSnapshot(label: String) throws -> StoreSnapshotInfo? {
        guard fileManager.fileExists(atPath: storeURL.path) else { return nil }
        let safe = String(label.unicodeScalars.map { scalar -> Character in
            (scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == ".")) ? Character(scalar) : "_"
        })
        return try createSnapshot(label: safe.isEmpty ? "manual" : safe, pinned: false)
    }

    /// Snapshot-urile existente, de la cel mai vechi la cel mai nou (numele încep cu timestamp UTC).
    func snapshots() -> [StoreSnapshotInfo] {
        let urls = (try? fileManager.contentsOfDirectory(at: snapshotsDirectory, includingPropertiesForKeys: [.isDirectoryKey],
                                                         options: [.skipsHiddenFiles])) ?? []
        return urls
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { StoreSnapshotInfo(url: $0) }
    }

    func latestSnapshot() -> StoreSnapshotInfo? { snapshots().last }

    /// Copiază înapoi fișierele din snapshot (doar manual/teste); copiază doar fișierele store, deci marcajul
    /// `.pinned` nu ajunge în locația live. Fișierele store absente din snapshot
    /// (ex. `-wal`) se șterg din locația live, ca să nu rămână un WAL străin. Șterge markerul, deci
    /// următoarea deschidere face din nou snapshot. Nu e atomic față de un crash exact între pași.
    func restore(snapshot: StoreSnapshotInfo) throws {
        let stage = directory.appending(path: ".restore-\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            try fileManager.createDirectory(at: stage, withIntermediateDirectories: false)
            defer { try? fileManager.removeItem(at: stage) }
            for live in storeFileURLs {
                let source = snapshot.url.appending(path: live.lastPathComponent)
                if fileManager.fileExists(atPath: source.path) {
                    try fileManager.copyItem(at: source, to: stage.appending(path: live.lastPathComponent))
                }
            }
            guard fileManager.fileExists(atPath: stage.appending(path: storeURL.lastPathComponent).path) else {
                throw StoreSnapshotError.snapshotIncomplete
            }
            for live in storeFileURLs {
                let staged = stage.appending(path: live.lastPathComponent)
                let liveExists = fileManager.fileExists(atPath: live.path)
                if fileManager.fileExists(atPath: staged.path) {
                    if liveExists { _ = try fileManager.replaceItemAt(live, withItemAt: staged) }
                    else { try fileManager.moveItem(at: staged, to: live) }
                } else if liveExists {
                    try fileManager.removeItem(at: live)
                }
            }
            if fileManager.fileExists(atPath: markerURL.path) { try fileManager.removeItem(at: markerURL) }
        } catch let error as StoreSnapshotError {
            throw error
        } catch {
            throw StoreSnapshotError.restoreFailed(underlying: error)
        }
    }

    // MARK: - Intern

    private func createSnapshot(label: String, pinned: Bool) throws -> StoreSnapshotInfo {
        let root = snapshotsDirectory
        let temp = root.appending(path: ".tmp-\(UUID().uuidString)", directoryHint: .isDirectory)
        let info: StoreSnapshotInfo
        do {
            try StoreLocator.ensureDirectory(root, fileManager: fileManager)
            try fileManager.createDirectory(at: temp, withIntermediateDirectories: false)
            for source in storeFileURLs where fileManager.fileExists(atPath: source.path) {
                let copy = temp.appending(path: source.lastPathComponent)
                try fileManager.copyItem(at: source, to: copy)
                try? fileManager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                               ofItemAtPath: copy.path)
            }
            // Marcajul se scrie în directorul temporar, ÎNAINTE de `moveItem`: snapshot-ul apare pe disc fixat sau deloc.
            if pinned { try Data().write(to: temp.appending(path: Self.pinnedMarkerName),
                                             options: [.completeFileProtectionUntilFirstUserAuthentication]) }
            let base = "\(Self.timestamp(now()))-v\(label)"
            var destination = root.appending(path: base, directoryHint: .isDirectory)
            var attempt = 2
            while fileManager.fileExists(atPath: destination.path) {
                destination = root.appending(path: "\(base)-\(attempt)", directoryHint: .isDirectory)
                attempt += 1
            }
            try fileManager.moveItem(at: temp, to: destination)
            info = StoreSnapshotInfo(url: destination)
        } catch {
            try? fileManager.removeItem(at: temp)
            throw StoreSnapshotError.snapshotFailed(underlying: error)
        }
        // Retenția e best-effort, rulează doar în categoria noului snapshot și nu îl atinge niciodată pe acesta
        // (nici cu ceas dat înapoi): păstrăm cele mai noi `limit - 1` dintre celelalte din aceeași categorie.
        let category: StoreSnapshotCategory = pinned ? .pinned : (label == Self.premergeLabel ? .premerge : .other)
        let limit = Self.limit(for: category)
        let others = snapshots().filter { $0.url != info.url && $0.category == category }
        for old in others.dropLast(max(limit - 1, 0)) { try? fileManager.removeItem(at: old.url) }
        return info
    }

    private static func limit(for category: StoreSnapshotCategory) -> Int {
        switch category {
        case .pinned: pinnedRetentionLimit
        case .premerge: premergeRetentionLimit
        case .other: retentionLimit
        }
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}
