import Foundation
import SwiftData
import Testing
@testable import Budget

/// Director temporar unic, șters la final (și la eșec).
func withTempDirectory<T>(_ body: (URL) throws -> T) throws -> T {
    let dir = FileManager.default.temporaryDirectory.appending(path: "budget-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    return try body(dir)
}

/// Ceas controlabil pentru teste.
final class TestClock {
    var current: Date
    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) { current = start }
    func advance(_ seconds: TimeInterval) { current.addTimeInterval(seconds) }
}

@Suite("StoreSnapshot")
struct StoreSnapshotTests {
    private let current = Schema.Version(1, 0, 0)

    private func makeSnapshot(in dir: URL, clock: TestClock = TestClock()) -> StoreSnapshot {
        StoreSnapshot(storeURL: StoreLocator.storeURL(in: dir), now: { clock.current }, appBuild: "42")
    }

    /// Fișiere false (nu SQLite): snapshot-ul lucrează pe octeți.
    @discardableResult
    private func writeFakeStore(in dir: URL, content: String = "A", wal: Bool = true, shm: Bool = true) throws -> URL {
        let url = StoreLocator.storeURL(in: dir)
        try Data("store-\(content)".utf8).write(to: url)
        if wal { try Data("wal-\(content)".utf8).write(to: URL(fileURLWithPath: url.path + "-wal")) }
        if shm { try Data("shm-\(content)".utf8).write(to: URL(fileURLWithPath: url.path + "-shm")) }
        return url
    }

    private func fileNames(_ info: StoreSnapshotInfo) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: info.url.path).sorted()
    }

    @Test func noStoreMeansNoSnapshot() throws {
        try withTempDirectory { (dir: URL) throws in
            let snapshot = makeSnapshot(in: dir)
            #expect(try snapshot.snapshotIfNeeded(currentVersion: current) == nil)
            #expect(snapshot.snapshots().isEmpty)
            #expect(!FileManager.default.fileExists(atPath: snapshot.snapshotsDirectory.path))
        }
    }

    @Test func missingMarkerSnapshotsAllExistingFiles() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let info = try #require(try makeSnapshot(in: dir).snapshotIfNeeded(currentVersion: current))
            #expect(try fileNames(info) == [".pinned", "Budget.store", "Budget.store-shm", "Budget.store-wal"])
            #expect(info.version == "unknown")
            #expect(try String(contentsOf: info.url.appending(path: "Budget.store"), encoding: .utf8) == "store-A")
        }
    }

    @Test func snapshotCopiesOnlyFilesThatExist() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir, wal: false, shm: false)
            let info = try #require(try makeSnapshot(in: dir).snapshotIfNeeded(currentVersion: current))
            #expect(try fileNames(info) == [".pinned", "Budget.store"])
        }
    }

    @Test func currentMarkerMeansNoSnapshot() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let snapshot = makeSnapshot(in: dir)
            try snapshot.writeMarker(version: current)
            #expect(try snapshot.snapshotIfNeeded(currentVersion: current) == nil)
            #expect(snapshot.snapshots().isEmpty)
            let marker = try #require(snapshot.readMarker())
            #expect(marker.schemaVersion == "1.0.0" && marker.appBuild == "42")
        }
    }

    @Test func olderMarkerTriggersSnapshotLabelledWithOldVersion() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let snapshot = makeSnapshot(in: dir)
            try snapshot.writeMarker(version: Schema.Version(0, 9, 0))
            let info = try #require(try snapshot.snapshotIfNeeded(currentVersion: current))
            #expect(info.version == "0.9.0")
            #expect(info.name.hasSuffix("-v0.9.0"))
        }
    }

    @Test func corruptMarkerIsTreatedAsUnknown() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let snapshot = makeSnapshot(in: dir)
            try Data("not json".utf8).write(to: snapshot.markerURL)
            #expect(try snapshot.snapshotIfNeeded(currentVersion: current) != nil)
        }
    }

    /// Creează `count` snapshot-uri forțate cu eticheta dată, la câte 60 s distanță; întoarce numele în ordinea creării.
    private func forceMany(_ label: String, count: Int, snapshot: StoreSnapshot, clock: TestClock) throws -> [String] {
        var names: [String] = []
        for _ in 0..<count {
            names.append(try #require(try snapshot.forceSnapshot(label: label)).name)
            clock.advance(60)
        }
        return names
    }

    @Test func otherCategoryKeepsNewestThree() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let clock = TestClock()
            let snapshot = makeSnapshot(in: dir, clock: clock)
            let created = try forceMany("manual", count: 5, snapshot: snapshot, clock: clock)
            #expect(snapshot.snapshots().map { $0.name } == Array(created.suffix(3)))
            #expect(snapshot.snapshots().allSatisfy { $0.category == .other && !$0.isPinned })
        }
    }

    @Test func premergeCategoryKeepsNewestTwo() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let clock = TestClock()
            let snapshot = makeSnapshot(in: dir, clock: clock)
            let created = try forceMany("premerge", count: 5, snapshot: snapshot, clock: clock)
            #expect(snapshot.snapshots().map { $0.name } == Array(created.suffix(2)))
            #expect(snapshot.snapshots().allSatisfy { $0.category == .premerge && !$0.isPinned })
        }
    }

    @Test func exactlyTwoPremergeAndThreeOtherCoexist() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let clock = TestClock()
            let snapshot = makeSnapshot(in: dir, clock: clock)
            for _ in 0..<4 {
                _ = try forceMany("premerge", count: 1, snapshot: snapshot, clock: clock)
                _ = try forceMany("pre-import", count: 1, snapshot: snapshot, clock: clock)
            }
            _ = try forceMany("manual", count: 2, snapshot: snapshot, clock: clock)
            let all = snapshot.snapshots()
            #expect(all.filter { $0.category == .premerge }.count == 2)
            #expect(all.filter { $0.category == .other }.count == 3)
            #expect(all.filter { $0.category == .pinned }.isEmpty)
        }
    }

    @Test func pinnedSnapshotSurvivesFivePremergeAndFiveImportSnapshots() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir, content: "ORIGINAL")
            let clock = TestClock()
            let snapshot = makeSnapshot(in: dir, clock: clock)
            try snapshot.writeMarker(version: Schema.Version(1, 0, 0))
            let pinned = try #require(try snapshot.snapshotIfNeeded(currentVersion: Schema.Version(2, 0, 0)))
            #expect(pinned.isPinned && pinned.category == .pinned && pinned.version == "1.0.0")
            clock.advance(60)
            _ = try forceMany("premerge", count: 5, snapshot: snapshot, clock: clock)
            _ = try forceMany("pre-import", count: 5, snapshot: snapshot, clock: clock)

            #expect(snapshot.snapshots().contains(pinned))
            #expect(snapshot.snapshots().filter { $0.isPinned } == [pinned])
            #expect(try String(contentsOf: pinned.url.appending(path: "Budget.store"), encoding: .utf8) == "store-ORIGINAL")
            #expect(snapshot.snapshots().count == 1 + 2 + 3)
        }
    }

    @Test func forceSnapshotNeverPins() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let snapshot = makeSnapshot(in: dir)
            for label in ["premerge", "pre-import", "manual"] {
                let info = try #require(try snapshot.forceSnapshot(label: label))
                #expect(!info.isPinned)
                #expect(!FileManager.default.fileExists(atPath: info.url.appending(path: ".pinned").path))
            }
        }
    }

    @Test func thirdPinnedSnapshotEvictsTheOldestPinnedOne() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let clock = TestClock()
            let snapshot = makeSnapshot(in: dir, clock: clock)
            try snapshot.writeMarker(version: Schema.Version(1, 0, 0))
            let first = try #require(try snapshot.snapshotIfNeeded(currentVersion: Schema.Version(2, 0, 0)))
            clock.advance(60)
            let other = try #require(try snapshot.forceSnapshot(label: "premerge"))
            clock.advance(60)
            try snapshot.writeMarker(version: Schema.Version(2, 0, 0))
            let second = try #require(try snapshot.snapshotIfNeeded(currentVersion: Schema.Version(3, 0, 0)))
            #expect(second.isPinned && second.version == "2.0.0")
            // Limita fixată e 2: primul rămâne.
            #expect(snapshot.snapshots().contains(first) && snapshot.snapshots().contains(second))
            clock.advance(60)
            try snapshot.writeMarker(version: Schema.Version(3, 0, 0))
            let third = try #require(try snapshot.snapshotIfNeeded(currentVersion: Schema.Version(4, 0, 0)))
            #expect(!snapshot.snapshots().contains(first))
            #expect(snapshot.snapshots().contains(second) && snapshot.snapshots().contains(third))
            #expect(snapshot.snapshots().contains(other)) // altă categorie, neatinsă
        }
    }

    @Test func freshlyCreatedSnapshotIsNeverDeletedByItsOwnRetention() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let clock = TestClock()
            let snapshot = makeSnapshot(in: dir, clock: clock)
            _ = try forceMany("premerge", count: 2, snapshot: snapshot, clock: clock)
            _ = try forceMany("manual", count: 3, snapshot: snapshot, clock: clock)
            clock.advance(-86_400) // ceas dat înapoi: noile snapshot-uri sortează primele
            let freshPremerge = try #require(try snapshot.forceSnapshot(label: "premerge"))
            let freshOther = try #require(try snapshot.forceSnapshot(label: "manual"))
            #expect(snapshot.snapshots().contains(freshPremerge))
            #expect(snapshot.snapshots().contains(freshOther))
            #expect(snapshot.snapshots().filter { $0.category == .premerge }.count == 2)
            #expect(snapshot.snapshots().filter { $0.category == .other }.count == 3)

            // Fixat: al 3-lea fixat, creat cu ceas dat înapoi, rămâne și el.
            var pinned: [StoreSnapshotInfo] = []
            for minor in 0..<3 {
                try snapshot.writeMarker(version: Schema.Version(1, minor, 0))
                clock.advance(-3_600)
                pinned.append(try #require(try snapshot.snapshotIfNeeded(currentVersion: Schema.Version(9, 0, 0))))
            }
            let all = snapshot.snapshots()
            #expect(all.contains(pinned[2]))
            #expect(all.filter { $0.isPinned }.count == 2)
        }
    }

    @Test func reuseFailsClosedWhenPinnedMarkCannotBeWritten() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let snapshot = makeSnapshot(in: dir)
            let legacy = try #require(try snapshot.forceSnapshot(label: "unknown"))
            // Directorul snapshot-ului devine ilizibil pentru scriere → `.pinned` nu se poate crea.
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: legacy.url.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: legacy.url.path) }
            if FileManager.default.isWritableFile(atPath: legacy.url.path) { return } // ex. rulare ca root: testul nu are sens
            #expect(throws: StoreSnapshotError.self) {
                try snapshot.snapshotIfNeeded(currentVersion: current)
            }
        }
    }

    @Test func reusedLegacySnapshotWithoutMarkBecomesPinned() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let snapshot = makeSnapshot(in: dir)
            // Snapshot moștenit (v0.9): aceeași versiune sursă („unknown”), fără `.pinned`.
            let legacy = try #require(try snapshot.forceSnapshot(label: "unknown"))
            #expect(!legacy.isPinned && legacy.category == .other)

            let reused = try #require(try snapshot.snapshotIfNeeded(currentVersion: current))
            #expect(reused == legacy)
            #expect(reused.isPinned && reused.category == .pinned)
            #expect(snapshot.snapshots().count == 1)
        }
    }

    @Test func restoreDoesNotCopyPinnedMarkerToLiveLocation() throws {
        try withTempDirectory { (dir: URL) throws in
            let storeURL = try writeFakeStore(in: dir, content: "A")
            let snapshot = makeSnapshot(in: dir)
            let info = try #require(try snapshot.snapshotIfNeeded(currentVersion: current))
            #expect(info.isPinned)
            try writeFakeStore(in: dir, content: "B")
            try snapshot.restore(snapshot: info)
            #expect(try String(contentsOf: storeURL, encoding: .utf8) == "store-A")
            let live = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            #expect(!live.contains(".pinned"))
            #expect(!FileManager.default.fileExists(atPath: dir.appending(path: ".pinned").path))
            #expect(info.isPinned) // snapshot-ul rămâne fixat după restaurare
        }
    }

    @Test func repeatedCallsReuseOriginalSnapshot() throws {
        try withTempDirectory { (dir: URL) throws in
            let storeURL = try writeFakeStore(in: dir, content: "ORIGINAL")
            let clock = TestClock()
            let snapshot = makeSnapshot(in: dir, clock: clock)
            let first = try #require(try snapshot.snapshotIfNeeded(currentVersion: current))
            for i in 1...3 {
                // Migrare eșuată între apeluri: store-ul se alterează, markerul nu avansează.
                try Data("store-ALTERAT-\(i)".utf8).write(to: storeURL)
                clock.advance(60)
                #expect(try snapshot.snapshotIfNeeded(currentVersion: current) == first)
            }
            #expect(snapshot.snapshots().count == 1)
            #expect(try String(contentsOf: first.url.appending(path: "Budget.store"), encoding: .utf8) == "store-ORIGINAL")
        }
    }

    @Test func restoreBringsBackContentAndDropsForeignWal() throws {
        try withTempDirectory { (dir: URL) throws in
            let storeURL = try writeFakeStore(in: dir, content: "A", shm: false)
            let snapshot = makeSnapshot(in: dir)
            try snapshot.writeMarker(version: Schema.Version(0, 9, 0))
            let info = try #require(try snapshot.snapshotIfNeeded(currentVersion: current))

            // Starea „stricată” de după o migrare eșuată: conținut diferit + un -shm care nu era în snapshot.
            try writeFakeStore(in: dir, content: "B", wal: false, shm: true)
            try snapshot.writeMarker(version: current)

            try snapshot.restore(snapshot: info)
            #expect(try String(contentsOf: storeURL, encoding: .utf8) == "store-A")
            #expect(try String(contentsOfFile: storeURL.path + "-wal", encoding: .utf8) == "wal-A")
            #expect(!FileManager.default.fileExists(atPath: storeURL.path + "-shm"))
            #expect(snapshot.readMarker() == nil)
            // Fără marker, următoarea deschidere face iar snapshot (siguranță).
            #expect(try snapshot.snapshotIfNeeded(currentVersion: current) != nil)
        }
    }

    @Test func restoreRejectsSnapshotWithoutStoreFile() throws {
        try withTempDirectory { (dir: URL) throws in
            let storeURL = try writeFakeStore(in: dir)
            let empty = dir.appending(path: "empty-snapshot", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
            #expect(throws: StoreSnapshotError.self) {
                try makeSnapshot(in: dir).restore(snapshot: StoreSnapshotInfo(url: empty))
            }
            #expect(try String(contentsOf: storeURL, encoding: .utf8) == "store-A") // live neatins
        }
    }

    @Test func failureThrowsAndLeavesStoreUntouched() throws {
        try withTempDirectory { (dir: URL) throws in
            let storeURL = try writeFakeStore(in: dir)
            // „Snapshots” există ca FIȘIER → directorul nu poate fi creat.
            try Data("x".utf8).write(to: dir.appending(path: StoreSnapshot.snapshotsDirectoryName))
            #expect(throws: StoreSnapshotError.self) {
                try makeSnapshot(in: dir).snapshotIfNeeded(currentVersion: current)
            }
            #expect(try String(contentsOf: storeURL, encoding: .utf8) == "store-A")
        }
    }

    @Test func directoriesGetFileProtection() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let snapshot = makeSnapshot(in: dir)
            _ = try snapshot.snapshotIfNeeded(currentVersion: current)
            for url in [snapshot.snapshotsDirectory] {
                // Pe simulator atributul poate lipsi (nu există Data Protection reală): verificăm doar dacă e raportat.
                let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
                if let protection = attrs[.protectionKey] as? FileProtectionType {
                    #expect(protection == .completeUntilFirstUserAuthentication)
                }
            }
            #expect(FileManager.default.fileExists(atPath: snapshot.snapshotsDirectory.path))
        }
    }

    @Test func storeVersionOrdering() {
        #expect(StoreVersion("0.9.0")! < StoreVersion("1.0.0")!)
        #expect(StoreVersion("1.2")! == StoreVersion("1.2.0")!)
        #expect(StoreVersion("1.10.0")! > StoreVersion("1.9.9")!)
        #expect(StoreVersion("abc") == nil)
    }
}
