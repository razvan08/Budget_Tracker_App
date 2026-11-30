import BudgetCore
import Foundation
import SwiftData

/// Ce se întâmplă la ștergerea unei categorii; UI-ul îl arată înainte de confirmare.
struct CategoryDeletionImpact: Sendable, Equatable {
    /// Doar tranzacțiile categoriei însăși (se mută pe țintă sau rămân fără categorie).
    /// Tranzacțiile copiilor NU sunt afectate: copiii devin rădăcini și le păstrează.
    var transactions: Int
    /// Copiii directi: devin categorii rădăcină, NU se șterg (își păstrează conținutul).
    var children: Int
    /// Reguli de categorisire care țintesc categoria: se șterg.
    var rules: Int
    /// Bugete pe categorie: se șterg (cascade).
    var budgets: Int
}

enum CategoryStoreError: Error, Equatable, Sendable {
    case parentNotFound
    /// Ținta reasignării e chiar categoria ștearsă (copiii ei sunt valizi: devin rădăcini).
    case invalidReassignmentTarget
}

/// CRUD pentru categorii. Nu schimbă schema; folosește doar modelele din schema curentă (prin typealias-uri).
/// Validarea de nume/ierarhie e în `BudgetCore.CategoryHierarchy`. Nu atinge `CategorySeeder`:
/// o categorie de sistem ștearsă nu revine (seeder-ul ține minte ID-urile deja semănate).
@MainActor
struct CategoryStore {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func nodes() throws -> [CategoryNode] {
        try context.fetch(FetchDescriptor<BudgetCategory>()).map(Self.node(from:))
    }

    @discardableResult
    func create(name: String, icon: String, colorHex: String, parentID: UUID?) throws -> BudgetCategory {
        do {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if let error = CategoryHierarchy.validate(name: trimmed, parentID: parentID, editing: nil, in: try nodes()) {
                throw error
            }
            let parent = try fetchParent(id: parentID)
            let category = BudgetCategory(name: trimmed, icon: icon, colorHex: colorHex,
                                          sortOrder: try nextSortOrder(parentID: parentID), isSystem: false)
            context.insert(category)
            category.parent = parent
            try context.save()
            return category
        } catch {
            context.rollback()
            throw error
        }
    }

    func update(_ c: BudgetCategory, name: String, icon: String, colorHex: String, parentID: UUID?) throws {
        do {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if let error = CategoryHierarchy.validate(name: trimmed, parentID: parentID, editing: c.id, in: try nodes()) {
                throw error
            }
            let parent = try fetchParent(id: parentID)
            if c.parent?.id != parentID {
                // Mutată sub alt părinte: la sfârșitul noilor frați.
                c.sortOrder = try nextSortOrder(parentID: parentID, excluding: c.id)
                c.parent = parent
            }
            c.name = trimmed
            c.icon = icon
            c.colorHex = colorHex
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    func deletionImpact(of c: BudgetCategory) throws -> CategoryDeletionImpact {
        CategoryDeletionImpact(
            transactions: c.transactions.count,
            children: c.children.count,
            rules: c.rules.count,
            budgets: c.budgets.count)
    }

    @discardableResult
    func delete(_ c: BudgetCategory, reassignTo target: BudgetCategory?) throws -> CategoryDeletionImpact {
        do {
            // Doar categoria însăși e țintă invalidă; copiii ei devin rădăcini după ștergere.
            if let target, target === c { throw CategoryStoreError.invalidReassignmentTarget }
            let impact = try deletionImpact(of: c)
            // Copii luați înainte de orice mutare: relațiile inverse se modifică pe parcurs.
            let children = c.children
            // Doar ce aparține direct categoriei șterse; copiii își păstrează conținutul.
            for tx in c.transactions { tx.category = target }
            for split in c.splits { split.category = target }
            for item in c.receiptItems { item.category = target }
            for product in c.products { product.category = target }
            for merchant in c.merchants { merchant.defaultCategory = target }
            for rule in c.rules { context.delete(rule) }
            // Copiii devin rădăcini, la sfârșitul listei de rădăcini (fără coliziuni de sortOrder).
            var order = try nextSortOrder(parentID: nil, excluding: c.id)
            for child in children.sorted(by: { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }) {
                child.parent = nil
                child.sortOrder = order
                order += 1
            }
            context.delete(c) // bugetele pe categorie pleacă prin cascade
            try context.save()
            return impact
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Reordonează `c` printre frații ei; `sortOrder` se rescrie 0…n. `toIndex` e limitat la interval.
    func move(_ c: BudgetCategory, toIndex: Int) throws {
        do {
            var ordered = try siblings(of: c.parent?.id)
            ordered.removeAll { $0 === c }
            ordered.insert(c, at: min(max(toIndex, 0), ordered.count))
            for (index, sibling) in ordered.enumerated() { sibling.sortOrder = index }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    // MARK: - Intern

    private static func node(from c: BudgetCategory) -> CategoryNode {
        CategoryNode(id: c.id, name: c.name, parentID: c.parent?.id, sortOrder: c.sortOrder)
    }

    private func fetchParent(id: UUID?) throws -> BudgetCategory? {
        guard let id else { return nil }
        var descriptor = FetchDescriptor<BudgetCategory>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let found = try context.fetch(descriptor).first else { throw CategoryStoreError.parentNotFound }
        return found
    }

    private func siblings(of parentID: UUID?) throws -> [BudgetCategory] {
        try context.fetch(FetchDescriptor<BudgetCategory>())
            .filter { $0.parent?.id == parentID }
            .sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
    }

    private func nextSortOrder(parentID: UUID?, excluding: UUID? = nil) throws -> Int {
        let maxOrder = try siblings(of: parentID).filter { $0.id != excluding }.map(\.sortOrder).max()
        return (maxOrder ?? -1) + 1
    }
}
