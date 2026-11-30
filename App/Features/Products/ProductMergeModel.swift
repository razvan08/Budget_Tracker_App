import Foundation
import Observation
import SwiftData

/// Ciorna formularului de redenumire (validare pură, testabilă).
struct ProductRenameDraft: Equatable {
    var name: String
    var variant: String

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Varianta goală sau doar spații devine `nil`.
    var normalizedVariant: String? {
        let text = variant.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    var isValid: Bool { !trimmedName.isEmpty }
}

/// Starea fluxului de unire: alegerea surselor, confirmarea cu impactul, execuția.
/// Ținta e produsul curent (sau cel existent, când vine dintr-un conflict de redenumire).
@MainActor @Observable
final class ProductMergeModel: Identifiable {
    nonisolated var id: UUID { targetID }
    enum Phase: Equatable { case picking, confirming }

    let targetID: UUID
    let targetTitle: String
    private(set) var candidates: [ProductListItem] = []
    private(set) var phase: Phase = .picking
    private(set) var pricePoints = 0
    private(set) var receiptLines = 0
    private(set) var errorMessage: String?
    var selected: Set<UUID>
    var query = ""
    /// Construiește store-ul; injectabil în teste (ex. snapshot `premerge` fals, ca să nu atingă store-ul real).
    @ObservationIgnored private let makeStore: @MainActor (ModelContext) -> ProductStore

    init(targetID: UUID, targetTitle: String, preselected: Set<UUID> = [],
         makeStore: @escaping @MainActor (ModelContext) -> ProductStore = { ProductStore(context: $0) }) {
        self.targetID = targetID
        self.targetTitle = targetTitle
        self.selected = preselected
        self.makeStore = makeStore
    }

    var visibleCandidates: [ProductListItem] { ProductsModel.filter(candidates, query: query) }
    var canContinue: Bool { !selected.isEmpty }

    /// Sursele alese, în ordinea listei (deterministic).
    var selectedItems: [ProductListItem] { candidates.filter { selected.contains($0.id) } }

    func loadCandidates(context: ModelContext) {
        do {
            let all = try makeStore(context).products()
            candidates = all.filter { $0.id != targetID }
            selected.formIntersection(candidates.map(\.id))
            errorMessage = nil
        } catch {
            candidates = []
            errorMessage = Self.genericError
        }
    }

    func toggle(_ id: UUID) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    func goToConfirmation(context: ModelContext) {
        guard canContinue else { return }
        do {
            let impact = try makeStore(context).mergeImpact(sources: selectedItems.map(\.id))
            pricePoints = impact.pricePoints
            receiptLines = impact.receiptLines
            phase = .confirming
        } catch {
            errorMessage = Self.genericError
        }
    }

    func backToPicking() { phase = .picking }

    /// `true` dacă unirea a reușit. Fiecare unire face singură copia de siguranță (în `ProductStore`).
    func confirm(context: ModelContext) -> Bool {
        do {
            try makeStore(context).merge(sources: selectedItems.map(\.id), into: targetID)
            return true
        } catch {
            errorMessage = Self.genericError
            return false
        }
    }

    func dismissError() { errorMessage = nil }

    // MARK: - Texte

    var impactText: String {
        String(localized: "Se mută \(pricePoints) prețuri și \(receiptLines) linii de bon în «\(targetTitle)».")
    }

    var deletionText: String {
        let names = selectedItems.map { "«" + $0.title + "»" }.formatted(.list(type: .and, width: .standard))
        return String(localized: "\(names) vor fi șterse. Numele lor vor fi recunoscute automat la scanările următoare.")
    }

    static var genericError: String {
        String(localized: "Nu am putut uni produsele. Nu s-a modificat nimic. Încearcă din nou.")
    }
}
