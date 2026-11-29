import BudgetCore
import CoreGraphics
import Foundation

struct ReceiptScanResult: Sendable {
    var draft: ParsedReceiptDraft
    /// Textul OCR brut (se salvează în bon; nu se loghează niciodată).
    var ocrText: String
    /// Imaginea primei pagini, dacă a putut fi salvată.
    var imageFileName: String?
    var source: ReceiptSource
}

/// Orchestrare: imagini → OCR (în fundal) → extragere → rezultat. Nu aruncă.
struct ReceiptScanner: Sendable {
    let extractor: any ReceiptExtracting
    let imageStore: ReceiptImageStore

    init(extractor: any ReceiptExtracting = ReceiptExtractor.makeDefault(), imageStore: ReceiptImageStore = ReceiptImageStore()) {
        self.extractor = extractor
        self.imageStore = imageStore
    }

    func process(images: [CGImage], calendar: Calendar) async -> ReceiptScanResult {
        let boxes = images.map { SendableImage(image: $0) }
        let store = imageStore
        let prepared: (text: String, fileName: String?) = await Task.detached(priority: .userInitiated) {
            var pages: [String] = []
            for box in boxes { pages.append(ReceiptOCR.recognizeSync(box.image)) }
            var fileName: String?
            if let first = boxes.first { fileName = try? store.save(first.image) }
            return (pages.joined(separator: "\n"), fileName)
        }.value

        let extraction = await extractor.extract(ocrText: prepared.text, calendar: calendar)
        return ReceiptScanResult(
            draft: extraction.draft, ocrText: prepared.text,
            imageFileName: prepared.fileName, source: extraction.source)
    }
}
