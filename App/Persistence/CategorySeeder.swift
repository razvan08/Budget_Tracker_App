import BudgetCore
import Foundation
import SwiftData

/// Inserează idempotent categoriile de sistem din `BudgetCore.CategorySeed`.
/// - Nu suprascrie categorii existente (utilizatorul le poate redenumi).
/// - Ține minte ID-urile deja semănate, deci o categorie de sistem ștearsă de utilizator NU revine
///   (nici la o versiune nouă de seed: se adaugă doar ID-uri niciodată văzute).
/// - Dacă store-ul nu are nicio categorie (instalare nouă / store resetat), starea din defaults se ignoră.
struct CategorySeeder {
    static let versionKey = "seed.categories.version"
    static let seededIDsKey = "seed.categories.ids"

    private let defaults: UserDefaults

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? UserDefaults(suiteName: AppGroup.identifier) ?? .standard
    }

    /// Întoarce numărul de categorii inserate.
    @discardableResult
    func seedIfNeeded(in context: ModelContext) throws -> Int {
        let existing = try context.fetch(FetchDescriptor<BudgetCategory>())
        var byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        let storeIsEmpty = existing.isEmpty

        if !storeIsEmpty, defaults.integer(forKey: Self.versionKey) >= CategorySeed.version { return 0 }

        var seen = storeIsEmpty ? Set<UUID>() : Set((defaults.stringArray(forKey: Self.seededIDsKey) ?? []).compactMap(UUID.init))
        let flat = CategorySeed.flattened
        var created: [(BudgetCategory, UUID?)] = []

        for (seed, parentID) in flat where byID[seed.id] == nil && !seen.contains(seed.id) {
            let category = BudgetCategory(id: seed.id, name: seed.name, icon: seed.icon,
                                          colorHex: seed.colorHex, sortOrder: seed.sortOrder, isSystem: true)
            context.insert(category)
            byID[seed.id] = category
            created.append((category, parentID))
        }
        for (category, parentID) in created {
            if let parentID, let parent = byID[parentID] { category.parent = parent }
        }
        try context.save()

        seen.formUnion(flat.map { $0.category.id })
        defaults.set(seen.map(\.uuidString).sorted(), forKey: Self.seededIDsKey)
        defaults.set(CategorySeed.version, forKey: Self.versionKey)
        return created.count
    }
}
