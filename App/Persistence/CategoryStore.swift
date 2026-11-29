import BudgetCore
import Foundation
import SwiftData

/// Ce se întâmplă la ștergerea unei categorii; UI-ul îl arată înainte de confirmare.
struct CategoryDeletionImpact: Sendable, Equatable {
    /// Tranzacțiile categoriei și ale copiilor ei (se mută pe țintă sau rămân fără categorie).
    var transactions: Int
    /// Copiii directi: devin categorii rădăcină, NU se șterg.
    var children: Int
    /// Reguli de categorisire care țintesc categoria: se șterg.
    var rules: Int
    /// Bugete pe categorie: se șterg (cascade).
    var budgets: Int
}

enum CategoryStoreError: Error, Equatable, Sendable {
    case parentNotFound
    /// Ținta reasignării e categoria ștearsă sau un descendent al ei.
    case invalidReassignmentTarget
}

/// CRUD pentru categorii. Nu schimbă schema; folosește doar modelele `SchemaV1` (prin typealias-uri).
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
        let children = c.children
        return CategoryDeletionImpact(
            transactions: c.transactions.count + children.reduce(0) { $0 + $1.transactions.count },
            children: children.count,
            rules: c.rules.count,
            budgets: c.budgets.count)
    }

    @discardableResult
    func delete(_ c: BudgetCategory, reassignTo target: BudgetCategory?) throws -> CategoryDeletionImpact {
        do {
            if let target {
                var cursor: BudgetCategory? = target
                while let node = cursor {
                    if node === c { throw CategoryStoreError.invalidReassignmentTarget }
                    cursor = node.parent
                }
            }
            let impact = try deletionImpact(of: c)
            // Copii luați înainte de orice mutare: relațiile inverse se modifică pe parcurs.
            let children = c.children
            for owner in [c] + children {
                for tx in owner.transactions { tx.category = target }
                for split in owner.splits { split.category = target }
                for item in owner.receiptItems { item.category = target }
                for product in owner.products { product.category = target }
            }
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
            var siblings = try siblings(of: c.parent?.id)
            siblings.removeAll { $0 === c }
            siblings.insert(c, at: min(max(toIndex, 0), siblings.count))
            for (index, sibling) in siblings.enumerated() { sibling.sortOrder = index }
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
