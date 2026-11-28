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
            #expect(try fileNames(info) == ["Budget.store", "Budget.store-shm", "Budget.store-wal"])
            #expect(info.version == "unknown")
            #expect(try String(contentsOf: info.url.appending(path: "Budget.store"), encoding: .utf8) == "store-A")
        }
    }

    @Test func snapshotCopiesOnlyFilesThatExist() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir, wal: false, shm: false)
            let info = try #require(try makeSnapshot(in: dir).snapshotIfNeeded(currentVersion: current))
            #expect(try fileNames(info) == ["Budget.store"])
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

    @Test func retentionKeepsNewestThree() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let clock = TestClock()
            let snapshot = makeSnapshot(in: dir, clock: clock)
            var created: [String] = []
            for minor in 1...5 {
                // Versiuni sursă diferite → de fiecare dată snapshot nou (aceeași versiune se refolosește).
                try snapshot.writeMarker(version: Schema.Version(0, minor, 0))
                created.append(try #require(try snapshot.snapshotIfNeeded(currentVersion: current)).name)
                clock.advance(60)
            }
            #expect(snapshot.snapshots().map { $0.name } == Array(created.suffix(3)))
            #expect(snapshot.latestSnapshot()?.name == created.last)
        }
    }

    @Test func retentionNeverDeletesJustCreatedEvenWithClockGoingBack() throws {
        try withTempDirectory { (dir: URL) throws in
            try writeFakeStore(in: dir)
            let clock = TestClock()
            let snapshot = makeSnapshot(in: dir, clock: clock)
            for minor in 1...3 {
                try snapshot.writeMarker(version: Schema.Version(0, minor, 0))
                _ = try snapshot.snapshotIfNeeded(currentVersion: current)
                clock.advance(60)
            }
            clock.advance(-86_400) // ceas dat înapoi: noul snapshot sortează primul
            try snapshot.writeMarker(version: Schema.Version(0, 4, 0))
            let fresh = try #require(try snapshot.snapshotIfNeeded(currentVersion: current))
            #expect(snapshot.snapshots().contains(fresh))
            #expect(snapshot.snapshots().count == 3)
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
