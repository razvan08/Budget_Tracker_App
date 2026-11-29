import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ReceiptImageStoreError: Error, Equatable {
    case invalidFileName
    case encodingFailed
}

/// Stochează imaginile bonurilor (comprimate) doar în containerul App Group. Întoarce doar nume de fișier.
struct ReceiptImageStore: Sendable {
    static let maxDimension = 1600
    static let heicQuality = 0.6
    static let jpegQuality = 0.7

    let directory: URL

    static var defaultDirectory: URL {
        AppGroup.storageDirectory.appending(path: "Receipts", directoryHint: .isDirectory)
    }

    init(directory: URL = ReceiptImageStore.defaultDirectory) {
        self.directory = directory
    }

    /// Doar `[A-Za-z0-9-]+\.(heic|jpg)`: fără separatori de cale, fără `..`.
    static func isValid(fileName: String) -> Bool {
        let parts = fileName.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, ["heic", "jpg"].contains(String(parts[1])), !parts[0].isEmpty else { return false }
        return parts[0].unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            let isDigit = v >= 48 && v <= 57
            let isUpper = v >= 65 && v <= 90
            let isLower = v >= 97 && v <= 122
            return isDigit || isUpper || isLower || v == 45
        }
    }

    /// Redimensionează (latura maximă 1600 px), comprimă și scrie. Întoarce numele fișierului.
    func save(_ image: CGImage) throws -> String {
        let scaled = Self.downscaled(image, maxDimension: Self.maxDimension)
        let id = UUID().uuidString
        let encoded: (data: Data, ext: String)
        if let heic = Self.encode(scaled, type: UTType.heic, quality: Self.heicQuality) {
            encoded = (heic, "heic")
        } else if let jpg = Self.encode(scaled, type: UTType.jpeg, quality: Self.jpegQuality) {
            encoded = (jpg, "jpg")
        } else {
            throw ReceiptImageStoreError.encodingFailed
        }
        let fileName = id + "." + encoded.ext
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try encoded.data.write(to: directory.appending(path: fileName), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return fileName
    }

    func save(_ image: SendableImage) throws -> String {
        try save(image.image)
    }

    /// Șterge fișierele din director care nu sunt în `fileNames` (imagini orfane după anulări sau crash-uri).
    /// Nu atinge fișiere cu nume invalide.
    func sweepOrphans(keeping fileNames: Set<String>) {
        let manager = FileManager.default
        guard let entries = try? manager.contentsOfDirectory(atPath: directory.path) else { return }
        for name in entries where Self.isValid(fileName: name) && !fileNames.contains(name) {
            delete(fileName: name)
        }
    }

    /// `nil` pentru nume invalide.
    func url(for fileName: String) -> URL? {
        guard Self.isValid(fileName: fileName) else { return nil }
        return directory.appending(path: fileName, directoryHint: .notDirectory)
    }

    /// Idempotent: nume invalid sau fișier lipsă = nimic de făcut.
    func delete(fileName: String) {
        guard let url = url(for: fileName) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - Intern

    static func downscaled(_ image: CGImage, maxDimension: Int) -> CGImage {
        let longest = max(image.width, image.height)
        guard longest > maxDimension, longest > 0 else { return image }
        let ratio = Double(maxDimension) / Double(longest)
        let width = max(1, Int((Double(image.width) * ratio).rounded()))
        let height = max(1, Int((Double(image.height) * ratio).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    private static func encode(_ image: CGImage, type: UTType, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            return nil
        }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination), data.length > 0 else { return nil }
        return data as Data
    }
}
