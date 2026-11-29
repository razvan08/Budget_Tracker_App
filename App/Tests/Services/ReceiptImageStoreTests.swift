import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import Budget

@Suite("ReceiptImageStore")
struct ReceiptImageStoreTests {
    private func makeTempDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "receipt-store-" + UUID().uuidString, directoryHint: .isDirectory)
    }

    /// Imagine sintetică desenată cu CoreGraphics.
    private func makeImage(width: Int, height: Int) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        return context.makeImage()!
    }

    private func pixelSize(of url: URL) -> (Int, Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        return (image.width, image.height)
    }

    @Test func saveWritesFileAndDeleteIsIdempotent() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ReceiptImageStore(directory: dir)

        let name = try store.save(makeImage(width: 400, height: 300))
        #expect(ReceiptImageStore.isValid(fileName: name))
        let url = try #require(store.url(for: name))
        #expect(FileManager.default.fileExists(atPath: url.path))

        store.delete(fileName: name)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        store.delete(fileName: name)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func largeImageIsDownscaledToMax1600() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ReceiptImageStore(directory: dir)

        let name = try store.save(makeImage(width: 3000, height: 2000))
        let url = try #require(store.url(for: name))
        let size = try #require(pixelSize(of: url))
        #expect(max(size.0, size.1) <= 1600)
        #expect(max(size.0, size.1) >= 1500)
    }

    @Test func smallImageKeepsItsSize() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ReceiptImageStore(directory: dir)

        let name = try store.save(makeImage(width: 800, height: 600))
        let url = try #require(store.url(for: name))
        let size = try #require(pixelSize(of: url))
        #expect(size.0 == 800)
        #expect(size.1 == 600)
    }

    @Test func invalidNamesAreRejected() {
        let store = ReceiptImageStore(directory: makeTempDirectory())
        let invalid = ["", ".heic", "../x.heic", "a/b.heic", "x.png", "a b.jpg", "a.b.heic", "x.heic/", "ă.jpg", "..jpg"]
        for name in invalid {
            #expect(!ReceiptImageStore.isValid(fileName: name))
            #expect(store.url(for: name) == nil)
        }
        #expect(ReceiptImageStore.isValid(fileName: "3F2A9C10-1B2C-4D5E-8F90-123456789ABC.heic"))
        #expect(ReceiptImageStore.isValid(fileName: "abc-123.jpg"))
    }

    @Test func deleteWithTraversalNameDoesNotTouchOutsideFiles() throws {
        let parent = makeTempDirectory()
        let dir = parent.appending(path: "Receipts", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: parent) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let outside = parent.appending(path: "outside.heic")
        try Data([1, 2, 3]).write(to: outside)

        ReceiptImageStore(directory: dir).delete(fileName: "../outside.heic")
        #expect(FileManager.default.fileExists(atPath: outside.path))
    }

    @Test func sweepOrphansKeepsOnlyListedFiles() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ReceiptImageStore(directory: dir)
        let kept = try store.save(makeImage(width: 100, height: 100))
        let orphan = try store.save(makeImage(width: 100, height: 100))
        let foreign = dir.appending(path: "notes.txt")
        try Data([1]).write(to: foreign)

        store.sweepOrphans(keeping: [kept])
        let keptURL = try #require(store.url(for: kept))
        let orphanURL = try #require(store.url(for: orphan))
        #expect(FileManager.default.fileExists(atPath: keptURL.path))
        #expect(!FileManager.default.fileExists(atPath: orphanURL.path))
        #expect(FileManager.default.fileExists(atPath: foreign.path))
    }
}
