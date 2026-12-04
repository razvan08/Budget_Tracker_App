import BudgetCore
import Foundation
import Observation
import SwiftData
import SwiftUI

/// Formatări comune ecranelor de produse.
enum ProductFormat {
    static let locale = Locale(identifier: "ro_RO")

    static func date(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
    }

    static func priceCountText(_ count: Int) -> String {
        String(localized: "Prețuri: \(count)")
    }
}

/// Cerere de ștergere a unui produs, cu impactul calculat înainte de confirmare.
struct ProductDeletionRequest: Identifiable, Equatable {
    let id: UUID
    let title: String
    let pricePoints: Int
    let receiptLines: Int

    var message: String {
        String(
            localized:
                "Se șterg \(pricePoints) prețuri. Cele \(receiptLines) linii de bon rămân, fără legătură cu produsul.")
    }
}

/// Logica comună de ștergere (lista și detaliul); calculul și scrierea rămân în `ProductStore`.
@MainActor
enum ProductDeletion {
    static func request(id: UUID, title: String, context: ModelContext) throws -> ProductDeletionRequest {
        let impact = try ProductStore(context: context).deleteImpact(id)
        return ProductDeletionRequest(
            id: id, title: title, pricePoints: impact.pricePoints, receiptLines: impact.receiptLines)
    }

    static func delete(_ id: UUID, context: ModelContext) throws {
        try ProductStore(context: context).delete(id)
    }

    static func message(for error: Error) -> String {
        switch error as? ProductStoreError {
        case .notFound?:
            return String(localized: "Produsul nu mai există.")
        case .snapshotFailed?, .integrityCheckFailed?:
            return String(localized: "Nu am putut șterge produsul în siguranță. Nu s-a modificat nimic.")
        default:
            return String(localized: "Nu am putut șterge produsul. Încearcă din nou.")
        }
    }
}

/// Lista de produse + căutare. Datele vin din `ProductStore`.
@MainActor @Observable
final class ProductsModel {
    private(set) var items: [ProductListItem] = []
    private(set) var loadError: String?
    var query: String = ""
    /// Ștergerea în așteptarea confirmării.
    var pendingDeletion: ProductDeletionRequest?
    var deleteError: String?

    var visibleItems: [ProductListItem] { Self.filter(items, query: query) }

    func load(context: ModelContext) {
        do {
            items = try ProductStore(context: context).products()
            loadError = nil
        } catch {
            items = []
            loadError = String(localized: "Nu am putut încărca produsele. Încearcă din nou.")
        }
    }

    /// Calculează impactul și cere confirmarea; la eroare setează `deleteError`.
    func requestDelete(_ item: ProductListItem, context: ModelContext) {
        do {
            pendingDeletion = try ProductDeletion.request(id: item.id, title: item.title, context: context)
        } catch {
            deleteError = ProductDeletion.message(for: error)
        }
    }

    /// `true` dacă produsul a fost șters; lista se reîncarcă în ambele cazuri.
    @discardableResult
    func delete(_ id: UUID, context: ModelContext) -> Bool {
        pendingDeletion = nil
        defer { load(context: context) }
        do {
            try ProductDeletion.delete(id, context: context)
            return true
        } catch {
            deleteError = ProductDeletion.message(for: error)
            return false
        }
    }

    /// Căutare fără diferență de majuscule sau diacritice; interogarea goală returnează tot.
    static func filter(_ items: [ProductListItem], query: String) -> [ProductListItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return items }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return items.filter { $0.title.range(of: needle, options: options) != nil }
    }
}

/// Detaliul unui produs: sumar, istoric pentru chart și comparația pe magazine (calculele sunt în `PriceStats`).
@MainActor @Observable
final class ProductDetailModel {
    let productID: UUID
    private(set) var summary: PriceSummary?
    private(set) var history: [PriceObservation] = []
    private(set) var stores: [StorePrice] = []
    private(set) var loadError: String?
    private(set) var canonicalName = ""
    private(set) var variant: String?
    private(set) var aliases: [String] = []
    private(set) var renameError: String?
    /// Produsul existent care blochează redenumirea (oferta de unire).
    private(set) var conflict: ProductListItem?

    init(productID: UUID) {
        self.productID = productID
    }

    func load(context: ModelContext) {
        do {
            loadIdentity(context: context)
            let observations = try ProductStore(context: context).observations(productID: productID)
            let currency = BudgetStore.baseCurrency
            history = PriceStats.history(for: productID, observations, currency: currency)
            summary = PriceStats.summary(for: productID, observations, currency: currency)
            stores = PriceStats.storeComparison(for: productID, observations, currency: currency)
            loadError = nil
        } catch {
            summary = nil
            history = []
            stores = []
            loadError = String(localized: "Nu am putut încărca prețurile. Încearcă din nou.")
        }
    }

    private func loadIdentity(context: ModelContext) {
        let id = productID
        var descriptor = FetchDescriptor<BudgetProduct>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let product = try? context.fetch(descriptor).first else { return }
        canonicalName = product.canonicalName
        variant = product.variant
        aliases = product.aliases
    }

    var title: String? {
        canonicalName.isEmpty ? nil : ProductStore.title(canonicalName: canonicalName, variant: variant)
    }

    /// `true` dacă s-a încheiat (redenumit sau neschimbat); la conflict păstrează `conflict` pentru alertă.
    func rename(_ draft: ProductRenameDraft, context: ModelContext) -> Bool {
        guard draft.isValid else { return false }
        do {
            let store = ProductStore(context: context)
            switch try store.rename(productID, canonicalName: draft.trimmedName, variant: draft.normalizedVariant) {
            case .renamed:
                load(context: context)
                return true
            case .unchanged:
                return true
            case .conflict(let existingID):
                conflict = try store.products().first { $0.id == existingID }
                if conflict == nil { renameError = Self.renameFailure }
                return conflict == nil
            }
        } catch {
            renameError = Self.renameFailure
            return false
        }
    }

    /// Ștergerea în așteptarea confirmării și eroarea ultimei încercări.
    var pendingDeletion: ProductDeletionRequest?
    var deleteError: String?

    func requestDelete(context: ModelContext) {
        do {
            pendingDeletion = try ProductDeletion.request(
                id: productID, title: title ?? "", context: context)
        } catch {
            deleteError = ProductDeletion.message(for: error)
        }
    }

    /// `true` dacă produsul a fost șters (ecranul trebuie închis).
    func delete(context: ModelContext) -> Bool {
        pendingDeletion = nil
        do {
            try ProductDeletion.delete(productID, context: context)
            return true
        } catch {
            deleteError = ProductDeletion.message(for: error)
            return false
        }
    }

    func clearConflict() { conflict = nil }
    func clearRenameError() { renameError = nil }

    static var renameFailure: String { String(localized: "Nu am putut redenumi produsul. Încearcă din nou.") }

    /// „Recunoscut și ca: A, B”; `nil` fără aliasuri.
    var aliasesText: String? {
        guard !aliases.isEmpty else { return nil }
        return String(localized: "Recunoscut și ca: \(aliases.joined(separator: ", "))")
    }

    // MARK: - Helperi (statici, testabili)

    /// „+0,50 lei (+4,2%)”; doar suma dacă procentul nu se poate calcula; `nil` la un singur preț.
    static func changeText(_ summary: PriceSummary) -> String? {
        guard let change = summary.changeFromPrevious else { return nil }
        let amount = MoneyFormatter.format(change, showSign: true)
        guard let ratio = summary.changeRatio else { return amount }
        return amount + " (" + percentText(ratio) + ")"
    }

    static func percentText(_ ratio: Decimal) -> String {
        let magnitude: Decimal = ratio < 0 ? -ratio : ratio
        let style = Decimal.FormatStyle.Percent(locale: ProductFormat.locale).precision(.fractionLength(1))
        let text = magnitude.formatted(style)
        if ratio > 0 { return "+" + text }
        if ratio < 0 { return "-" + text }
        return text
    }

    /// Roșu dacă prețul a crescut, cyan dacă a scăzut, alb estompat dacă e neschimbat sau necunoscut.
    static func changeColor(_ change: Money?) -> Color {
        guard let change else { return Color.white.opacity(0.7) }
        if change.minorUnits > 0 { return Neon.red }
        if change.minorUnits < 0 { return Neon.cyan }
        return Color.white.opacity(0.7)
    }

    /// Badge-ul „Cel mai ieftin” are sens doar când există cel puțin două magazine.
    static func showsCheapestBadge(_ store: StorePrice, among stores: [StorePrice]) -> Bool {
        stores.count > 1 && store.isCheapest
    }

    static func storeName(_ store: StorePrice) -> String {
        store.merchantName ?? String(localized: "Necunoscut")
    }

    static func chartSummary(title: String, summary: PriceSummary) -> String {
        let count = summary.count
        let low = MoneyFormatter.format(summary.minimum)
        let high = MoneyFormatter.format(summary.maximum)
        let last = MoneyFormatter.format(summary.last.unitPrice)
        return String(localized: "Evoluția prețului pentru \(title): \(count) observații, între \(low) și \(high), ultimul preț \(last)")
    }
}
