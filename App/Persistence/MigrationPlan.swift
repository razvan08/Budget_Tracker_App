import Foundation
import SwiftData

/// Planul de migrare al store-ului. Toate schemele lansate rămân aici, în ordine crescătoare.
///
/// Șablon pentru `SchemaV2` (vezi skill-ul `swiftdata-migration`):
/// 1. `App/Persistence/Schema/SchemaV2.swift` copiază modelele din V1 + diferența; V1 NU se atinge.
/// 2. Adaugi `SchemaV2.self` la `schemas` și o etapă la `stages`:
///    ```swift
///    // Lightweight: câmp opțional / cu valoare implicită, model nou.
///    static let v1ToV2 = MigrationStage.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)
///
///    // Custom: transformări de date. Lucrează pe loturi de 500 și face `try context.save()` la fiecare.
///    static let v1ToV2 = MigrationStage.custom(
///        fromVersion: SchemaV1.self, toVersion: SchemaV2.self,
///        willMigrate: nil,
///        didMigrate: { context in /* transformă datele, pe loturi */ try context.save() }
///    )
///    ```
/// 3. Actualizezi typealias-urile din `Models.swift` la `SchemaV2`.
/// 4. Adaugi testul V1→V2 în `App/Tests/Persistence/MigrationTests.swift` (vezi comentariul de acolo).
enum BudgetMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }

    static var stages: [MigrationStage] { [] }

    /// Ultima schemă din plan = cea folosită de app (aceeași cu typealias-urile din `Models.swift`).
    static var currentSchema: any VersionedSchema.Type { schemas[schemas.count - 1] }

    /// Derivată din ultima schemă; singura sursă pentru comparația cu markerul de pe disc.
    static var currentSchemaVersion: Schema.Version { currentSchema.versionIdentifier }
}
