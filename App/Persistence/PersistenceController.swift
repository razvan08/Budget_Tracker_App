import Foundation
import SwiftData

enum PersistenceController {
    /// Deschiderea store-ului de pe disc (calea din app). Ordinea e parte din contract:
    /// 1. director cu protecție de fișiere; 2. `StoreSnapshot.snapshotIfNeeded` (eșec ⇒ aruncă, store-ul NU se deschide);
    /// 3. `ModelContainer` cu `BudgetMigrationPlan`; 4. marker de versiune; 5. `CategorySeeder` (idempotent).
    /// Erorile se propagă. NICIODATĂ ștergere de store ca „fix” (ex. `deleteAllData`). Fără sincronizare: store strict local.
    static func openStore(at url: URL = StoreLocator.storeURL,
                          currentVersion: Schema.Version = BudgetMigrationPlan.currentSchemaVersion,
                          snapshot: StoreSnapshot? = nil,
                          seeder: CategorySeeder = CategorySeeder()) throws -> ModelContainer {
        try StoreLocator.ensureDirectory(url.deletingLastPathComponent())
        let snapshot = snapshot ?? StoreSnapshot(storeURL: url)
        try snapshot.snapshotIfNeeded(currentVersion: currentVersion)

        let container = try makeContainer(url: url)
        // Marker lipsă (eșec de scriere) e sigur: următoarea pornire face doar un snapshot în plus.
        try? snapshot.writeMarker(version: currentVersion)
        try seeder.seedIfNeeded(in: ModelContext(container))
        return container
    }

    /// Container pe schema curentă + plan de migrare. `inMemory`/`url` sunt pentru teste; în app se folosește `openStore`.
    static func makeContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: BudgetMigrationPlan.currentSchema)
        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            config = ModelConfiguration(schema: schema, url: url ?? StoreLocator.storeURL)
        }
        return try ModelContainer(for: schema, migrationPlan: BudgetMigrationPlan.self, configurations: [config])
    }
}
