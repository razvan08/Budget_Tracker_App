import BudgetCore
import Foundation
import SwiftData

struct ProductListItem: Sendable, Hashable, Identifiable {
    var id: UUID
    var title: String
    var categoryID: UUID?
    var priceCount: Int
    var lastPrice: Money?
    var lastDate: Date?
}

enum ProductStoreError: Error, Equatable {
    case emptyName
    case productNotFound
}

/// Sursa de date pentru istoricul de prețuri și drill-down-ul comerciant → produs.
/// Nu schimbă schema; folosește doar modelele `SchemaV1` (prin typealias-uri).
@MainActor
struct ProductStore {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Titlu

    static func title(canonicalName: String, variant: String?) -> String {
        guard let variant, !variant.isEmpty else { return canonicalName }
        return canonicalName + " " + variant
    }

    private static func money(minor: Int64, currency: String) -> Money {
        Money(minorUnits: minor, currency: Currency(rawValue: currency))
    }

    // MARK: - Citire

    /// Toate produsele, sortate după ultima dată de preț (desc, fără preț la final), apoi după titlu.
    func products() throws -> [ProductListItem] {
        var descriptor = FetchDescriptor<BudgetProduct>()
        descriptor.relationshipKeyPathsForPrefetching = [\.pricePoints, \.category]
        let found = try context.fetch(descriptor)
        var items: [ProductListItem] = []
        for product in found {
            items.append(listItem(for: product))
        }
        items.sort(by: Self.isOrderedBefore)
        return items
    }

    private func listItem(for product: BudgetProduct) -> ProductListItem {
        let points = product.pricePoints
        var latest: BudgetPricePoint?
        for point in points {
            if let current = latest, current.date >= point.date { continue }
            latest = point
        }
        var price: Money?
        if let latest {
            price = Self.money(minor: latest.unitPriceMinor, currency: latest.currency)
        }
        return ProductListItem(
            id: product.id,
            title: Self.title(canonicalName: product.canonicalName, variant: product.variant),
            categoryID: product.category?.id,
            priceCount: points.count,
            lastPrice: price,
            lastDate: latest?.date)
    }

    private static func isOrderedBefore(_ lhs: ProductListItem, _ rhs: ProductListItem) -> Bool {
        switch (lhs.lastDate, rhs.lastDate) {
        case let (left?, right?):
            if left != right { return left > right }
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        case (.none, .none):
            break
        }
        return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    }

    /// Observațiile de preț ale produsului (din `PricePoint`), sortate după dată.
    func observations(productID: UUID) throws -> [PriceObservation] {
        var descriptor = FetchDescriptor<BudgetProduct>(predicate: #Predicate { $0.id == productID })
        descriptor.fetchLimit = 1
        descriptor.relationshipKeyPathsForPrefetching = [\.pricePoints]
        guard let product = try context.fetch(descriptor).first else { return [] }
        var result: [PriceObservation] = []
        for point in product.pricePoints {
            let observation = PriceObservation(
                productID: productID,
                date: point.date,
                unitPrice: Self.money(minor: point.unitPriceMinor, currency: point.currency),
                merchantID: point.merchant?.id,
                merchantName: point.merchant?.canonicalName)
            result.append(observation)
        }
        result.sort { $0.date < $1.date }
        return result
    }

    /// Liniile de bon cu data bonului în [start, end); data = data tranzacției, altfel `scannedAt`.
    func productLines(from start: Date, to end: Date) throws -> [ProductLineRecord] {
        var descriptor = FetchDescriptor<BudgetReceiptItem>()
        descriptor.relationshipKeyPathsForPrefetching = [\.receipt, \.product]
        let items = try context.fetch(descriptor)
        var result: [ProductLineRecord] = []
        for item in items {
            guard let receipt = item.receipt else { continue }
            let date: Date = receipt.transaction?.date ?? receipt.scannedAt
            guard date >= start, date < end else { continue }
            result.append(lineRecord(for: item, receipt: receipt, date: date))
        }
        result.sort { $0.date < $1.date }
        return result
    }

    private func lineRecord(for item: BudgetReceiptItem, receipt: BudgetReceipt, date: Date) -> ProductLineRecord {
        var title: String?
        if let product = item.product {
            title = Self.title(canonicalName: product.canonicalName, variant: product.variant)
        }
        return ProductLineRecord(
            productID: item.product?.id,
            title: title,
            lineTotal: Self.money(minor: item.totalMinor, currency: item.currency),
            quantity: item.quantity,
            date: date,
            merchantID: receipt.transaction?.merchant?.id)
    }

    // MARK: - Scriere

    /// Redenumește produsul. Numele se curăță (trim); gol → `emptyName`; variantă goală → `nil`.
    /// La eroare se face `rollback()`, care aruncă TOATE modificările nesalvate din context.
    func rename(productID: UUID, canonicalName: String, variant: String?) throws {
        let name = canonicalName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ProductStoreError.emptyName }
        var cleanVariant: String?
        if let variant {
            let trimmed = variant.trimmingCharacters(in: .whitespacesAndNewlines)
            cleanVariant = trimmed.isEmpty ? nil : trimmed
        }
        do {
            var descriptor = FetchDescriptor<BudgetProduct>(predicate: #Predicate { $0.id == productID })
            descriptor.fetchLimit = 1
            guard let product = try context.fetch(descriptor).first else { throw ProductStoreError.productNotFound }
            product.canonicalName = name
            product.variant = cleanVariant
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
