import Foundation
import SwiftData

/// Planul de migrare al store-ului. Toate schemele lansate rămân aici, în ordine crescătoare.
///
/// - V1 → V2 (ADR-0004): lightweight. Singura diferență e `Product.aliases: [String] = []` (câmp nou cu valoare
///   implicită; același tipar ca `Merchant.aliases` din V1). Datele existente nu se transformă.
///
/// Șablon pentru `SchemaV3` (vezi skill-ul `swiftdata-migration`):
/// 1. `App/Persistence/Schema/SchemaV3.swift` copiază modelele din V2 + diferența; V2 NU se atinge după release.
/// 2. Adaugi `SchemaV3.self` la `schemas` și o etapă la `stages` (lightweight sau `.custom` cu loturi de 500 + `context.save()`).
/// 3. Actualizezi typealias-urile din `Models.swift`.
/// 4. Adaugi testul V2→V3 în `App/Tests/Persistence/MigrationTests.swift`.
enum BudgetMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }

    static var stages: [MigrationStage] { [v1ToV2] }

    static let v1ToV2 = MigrationStage.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)

    /// Ultima schemă din plan = cea folosită de app (aceeași cu typealias-urile din `Models.swift`).
    static var currentSchema: any VersionedSchema.Type { schemas[schemas.count - 1] }

    /// Derivată din ultima schemă; singura sursă pentru comparația cu markerul de pe disc.
    static var currentSchemaVersion: Schema.Version { currentSchema.versionIdentifier }
}
