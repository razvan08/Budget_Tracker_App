import BudgetCore
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum ReceiptSource: Sendable, Equatable {
    case model
    case heuristic
}

struct ReceiptExtraction: Sendable {
    var draft: ParsedReceiptDraft
    var source: ReceiptSource
}

protocol ReceiptExtracting: Sendable {
    func extract(ocrText: String, calendar: Calendar) async -> ReceiptExtraction
}

/// Sursă de extragere cu model. `nil` = eșec (eroare, timeout, indisponibil) → fallback.
protocol ReceiptModelExtracting: Sendable {
    func extract(ocrText: String) async -> ExtractedReceipt?
}

/// Model (dacă există) cu fallback pe `ReceiptLineParser`.
struct ReceiptExtractor: ReceiptExtracting {
    let model: (any ReceiptModelExtracting)?

    init(model: (any ReceiptModelExtracting)?) {
        self.model = model
    }

    /// Verifică disponibilitatea modelului la momentul apelului.
    static func makeDefault() -> ReceiptExtractor {
        let model: (any ReceiptModelExtracting)? = FoundationModelReceiptExtractor.makeIfAvailable()
        return ReceiptExtractor(model: model)
    }

    func extract(ocrText: String, calendar: Calendar) async -> ReceiptExtraction {
        let heuristic = ReceiptLineParser.parse(ocrText, calendar: calendar)
        let fallback = ReceiptExtraction(draft: heuristic, source: .heuristic)
        guard let model, let raw = await model.extract(ocrText: ocrText) else { return fallback }

        var draft = ReceiptModelMapping.draft(from: raw, calendar: calendar, now: Date())
        if draft.lines.isEmpty { return fallback }
        if ReceiptModelMapping.needsReview(draft.validation), heuristic.validation == .ok { return fallback }
        if draft.merchantName == nil { draft.merchantName = heuristic.merchantName }
        if draft.date == nil { draft.date = heuristic.date }
        return ReceiptExtraction(draft: draft, source: .model)
    }
}

#if canImport(FoundationModels)
@Generable
struct ParsedReceipt {
    @Guide(description: "Store name as printed at the top")
    var merchant: String
    @Guide(description: "Purchase date in ISO 8601 (yyyy-MM-dd), if present")
    var date: String?
    @Guide(description: "Grand total as printed, e.g. 45,99. Empty if the total is not in this text")
    var total: String
    var items: [ParsedItem]
}

@Generable
struct ParsedItem {
    @Guide(description: "Product line text exactly as printed")
    var rawName: String
    @Guide(description: "Only the number of units or the weight, e.g. 1, 2 or 0,452 from \"2 BUC x 4,50\". Never a price. Empty if not printed")
    var quantity: String?
    @Guide(description: "Line total as printed; negative for discounts, e.g. -2,00")
    var lineTotal: String
}

/// Extragere cu modelul on-device. Bonurile lungi se împart în bucăți (context mic).
struct FoundationModelReceiptExtractor: ReceiptModelExtracting {
    static let chunkTimeoutSeconds = 25.0
    /// Buget total pe toate bucățile; după depășire rezultatul e `nil` (fallback).
    static let totalBudgetSeconds = 40.0

    /// `nil` dacă modelul nu e disponibil pe acest dispozitiv.
    static func makeIfAvailable() -> FoundationModelReceiptExtractor? {
        if case .available = SystemLanguageModel.default.availability { return FoundationModelReceiptExtractor() }
        return nil
    }

    static let instructions = """
        You extract structured data from the OCR text of a Romanian fiscal receipt.
        Copy every amount exactly as printed, as text. Never calculate or correct amounts.
        Product lines are items.
        Do not output lines such as TVA, SUBTOTAL, TOTAL, NUMERAR, CARD, REST, BON FISCAL, CIF, or NR. BON; \
        they are not items.
        A discount line (REDUCERE) is an item with a negative line total, placed right after its product.
        The quantity is the count or weight before "x" (e.g. "1.000 BUC x 7,99" has quantity 1.000); \
        it is never the price or the line total.
        """

    func extract(ocrText: String) async -> ExtractedReceipt? {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let pieces = ReceiptModelMapping.chunks(of: ocrText)
        guard !pieces.isEmpty else { return nil }
        var parts: [ExtractedReceipt] = []
        let deadline = Date().addingTimeInterval(Self.totalBudgetSeconds)
        for piece in pieces {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 1 else { return nil }
            let seconds = min(Self.chunkTimeoutSeconds, remaining)
            let result: ExtractedReceipt? = await withSoftTimeout(seconds: seconds) {
                do {
                    // Sesiune nouă per bucată: contextul modelului e mic.
                    let session = LanguageModelSession(instructions: Self.instructions)
                    let prompt = "Receipt OCR text:\n" + piece
                    let content = try await session.respond(to: prompt, generating: ParsedReceipt.self).content
                    return Self.neutral(content)
                } catch {
                    return nil
                }
            }
            guard let result else { return nil }
            parts.append(result)
        }
        return ReceiptModelMapping.merge(parts)
    }

    private static func neutral(_ parsed: ParsedReceipt) -> ExtractedReceipt {
        var items: [ExtractedItem] = []
        for item in parsed.items {
            items.append(ExtractedItem(rawName: item.rawName, quantity: item.quantity, lineTotal: item.lineTotal))
        }
        return ExtractedReceipt(merchant: parsed.merchant, date: parsed.date, total: parsed.total, items: items)
    }
}
#else
enum FoundationModelReceiptExtractor {
    static func makeIfAvailable() -> (any ReceiptModelExtracting)? { nil }
}
#endif
