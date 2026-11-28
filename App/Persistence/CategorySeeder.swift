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
        var byID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let storeIsEmpty = existing.isEmpty

        if !storeIsEmpty, defaults.integer(forKey: Self.versionKey) >= CategorySeed.version { return 0 }

        let flat = CategorySeed.flattened
        // Store gol = instalare nouă (nimic de respectat). Store ne-gol fără marker de ID-uri
        // (defaults pierdute/restaurare) = tratăm tot seed-ul ca deja văzut, ca să nu re-adăugăm nimic.
        var seen: Set<UUID>
        if storeIsEmpty {
            seen = []
        } else if let stored = defaults.stringArray(forKey: Self.seededIDsKey) {
            seen = Set(stored.compactMap(UUID.init))
        } else {
            seen = Set(flat.map { $0.category.id })
        }

        var created = 0
        for (seed, parentID) in flat where byID[seed.id] == nil && !seen.contains(seed.id) {
            var parent: BudgetCategory?
            if let parentID {
                // Părintele de sistem a fost șters de utilizator: nu creăm copilul orfan.
                guard let found = byID[parentID] else { continue }
                parent = found
            }
            let category = BudgetCategory(id: seed.id, name: seed.name, icon: seed.icon,
                                          colorHex: seed.colorHex, sortOrder: seed.sortOrder, isSystem: true)
            context.insert(category)
            category.parent = parent
            byID[seed.id] = category
            created += 1
        }
        try context.save()

        seen.formUnion(flat.map { $0.category.id })
        defaults.set(seen.map(\.uuidString).sorted(), forKey: Self.seededIDsKey)
        defaults.set(CategorySeed.version, forKey: Self.versionKey)
        return created
    }
}
