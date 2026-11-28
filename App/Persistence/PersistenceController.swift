import Foundation
import SwiftData

enum PersistenceController {
    /// Deschide containerul pe schema curentă. `url` e doar pentru teste; în app se folosește `StoreLocator`.
    /// Fără sincronizare: app-ul nu are entitlement iCloud, deci store-ul rămâne strict local.
    ///
    /// TODO(M1, task următor): `MigrationPlan` + `StoreSnapshot` — odată ce există, deschiderea devine
    /// `ModelContainer(for: schema, migrationPlan: MigrationPlan.self, configurations: [config])`, după snapshot.
    /// NU adăuga `deleteAllData` ca „fix” la erori de deschidere: erorile se propagă.
    static func makeContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            config = ModelConfiguration(schema: schema, url: url ?? StoreLocator.storeURL)
        }
        return try ModelContainer(for: schema, configurations: [config])
    }
}
