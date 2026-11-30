import BudgetCore
import Foundation
import SwiftData

/// Ce trimite ecranul de review după editare. Textul OCR nu se loghează niciodată.
struct ReceiptDraftInput: Sendable {
    var merchantName: String
    var date: Date
    var total: Money
    var lines: [ReceiptLine]
    var ocrText: String
    var imageFileName: String?
    var categoryID: UUID?
}

enum ReceiptLink: Equatable {
    case existing(UUID)
    case createNew
}

enum ReceiptStoreError: Error, Equatable {
    case invalidTotal
    case alreadyLinked
    case transactionNotFound
    case receiptNotFound
}

/// Persistența bonurilor revizuite. Nu schimbă schema; folosește doar modelele din schema curentă (prin typealias-uri).
///
/// `PricePoint` nu are legătură directă cu bonul: `PricePoint.id` = `ReceiptItem.id` al liniei care l-a produs,
/// ca `delete(receiptID:)` să-l poată identifica fără schimbare de schemă.
@MainActor
struct ReceiptStore {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Potrivire

    /// Candidați: tranzacții (confirmate sau pending) fără bon, dată în [zi−1, zi+2), sumă pozitivă, în moneda totalului bonului.
    func matchSuggestion(for input: ReceiptDraftInput, calendar: Calendar) throws -> ReceiptMatch? {
        let day = calendar.startOfDay(for: input.date)
        guard let start = calendar.date(byAdding: .day, value: -1, to: day) else { return nil }
        guard let end = calendar.date(byAdding: .day, value: 2, to: day) else { return nil }
        let predicate = #Predicate<BudgetTransaction> { $0.date >= start && $0.date < end }
        let found = try context.fetch(FetchDescriptor<BudgetTransaction>(predicate: predicate))
        let currency = input.total.currency.rawValue
        var candidates: [TransactionCandidate] = []
        for tx in found {
            guard tx.receipt == nil, tx.amountMinor > 0, tx.currency == currency else { continue }
            candidates.append(candidate(from: tx))
        }
        return ReceiptMatcher.match(
            total: input.total, date: input.date, merchantName: input.merchantName,
            candidates: candidates, calendar: calendar)
    }

    private func candidate(from tx: BudgetTransaction) -> TransactionCandidate {
        let money = Money(minorUnits: tx.amountMinor, currency: Currency(rawValue: tx.currency))
        let name: String? = tx.merchant?.canonicalName ?? tx.rawMerchant
        return TransactionCandidate(id: tx.id, amount: money, date: tx.date, merchantName: name)
    }

    // MARK: - Salvare

    /// Atomic: la orice eroare se face `rollback()`, care aruncă TOATE modificările nesalvate din context,
    /// nu doar pe cele ale acestui apel; apelantul trebuie deci să-și salveze munca înainte.
    @discardableResult
    func save(_ input: ReceiptDraftInput, link: ReceiptLink) throws -> UUID {
        guard input.total.minorUnits > 0 else { throw ReceiptStoreError.invalidTotal }
        do {
            let entries = ManualEntryStore(context: context)
            let category = try entries.fetchCategory(id: input.categoryID)
            let transaction = try resolveTransaction(input, link: link, category: category, entries: entries)
            let merchant = try priceMerchant(input, transaction: transaction, entries: entries)
            if transaction.merchant == nil, let merchant {
                transaction.merchant = merchant
            }

            let receipt = BudgetReceipt(
                imageFileName: input.imageFileName, ocrText: input.ocrText, scannedAt: Date())
            context.insert(receipt)
            receipt.transaction = transaction

            var products = try loadProducts()
            for line in input.lines {
                addLine(line, to: receipt, input: input, category: category, merchant: merchant, products: &products)
            }
            try context.save()
            return receipt.id
        } catch {
            context.rollback()
            throw error
        }
    }

    private func resolveTransaction(
        _ input: ReceiptDraftInput, link: ReceiptLink, category: BudgetCategory?, entries: ManualEntryStore
    ) throws -> BudgetTransaction {
        switch link {
        case .existing(let id):
            return try linkExisting(id: id, category: category)
        case .createNew:
            return try createTransaction(input, category: category, entries: entries)
        }
    }

    private func linkExisting(id: UUID, category: BudgetCategory?) throws -> BudgetTransaction {
        var descriptor = FetchDescriptor<BudgetTransaction>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let tx = try context.fetch(descriptor).first else { throw ReceiptStoreError.transactionNotFound }
        guard tx.receipt == nil else { throw ReceiptStoreError.alreadyLinked }
        if tx.status == .pending {
            tx.status = .confirmed
        }
        if tx.category == nil {
            tx.category = category
        }
        tx.updatedAt = Date()
        return tx
    }

    private func createTransaction(
        _ input: ReceiptDraftInput, category: BudgetCategory?, entries: ManualEntryStore
    ) throws -> BudgetTransaction {
        let tx = BudgetTransaction(
            amountMinor: input.total.minorUnits,
            currency: input.total.currency.rawValue,
            amountBaseMinor: entries.baseMinor(for: input.total),
            date: input.date,
            source: .receipt,
            status: .confirmed)
        context.insert(tx)
        tx.category = category
        let name = input.merchantName.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = MerchantNormalizer.normalize(name)
        if !key.isEmpty {
            tx.rawMerchant = name
            let merchant = try entries.findOrCreateMerchant(named: name, key: key)
            tx.merchant = merchant
            if merchant.defaultCategory == nil, let category {
                merchant.defaultCategory = category
            }
        }
        return tx
    }

    /// Comerciantul pentru `PricePoint`: cel al tranzacției, altfel cel din numele de pe bon (găsit/creat).
    private func priceMerchant(
        _ input: ReceiptDraftInput, transaction: BudgetTransaction, entries: ManualEntryStore
    ) throws -> BudgetMerchant? {
        if let existing = transaction.merchant { return existing }
        let name = input.merchantName.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = MerchantNormalizer.normalize(name)
        guard !key.isEmpty else { return nil }
        return try entries.findOrCreateMerchant(named: name, key: key)
    }

    // MARK: - Linii și produse

    /// Produsele existente + indexul de potrivire (cheie proprie, apoi aliasuri — ADR-0004), construit o dată pe bon.
    private struct ProductResolver {
        var index: ProductAliasIndex<UUID>
        var byID: [UUID: BudgetProduct]
    }

    private func loadProducts() throws -> ProductResolver {
        var byID: [UUID: BudgetProduct] = [:]
        var entries: [ProductAliasIndex<UUID>.Entry] = []
        for product in try context.fetch(FetchDescriptor<BudgetProduct>()) {
            byID[product.id] = product
            entries.append(.init(
                id: product.id, canonicalName: product.canonicalName, variant: product.variant, aliases: product.aliases))
        }
        return ProductResolver(index: ProductAliasIndex(entries), byID: byID)
    }

    /// `nil` pentru linii fără nume utilizabil (cheie goală sau doar „Produs” fără variantă).
    private func resolveProduct(for rawName: String, products: inout ProductResolver) -> BudgetProduct? {
        let normalized = ProductNormalizer.normalize(rawName)
        if normalized.key.isEmpty { return nil }
        if normalized.canonicalName == "Produs", normalized.variant == nil { return nil }
        if let id = products.index.resolve(rawName: rawName), let found = products.byID[id] { return found }
        let created = BudgetProduct(canonicalName: normalized.canonicalName, variant: normalized.variant)
        context.insert(created)
        products.byID[created.id] = created
        products.index.add(.init(id: created.id, canonicalName: created.canonicalName, variant: created.variant))
        return created
    }

    private func addLine(
        _ line: ReceiptLine, to receipt: BudgetReceipt, input: ReceiptDraftInput,
        category: BudgetCategory?, merchant: BudgetMerchant?, products: inout ProductResolver
    ) {
        let product = resolveProduct(for: line.rawName, products: &products)
        let unit = unitPriceMinor(for: line)
        let currency = line.lineTotal.currency.rawValue
        let item = BudgetReceiptItem(
            rawText: line.rawName, quantity: line.quantity, unitPriceMinor: unit,
            totalMinor: line.lineTotal.minorUnits, currency: currency)
        context.insert(item)
        item.receipt = receipt
        item.product = product
        item.category = category
        guard let product, unit > 0 else { return }
        let point = BudgetPricePoint(id: item.id, date: input.date, unitPriceMinor: unit, currency: currency)
        context.insert(point)
        point.product = product
        point.merchant = merchant
    }

    /// Prețul unitar dat, altfel `lineTotal / quantity` rotunjit bancar (în `Decimal`).
    private func unitPriceMinor(for line: ReceiptLine) -> Int64 {
        if let given = line.unitPrice { return given.minorUnits }
        let divisor: Decimal = line.quantity > 0 ? line.quantity : 1
        var quotient = Decimal(line.lineTotal.minorUnits) / divisor
        var rounded = Decimal()
        NSDecimalRound(&rounded, &quotient, 0, .bankers)
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    // MARK: - Ștergere

    /// Șterge bonul, liniile (cascade) și `PricePoint`-urile lui. Tranzacția rămâne (confirmată, cu `source`
    /// neschimbat) și produsele rămân. Întoarce `imageFileName` al bonului șters, ca apelantul să poată șterge
    /// fișierul imaginii. La eroare se face `rollback()`, care aruncă modificările nesalvate din context.
    @discardableResult
    func delete(receiptID: UUID) throws -> String? {
        do {
            var descriptor = FetchDescriptor<BudgetReceipt>(predicate: #Predicate { $0.id == receiptID })
            descriptor.fetchLimit = 1
            guard let receipt = try context.fetch(descriptor).first else { throw ReceiptStoreError.receiptNotFound }
            let imageFileName = receipt.imageFileName
            for item in receipt.items {
                try deletePricePoint(for: item)
            }
            context.delete(receipt)
            try context.save()
            return imageFileName
        } catch {
            context.rollback()
            throw error
        }
    }

    private func deletePricePoint(for item: BudgetReceiptItem) throws {
        let itemID = item.id
        let descriptor = FetchDescriptor<BudgetPricePoint>(predicate: #Predicate { $0.id == itemID })
        for point in try context.fetch(descriptor) {
            context.delete(point)
        }
    }
}
