import BudgetCore
import Foundation

struct ReceiptScanResult: Sendable {
    var draft: ParsedReceiptDraft
    /// Textul OCR brut (se salvează în bon; nu se loghează niciodată).
    var ocrText: String
    /// Prima pagină, nescrisă pe disc. UI-ul apelează `ReceiptImageStore.save(_:)` doar la „Salvează”;
    /// la anulare nu rămâne nimic pe disc.
    var firstPage: SendableImage?
    var source: ReceiptSource
}

/// Orchestrare: imagini → OCR (în fundal) → extragere → rezultat. Nu aruncă și nu scrie pe disc.
struct ReceiptScanner: Sendable {
    let extractor: any ReceiptExtracting

    init(extractor: any ReceiptExtracting = ReceiptExtractor.makeDefault()) {
        self.extractor = extractor
    }

    func process(images: [SendableImage], calendar: Calendar) async -> ReceiptScanResult {
        let text: String = await Task.detached(priority: .userInitiated) {
            var pages: [String] = []
            for image in images { pages.append(ReceiptOCR.recognizeSync(image.image)) }
            return pages.joined(separator: "\n")
        }.value

        let extraction = await extractor.extract(ocrText: text, calendar: calendar)
        return ReceiptScanResult(
            draft: extraction.draft, ocrText: text, firstPage: images.first, source: extraction.source)
    }
}
