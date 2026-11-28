---
name: swiftdata-migration
description: Procedura obligatorie pentru orice schimbare a modelelor SwiftData (câmp nou, redenumire, relație, model nou) fără pierderi de date pe telefon. Folosește-l înainte să atingi App/Persistence/Schema.
---

# Schimbarea schemei SwiftData fără pierderi de date

## Reguli
1. O schemă care a ajuns într-un release e **înghețată**. După primul release, adaugă `file:App/Persistence/Schema/SchemaVN.swift` în `.claude/frozen.txt` (cu aprobarea utilizatorului, prin orchestrator).
2. Orice schimbare = `SchemaV(N+1)` nou, care **copiază** modelele și aplică diferența.
3. Aplicația folosește mereu modelele din ultima schemă, prin typealias:
   ```swift
   typealias Transaction = SchemaV2.Transaction
   ```

## Pași
1. **Schema nouă**: `App/Persistence/Schema/SchemaV2.swift`
   ```swift
   enum SchemaV2: VersionedSchema {
       static let versionIdentifier = Schema.Version(2, 0, 0)
       static var models: [any PersistentModel.Type] { [Transaction.self, Category.self /* … */] }
       @Model final class Transaction { /* copia din V1 + schimbarea */ }
   }
   ```
2. **Etapa de migrare** în `App/Persistence/MigrationPlan.swift`:
   - Lightweight dacă doar adaugi un câmp opțional sau cu valoare implicită, ori un model nou:
     ```swift
     .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)
     ```
   - Custom dacă transformi date (redenumire cu `@Attribute(originalName:)`, split, recalculare):
     ```swift
     .custom(fromVersion:toVersion:willMigrate:didMigrate:)
     ```
     Transformarea se face în `didMigrate`, pe loturi de 500, cu `try context.save()`.
3. **Typealias-uri** actualizate la V2.
4. **Fixture sintetic**: generează un store V1 în `App/Tests/Fixtures/Synthetic/` (din cod de test, cu date inventate) sau creează-l în test, înainte de migrare.
5. **Test de migrare** în `App/Tests/Persistence/MigrationTests.swift`:
   - creezi store V1 cu date → deschizi cu `MigrationPlan` → verifici că toate entitățile, sumele și relațiile au rămas;
   - verifici că un câmp nou are valoarea implicită corectă.
6. **Snapshot**: `StoreSnapshot` face backup automat înainte de deschidere. Verifică faptul că testul acoperă și calea de rollback.
7. **Raport**: în **Riscuri** scrii „Migrare V1→V2: <lightweight/custom>, impact asupra datelor: <…>”. Orchestratorul îl va anunța pe utilizator înainte de release.

## Interzis
- Ștergerea unui câmp cu date fără migrare custom care le mută.
- Schimbarea tipului unui câmp existent în aceeași versiune.
- `try? container.deleteAllData()` ca „fix” pentru erori de migrare.
