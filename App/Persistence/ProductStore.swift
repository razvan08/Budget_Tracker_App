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

/// Sursa de date pentru istoricul de prețuri și drill-down-ul comerciant → produs.
/// Nu schimbă schema; folosește doar modelele din schema curentă (prin typealias-uri).
@MainActor
struct ProductStore {
    let context: ModelContext
    /// Snapshot `premerge` făcut înainte de orice unire. Injectabil pentru teste; implicit `StoreSnapshot.forceSnapshot`.
    private let premergeSnapshot: @MainActor () throws -> Void

    init(context: ModelContext, premergeSnapshot: (@MainActor () throws -> Void)? = nil) {
        self.context = context
        self.premergeSnapshot = premergeSnapshot ?? { try Self.defaultPremergeSnapshot() }
    }

    private static func defaultPremergeSnapshot() throws {
        try StoreSnapshot(storeURL: StoreLocator.storeURL).forceSnapshot(label: StoreSnapshot.premergeLabel)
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
}

enum ProductRenameResult: Equatable {
    case renamed
    case unchanged
    case conflict(existingID: UUID)
}

enum ProductStoreError: Error, Equatable {
    case notFound
    case invalidName
    case mergeIntoSelf
    case snapshotFailed
    /// Verificarea de dinaintea ștergerii surselor a eșuat (au rămas prețuri/linii); nimic nu s-a scris.
    case integrityCheckFailed
}

// MARK: - Redenumire și unire (ADR-0004 §3, §4, §7)

@MainActor
extension ProductStore {
    private func fetchProduct(_ id: UUID) throws -> BudgetProduct? {
        var descriptor = FetchDescriptor<BudgetProduct>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private static func entry(of product: BudgetProduct) -> ProductAliasIndex<UUID>.Entry {
        .init(id: product.id, canonicalName: product.canonicalName, variant: product.variant, aliases: product.aliases)
    }

    /// Redenumire: numele vechi devine alias; la conflict (cheia nouă sau un alias rezultat aparține altui produs)
    /// nu se scrie nimic. Titlu identic → `.unchanged` (fără scriere); aceeași cheie, text diferit → `.renamed` fără alias.
    func rename(_ productID: UUID, canonicalName: String, variant: String?) throws -> ProductRenameResult {
        let name = canonicalName.trimmingCharacters(in: .whitespacesAndNewlines)
        var newVariant = variant?.trimmingCharacters(in: .whitespacesAndNewlines)
        if newVariant?.isEmpty == true { newVariant = nil }
        let newTitle = ProductAliasIndex<UUID>.title(canonicalName: name, variant: newVariant)
        let newKey = ProductAliasIndex<UUID>.key(forTitle: newTitle)
        guard !newKey.isEmpty else { throw ProductStoreError.invalidName }
        guard let product = try fetchProduct(productID) else { throw ProductStoreError.notFound }

        let old = Self.entry(of: product)
        if product.canonicalName == name && product.variant == newVariant { return .unchanged }
        if old.key == newKey {
            // Aceeași cheie, text diferit (litere mari, diacritice, spații): se aplică textul, fără alias.
            do {
                product.canonicalName = name
                product.variant = newVariant
                try context.save()
                return .renamed
            } catch {
                context.rollback()
                throw error
            }
        }

        let others = try context.fetch(FetchDescriptor<BudgetProduct>())
            .filter { $0.id != productID }
            .map(Self.entry(of:))
        let index = ProductAliasIndex<UUID>(others)
        if let existing = index.owner(ofKey: newKey) { return .conflict(existingID: existing) }
        let aliases = ProductAliasIndex<UUID>.renamedAliases(old: old, newCanonical: name, newVariant: newVariant)
        for alias in aliases {
            if let existing = index.owner(ofKey: ProductAliasIndex<UUID>.key(forTitle: alias)) {
                return .conflict(existingID: existing)
            }
        }

        do {
            product.canonicalName = name
            product.variant = newVariant
            product.aliases = aliases
            try context.save()
            return .renamed
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Impactul unirii, pentru ecranul de confirmare.
    func mergeImpact(sources: [UUID]) throws -> (pricePoints: Int, receiptLines: Int) {
        var prices = 0
        var lines = 0
        for id in Set(sources) {
            guard let product = try fetchProduct(id) else { throw ProductStoreError.notFound }
            prices += product.pricePoints.count
            lines += product.receiptItems.count
        }
        return (prices, lines)
    }

    /// Unire atomică. Snapshot `premerge` înainte de orice scriere; eșec → nimic scris.
    /// Contextul trebuie să nu aibă modificări nesalvate ale altor apelanți (se salvează înainte de snapshot,
    /// ca fișierele copiate să includă tot).
    func merge(sources: [UUID], into targetID: UUID) throws {
        let sourceIDs = Array(Set(sources))
        guard !sourceIDs.contains(targetID) else { throw ProductStoreError.mergeIntoSelf }
        guard !sourceIDs.isEmpty else { return }
        guard let target = try fetchProduct(targetID) else { throw ProductStoreError.notFound }
        var sourceProducts: [BudgetProduct] = []
        for id in sourceIDs {
            guard let product = try fetchProduct(id) else { throw ProductStoreError.notFound }
            sourceProducts.append(product)
        }

        do {
            if context.hasChanges { try context.save() }
            try premergeSnapshot()
        } catch {
            throw ProductStoreError.snapshotFailed
        }

        do {
            let aliases = ProductAliasIndex<UUID>.mergedAliases(
                target: Self.entry(of: target), sources: sourceProducts.map(Self.entry(of:)))
            if target.category == nil {
                target.category = sourceProducts.lazy.compactMap(\.category).first
            }
            for source in sourceProducts {
                for point in Array(source.pricePoints) { point.product = target }
                for item in Array(source.receiptItems) { item.product = target }
            }
            for source in sourceProducts where !source.pricePoints.isEmpty || !source.receiptItems.isEmpty {
                throw ProductStoreError.integrityCheckFailed
            }
            target.aliases = aliases
            for source in sourceProducts { context.delete(source) }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Impactul ștergerii, pentru ecranul de confirmare: prețuri care se șterg (cascade) și
    /// linii de bon care rămân, dar pierd legătura cu produsul (nullify).
    func deleteImpact(_ productID: UUID) throws -> (pricePoints: Int, receiptLines: Int) {
        guard let product = try fetchProduct(productID) else { throw ProductStoreError.notFound }
        return (product.pricePoints.count, product.receiptItems.count)
    }

    /// Ștergere atomică a unui produs. Snapshot de siguranță înainte de orice scriere; eșec → nimic scris.
    /// PricePoint-urile produsului se șterg (cascade); liniile de bon și bonurile rămân (`product` devine nil).
    func delete(_ productID: UUID) throws {
        guard let product = try fetchProduct(productID) else { throw ProductStoreError.notFound }
        let expectedLines = product.receiptItems.count

        do {
            if context.hasChanges { try context.save() }
            try premergeSnapshot()
        } catch {
            throw ProductStoreError.snapshotFailed
        }

        do {
            let linesBefore = try context.fetchCount(FetchDescriptor<BudgetReceiptItem>())
            context.delete(product)
            try context.save()
            // Verificare explicită: produsul a dispărut, liniile de bon au rămas toate.
            let linesAfter = try context.fetchCount(FetchDescriptor<BudgetReceiptItem>())
            guard try fetchProduct(productID) == nil,
                  linesAfter == linesBefore, expectedLines <= linesAfter else {
                throw ProductStoreError.integrityCheckFailed
            }
        } catch {
            context.rollback()
            throw error
        }
    }
}
