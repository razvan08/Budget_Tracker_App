import BudgetCore
import Foundation
import Observation
import SwiftData

/// O linie de bon în curs de editare (texte brute din câmpuri; parsarea se face la calcul).
struct EditableReceiptLine: Identifiable, Equatable {
    let id: UUID
    var name: String
    var quantityText: String
    var totalText: String
    /// Linia originală: păstrează unitatea, reducerea, TVA-ul și prețul unitar când nu s-au editat.
    var original: ReceiptLine?

    /// Prețul unitar implicit (total / cantitate), doar când cantitatea ≠ 1 și totalul e valid.
    /// Pune la vedere o cantitate greșită înainte de salvare.
    func impliedUnitPrice(currency: Currency) -> (price: Money, isWhole: Bool)? {
        let quantity = ReceiptReviewModel.quantity(from: quantityText)
        guard quantity != 1,
            let total = AmountParser.parse(totalText, defaultCurrency: currency), total.minorUnits > 0
        else { return nil }
        let price = Money(decimal: total.decimal / quantity, currency: currency)
        var source = quantity
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .plain)
        return (price, rounded == quantity)
    }

    static func == (lhs: EditableReceiptLine, rhs: EditableReceiptLine) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name
            && lhs.quantityText == rhs.quantityText && lhs.totalText == rhs.totalText
    }
}

/// Starea ecranului de review al unui bon scanat. Logica de calcul vine din BudgetCore; aici doar orchestrare.
@MainActor
@Observable
final class ReceiptReviewModel {
    var merchant: String
    var date: Date
    var totalText: String
    var categoryID: UUID?
    var lines: [EditableReceiptLine]
    var linkEnabled = false
    private(set) var match: ReceiptMatch?
    var errorMessage: String?
    private(set) var isSaved = false

    let source: ReceiptSource
    private let ocrText: String
    private let firstPage: SendableImage?
    let currency: Currency
    private let calendar: Calendar
    private let store: ReceiptStore
    private let imageStore: ReceiptImageStore
    private let initial: Snapshot

    private struct Snapshot: Equatable {
        var merchant: String
        var date: Date
        var totalText: String
        var categoryID: UUID?
        var lines: [EditableReceiptLine]
    }

    init(
        result: ReceiptScanResult, context: ModelContext,
        imageStore: ReceiptImageStore = ReceiptImageStore(), calendar: Calendar = .current
    ) {
        let draft = result.draft
        let currency = draft.total?.currency ?? .ron
        self.currency = currency
        self.calendar = calendar
        self.store = ReceiptStore(context: context)
        self.imageStore = imageStore
        self.source = result.source
        self.ocrText = result.ocrText
        self.firstPage = result.firstPage
        // Valori locale: cu @Observable, citirea `self.x` înainte de inițializarea completă nu compilează.
        let merchant = draft.merchantName ?? ""
        let date = draft.date ?? Date()
        let totalText = draft.total.map { MoneyFormatter.amountString($0) } ?? ""
        let lines = draft.lines.map(Self.editable(from:))
        self.merchant = merchant
        self.date = date
        self.totalText = totalText
        self.lines = lines
        self.initial = Snapshot(
            merchant: merchant, date: date, totalText: totalText, categoryID: nil, lines: lines)
        refreshMatch()
    }

    private static func editable(from line: ReceiptLine) -> EditableReceiptLine {
        EditableReceiptLine(
            id: UUID(), name: line.rawName,
            quantityText: "\(line.quantity)".replacingOccurrences(of: ".", with: ","),
            totalText: MoneyFormatter.amountString(line.lineTotal), original: line)
    }

    // MARK: - Valori derivate

    var total: Money? {
        guard let money = AmountParser.parse(totalText, defaultCurrency: currency) else { return nil }
        return money.minorUnits > 0 ? money : nil
    }

    var parsedLines: [ReceiptLine] {
        lines.compactMap { parse($0) }
    }

    var validation: ReceiptValidation {
        ReceiptLineParser.validate(lines: parsedLines, total: total)
    }

    var isMismatch: Bool {
        if case .mismatch = validation { return true }
        return false
    }

    var canSave: Bool { total != nil }

    var hasEdits: Bool {
        let now = Snapshot(
            merchant: merchant, date: date, totalText: totalText, categoryID: categoryID, lines: lines)
        return now != initial
    }

    var link: ReceiptLink {
        guard linkEnabled, let match else { return .createNew }
        return .existing(match.candidate.id)
    }

    func addLine() {
        lines.append(EditableReceiptLine(id: UUID(), name: "", quantityText: "1", totalText: "", original: nil))
    }

    func removeLines(at offsets: IndexSet) {
        lines.remove(atOffsets: offsets)
    }

    private func parse(_ line: EditableReceiptLine) -> ReceiptLine? {
        let name = line.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let amount = AmountParser.parse(line.totalText, defaultCurrency: currency)
        if name.isEmpty && amount == nil { return nil }
        let quantity = Self.quantity(from: line.quantityText)
        let lineTotal = amount ?? Money(minorUnits: 0, currency: currency)
        guard var result = line.original else {
            return ReceiptLine(rawName: name, quantity: quantity, lineTotal: lineTotal)
        }
        let changed = result.quantity != quantity || result.lineTotal != lineTotal
        result.rawName = name
        result.quantity = quantity
        result.lineTotal = lineTotal
        if changed {
            result.unitPrice = nil
            result.discount = nil
        }
        return result
    }

    nonisolated static func quantity(from text: String) -> Decimal {
        let normalized = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Decimal(string: normalized), value > 0 else { return 1 }
        return value
    }

    // MARK: - Potrivire

    /// Recalculează sugestia de legare; păstrează alegerea utilizatorului dacă ținta nu s-a schimbat.
    func refreshMatch() {
        guard let input = makeInput(imageFileName: nil) else {
            match = nil
            linkEnabled = false
            return
        }
        let found: ReceiptMatch? = try? store.matchSuggestion(for: input, calendar: calendar)
        let changed = found?.candidate.id != match?.candidate.id || found?.confidence != match?.confidence
        match = found
        if changed { linkEnabled = found?.confidence == .high }
    }

    // MARK: - Salvare

    func makeInput(imageFileName: String?) -> ReceiptDraftInput? {
        guard let total else { return nil }
        return ReceiptDraftInput(
            merchantName: merchant.trimmingCharacters(in: .whitespacesAndNewlines),
            date: date, total: total, lines: parsedLines, ocrText: ocrText,
            imageFileName: imageFileName, categoryID: categoryID)
    }

    /// Imaginea se scrie doar aici; dacă salvarea în bază eșuează, fișierul se șterge.
    /// Idempotent: după un succes, apelurile următoare nu mai creează nimic.
    @discardableResult
    func save() -> Bool {
        guard !isSaved else { return true }
        guard var input = makeInput(imageFileName: nil) else {
            errorMessage = Self.message(for: ReceiptStoreError.invalidTotal)
            return false
        }
        let fileName: String? = firstPage.flatMap { try? imageStore.save($0) }
        input.imageFileName = fileName
        do {
            try store.save(input, link: link)
            isSaved = true
            return true
        } catch {
            discard(fileName)
            errorMessage = Self.message(for: error)
            return false
        }
    }

    private func discard(_ fileName: String?) {
        guard let fileName else { return }
        imageStore.delete(fileName: fileName)
    }

    static func message(for error: Error) -> String {
        guard let storeError = error as? ReceiptStoreError else {
            return String(localized: "Nu am putut salva bonul. Încearcă din nou.")
        }
        switch storeError {
        case .invalidTotal: return String(localized: "Totalul trebuie să fie mai mare decât zero.")
        case .alreadyLinked: return String(localized: "Plata aleasă are deja un bon.")
        case .transactionNotFound: return String(localized: "Plata aleasă nu mai există.")
        case .receiptNotFound: return String(localized: "Bonul nu a fost găsit.")
        }
    }
}
