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

/// Rezultatul modelului, independent de FoundationModels (sumele rămân text, exact ca tipărite).
struct ExtractedReceipt: Sendable, Equatable {
    var merchant: String
    var date: String?
    var total: String
    var items: [ExtractedItem]
}

struct ExtractedItem: Sendable, Equatable {
    var rawName: String
    var quantity: String?
    var lineTotal: String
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

        var draft = Self.draft(from: raw, calendar: calendar)
        if draft.lines.isEmpty { return fallback }
        if Self.needsReview(draft.validation), heuristic.validation == .ok { return fallback }
        if draft.merchantName == nil { draft.merchantName = heuristic.merchantName }
        if draft.date == nil { draft.date = heuristic.date }
        return ReceiptExtraction(draft: draft, source: .model)
    }

    private static func needsReview(_ validation: ReceiptValidation) -> Bool {
        switch validation {
        case .mismatch, .missingTotal, .noLines: return true
        case .ok: return false
        }
    }

    // MARK: - Conversie (fără aritmetică de la model)

    static func draft(
        from raw: ExtractedReceipt, calendar: Calendar, currency: Currency = .ron
    ) -> ParsedReceiptDraft {
        var lines: [ReceiptLine] = []
        for item in raw.items {
            let name = item.rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !isIgnoredName(name), let amount = signedAmount(item.lineTotal, currency) else {
                continue
            }
            if amount.negative || isDiscountName(name) {
                if let last = lines.popLast() { lines.append(applying(discount: amount.money, to: last)) }
                continue
            }
            let quantity = parseQuantity(item.quantity)
            let isWhole = Self.isWhole(quantity)
            lines.append(
                ReceiptLine(
                    rawName: name, quantity: quantity, unit: isWhole ? .piece : .kg,
                    unitPrice: nil, lineTotal: amount.money, discount: nil, vatCode: nil))
        }
        let total = signedAmount(raw.total, currency)?.money
        let merchant = raw.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedReceiptDraft(
            merchantName: merchant.isEmpty ? nil : merchant,
            date: raw.date.flatMap { parseISODate($0, calendar: calendar) },
            total: total,
            lines: lines,
            validation: ReceiptLineParser.validate(lines: lines, total: total))
    }

    private static let maxMinorUnits: Int64 = 100_000_000

    /// `AmountParser` păstrează valoarea absolută; semnul (reduceri) îl citim separat.
    private static func signedAmount(_ text: String, _ currency: Currency) -> (money: Money, negative: Bool)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let negative = trimmed.hasPrefix("-") || trimmed.hasSuffix("-")
        guard let money = AmountParser.parse(trimmed, defaultCurrency: currency),
            money.minorUnits <= maxMinorUnits
        else { return nil }
        return (money, negative)
    }

    private static func parseQuantity(_ text: String?) -> Decimal {
        guard let text else { return 1 }
        let cleaned = text.replacingOccurrences(of: ",", with: ".").filter { $0.isASCII && ($0.isNumber || $0 == ".") }
        guard let value = Decimal(string: cleaned), value > 0, value < 100_000 else { return 1 }
        return value
    }

    private static func isWhole(_ value: Decimal) -> Bool {
        var source = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .plain)
        return rounded == value
    }

    private static func parseISODate(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.prefix(10).split(separator: "-").map { Int($0) }
        guard parts.count == 3, let y = parts[0], let m = parts[1], let d = parts[2] else { return nil }
        guard let date = calendar.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == y, check.month == m, check.day == d, (1990...2100).contains(y) else { return nil }
        return date
    }

    private static func applying(discount: Money, to line: ReceiptLine) -> ReceiptLine {
        var result = line
        let existing = line.discount?.minorUnits ?? 0
        result.discount = Money(minorUnits: existing + discount.minorUnits, currency: discount.currency)
        result.lineTotal = Money(
            minorUnits: line.lineTotal.minorUnits - discount.minorUnits, currency: line.lineTotal.currency)
        return result
    }

    private static func firstWord(_ name: String) -> String {
        let folded = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        return String(folded.prefix(while: \.isLetter))
    }

    private static let ignoredWords: Set<String> = [
        "tva", "subtotal", "total", "numerar", "card", "rest", "cif", "cui", "bon", "nr",
    ]

    private static func isIgnoredName(_ name: String) -> Bool {
        ignoredWords.contains(firstWord(name))
    }

    private static func isDiscountName(_ name: String) -> Bool {
        ["reducere", "discount", "rabat"].contains(firstWord(name))
    }

    // MARK: - Bucăți

    /// Împarte textul pe linii în bucăți de cel mult `maxCharacters` (o linie lungă rămâne întreagă).
    static func chunks(of text: String, maxCharacters: Int = 1800) -> [String] {
        var result: [String] = []
        var current: [String] = []
        var size = 0
        for line in text.split(whereSeparator: \.isNewline) {
            let piece = String(line)
            if size + piece.count + 1 > maxCharacters, !current.isEmpty {
                result.append(current.joined(separator: "\n"))
                current = []
                size = 0
            }
            current.append(piece)
            size += piece.count + 1
        }
        if !current.isEmpty { result.append(current.joined(separator: "\n")) }
        return result
    }

    /// Antetul/data din prima bucată cu valoare, totalul din ultima bucată care îl are, articolele concatenate.
    static func merge(_ parts: [ExtractedReceipt]) -> ExtractedReceipt {
        func present(_ s: String) -> Bool { !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let merchant = parts.map(\.merchant).first(where: present) ?? ""
        let date = parts.compactMap(\.date).first(where: present)
        let total = parts.map(\.total).last(where: present) ?? ""
        return ExtractedReceipt(merchant: merchant, date: date, total: total, items: parts.flatMap(\.items))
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
    @Guide(description: "Quantity as printed, if present")
    var quantity: String?
    @Guide(description: "Line total as printed; negative for discounts, e.g. -2,00")
    var lineTotal: String
}

/// Extragere cu modelul on-device. Bonurile lungi se împart în bucăți (context mic).
struct FoundationModelReceiptExtractor: ReceiptModelExtracting {
    static let timeoutSeconds = 25.0

    /// `nil` dacă modelul nu e disponibil pe acest dispozitiv.
    static func makeIfAvailable() -> FoundationModelReceiptExtractor? {
        if case .available = SystemLanguageModel.default.availability { return FoundationModelReceiptExtractor() }
        return nil
    }

    static let instructions = """
        You extract structured data from the OCR text of a Romanian fiscal receipt.
        Copy every amount exactly as printed, as text. Never calculate or correct amounts.
        Product lines are items. Do not output TVA, SUBTOTAL, TOTAL, NUMERAR, CARD, REST, \
        BON FISCAL, CIF or NR. BON lines as items.
        A discount line (REDUCERE) is an item with a negative line total, placed right after its product.
        """

    func extract(ocrText: String) async -> ExtractedReceipt? {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let pieces = ReceiptExtractor.chunks(of: ocrText)
        guard !pieces.isEmpty else { return nil }
        var parts: [ExtractedReceipt] = []
        for piece in pieces {
            let result: ExtractedReceipt? = await withSoftTimeout(seconds: Self.timeoutSeconds) {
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
        return ReceiptExtractor.merge(parts)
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
