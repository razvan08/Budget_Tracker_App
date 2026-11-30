# ADR-0004: Aliasuri de produs — redenumire și unire (SchemaV2)

- **Status:** acceptat (schimbarea de schemă aprobată de utilizator pentru M7, release separat v0.10.0, cu backup înainte)
- **Data:** 2026-11-30

## Context
- `ReceiptStore` potrivește liniile de bon cu produsele după cheia `ProductNormalizer.normalize(canonicalName + " " + variant).key`, recalculată la fiecare scanare. Cheia nu se persistă (`ProductNormalizer.keyVersion`).
- Dacă redenumim un produs, cheia lui se schimbă și bonurile următoare creează un duplicat. Unirea a două produse are aceeași problemă, pentru că sursa dispare. De aceea `ProductStore` amână redenumirea până apare un alias persistent.
- Constrângeri: date doar locale; `SchemaV1` e înghețată (`.claude/frozen.txt`); nu avem Mac local, deci migrarea se verifică doar în CI; aplicația se instalează prin AltStore peste versiunea existentă, iar pe telefon există deja produse și prețuri reale.

## Decizie
**`SchemaV2` adaugă un singur câmp, `Product.aliases: [String] = []`, cu migrare lightweight V1→V2. Potrivirea la scanare caută întâi cheia numelui canonic, apoi cheile aliasurilor, prin logică pură din BudgetCore (`ProductAliasIndex`). Unirea și redenumirea se fac în `ProductStore`, atomic.**

### 1. SchemaV2
- `App/Persistence/Schema/SchemaV2.swift` are `versionIdentifier = Schema.Version(2, 0, 0)` și copiază **toate** cele 12 modele din V1, deoarece relațiile inverse trebuie să indice tipurile `SchemaV2.*`. Numele entităților rămân aceleași, iar V1 nu se modifică.
- Singura diferență este în `Product`:
  ```swift
  /// Nume anterioare (text normalizat „canonical variant”, NU text brut OCR și NU cheia împăturită).
  var aliases: [String] = []
  ```
- Aliasul se păstrează ca titlu produs de normalizator (`canonicalName + " " + variant`), nu ca `key`. Cheia se recalculează la încărcare, la fel cum se procedează azi cu `canonicalName`. Astfel aliasurile rămân valide dacă `keyVersion` se schimbă, fără o migrare de date. Cheia (lowercase, fără diacritice) nu se poate inversa, deci nu ar putea fi recalculată.
- **Indexul compus `[statusRaw, date]` pe `Transaction` nu intră în V2.** Nu avem o problemă de performanță măsurată: setul de date e personal, de ordinul miilor de rânduri, și există deja indexuri simple pe `date` și pe `statusRaw`. Diferența V2 rămâne minimă și ușor de atribuit unei cauze dacă migrarea pică. Nici nu e sigur cum tratează SwiftData o schimbare care conține doar un index (dacă intră în hash-ul versiunii, dacă indexul se creează la lightweight). Îl adăugăm la prima schimbare de schemă reală viitoare (V3), dacă profilarea îl justifică.
- `Models.swift`: toate cele 12 typealias-uri trec pe `SchemaV2.*`.

### 2. Migrarea V1→V2
- `MigrationPlan`: `schemas = [SchemaV1.self, SchemaV2.self]`, `stages = [.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)]`. E un câmp nou cu valoare implicită de tipul `[String]`, deja folosit în V1 la `Merchant.aliases`, deci nu e nevoie de etapă custom.
- Garanții la deschidere, fără cod nou: markerul are versiunea 1.0.0, care e mai mică decât 2.0.0, deci `snapshotIfNeeded` face snapshot înainte de `ModelContainer`. Dacă snapshot-ul eșuează, store-ul nu se deschide. Markerul se scrie la 2.0.0 numai după o deschidere reușită. Este interzis `deleteAllData`.
- **Test obligatoriu** în `App/Tests/Persistence/MigrationTests.swift`:
  1. Se creează un store V1 cu `MigrationHarness.populateV1` plus un nou `MigrationHarness.populateV1Products`: 2 produse (unul cu `variant`, altul fără), 3 `PricePoint` legate de un `Merchant`, un `Receipt` cu 2 `ReceiptItem` legate de produse. Schema se dă explicit (`SchemaV1.self`).
  2. Store-ul se deschide cu `PersistenceController.openStore` (planul curent, versiunea 2.0.0).
  3. Se verifică `verifyV1Data` și `verifyV1Products` (numărul de entități, sumele `Int64`, relațiile produs↔preț↔comerciant↔linie), apoi că `aliases == []` pe toate produsele.
  4. Snapshot-ul există și are eticheta `v1.0.0`. Restaurarea lui produce un store V1 citibil cu `SchemaV1` (rollback). Markerul e 2.0.0. A doua deschidere nu creează alt snapshot.
  5. Round-trip: se scrie `aliases = ["Lapte Brand Test 1L"]`, store-ul se redeschide și valoarea e păstrată.
  - Testul existent V1→current rămâne neschimbat.

### 3. Unire și redenumire (`ProductStore`)
- **Unire** `merge(sources: [UUID], into target: UUID)`:
  - Toate `PricePoint`-urile și `ReceiptItem`-urile surselor se mută pe țintă, prin reasignarea relației `product`.
  - Aliasurile țintei devin aliasurile ei vechi + titlul fiecărei surse + aliasurile surselor. Se elimină intrările a căror cheie coincide cu cheia proprie a țintei. Rezultatul e deduplicat după cheie și sortat.
  - Ținta își păstrează `canonicalName`, `variant` și `id`. `category` rămâne a țintei. Dacă ținta nu are categorie, primește prima categorie non-nil a surselor, în ordinea dată.
  - Sursele se șterg **numai după** ce verificăm că `pricePoints` și `receiptItems` ale lor sunt goale. `Product.pricePoints` are `deleteRule: .cascade`, deci o reasignare ratată ar șterge prețuri. Dacă verificarea pică, operația aruncă eroare.
  - Totul se salvează o singură dată (`try context.save()`). La eroare se apelează `context.rollback()`.
  - Înainte de unire se face `context.save()` pentru modificările în așteptare, apoi `StoreSnapshot.forceSnapshot(label: "premerge")`. Excepție: snapshot-ul se reutilizează dacă cel mai recent snapshot e deja `premerge` și a fost creat acum cel mult 15 minute, pentru o sesiune de curățenie cu mai multe uniri. Altfel retenția de 3 ar elimina snapshot-ul de dinaintea migrării. Dacă snapshot-ul eșuează, nu se unește nimic. Aceeași metodă e folosită deja la importul de backup.
- **Redenumire** `rename(id:, canonicalName:, variant:)`:
  - Titlul vechi intră în `aliases` dacă cheia lui diferă de noua cheie proprie. Aliasurile care au aceeași cheie cu noul nume se elimină.
  - Nu se face snapshot, pentru că operația nu distruge date și se poate inversa.
- **Coliziuni**: dacă noua cheie proprie, sau o cheie din aliasurile rezultate, aparține altui produs (ca nume canonic sau ca alias), `rename` întoarce `.conflict(otherID)` și nu scrie nimic. UI-ul oferă atunci unirea.

### 4. Potrivirea la scanare
- Logica pură e în `Packages/BudgetCore/Sources/BudgetCore/ProductAliasIndex.swift`. API orientativ:
  ```swift
  public struct ProductAliasIndex<ID: Hashable & Sendable>: Sendable {
      public struct Entry: Sendable { id: ID; canonicalName: String; variant: String?; aliases: [String] }
      public init(_ entries: [Entry])
      public func resolve(rawName: String) -> ID?   // cheie canonică → alias; nil = produs nou
      public func owner(ofKey: String) -> ID?       // pentru detectarea coliziunilor
      public static func mergedAliases(target: Entry, sources: [Entry]) -> [String]
      public static func renamedAliases(old: Entry, newCanonical: String, newVariant: String?) -> [String]
  }
  ```
- Ordinea de căutare are două etape. (1) Se caută cheia proprie a fiecărui produs. (2) Doar dacă (1) nu găsește nimic, se caută cheile aliasurilor. La duplicate moștenite din V1, câștigă primul `id` în ordinea `uuidString`, pentru un rezultat determinist.
- Potrivirea fuzzy (`ProductNormalizer.match`, Jaccard) rămâne în afara acestui ADR.
- Integrarea: `ReceiptStore.loadProducts` și `resolveProduct` construiesc indexul o dată pe bon. Produsele create în timpul aceluiași bon se adaugă în index.

### 5. Backup și CSV
- `ProductRecord` primește `aliases: [String]`, cu un `init(from:)` propriu care folosește `decodeIfPresent ?? []`.
- **`BackupPayload.currentFormatVersion` rămâne 1**, fiindcă schimbarea e aditivă și compatibilă. `schemaVersion` devine „2.0.0” (doar informativ).
  - Backup vechi restaurat în v0.10: aliasurile sunt goale, iar restul se restaurează complet.
  - Backup nou restaurat în v0.9: `JSONDecoder` ignoră cheia `aliases`. Se restaurează totul, mai puțin aliasurile. Produsele unite rămân unite, dar bonurile viitoare pot recrea duplicate.
  - Am respins varianta cu `formatVersion = 2`: v0.9 ar refuza tot backup-ul. Tocmai după un downgrade backup-ul e calea de recuperare.
- `BackupMapper` exportă și restaurează `aliases`. CSV-ul exportă doar tranzacții, deci nu se schimbă.

### 6. `frozen.txt`
`SchemaV1` rămâne înghețată. **După release-ul v0.10.0**, orchestratorul adaugă, cu aprobarea utilizatorului:
```
# v0.10.0 (ADR-0004): SchemaV2 lansată
file:App/Persistence/Schema/SchemaV2.swift
```

### 7. Plan de PR-uri (branch-uri `feat/m7-product-aliases-*`)
1. **core-logic-engineer**, aproximativ 300 de linii: `ProductAliasIndex` + teste Linux pentru ordine, coliziuni, unire, redenumire și idempotența `normalize(titlu)`; `ProductRecord.aliases` + teste de decodare cu și fără cheie.
2. **data-engineer**, aproximativ 400 de linii, fără comportament nou: `SchemaV2.swift`, `MigrationPlan`, typealias-urile din `Models.swift`, `BackupMapper` (aliases), `MigrationHarness.populateV1Products`/`verifyV1Products`, testul V1→V2 (§2) și round-trip-ul de backup.
3. **data-engineer**, aproximativ 350 de linii: `ReceiptStore` trece pe `ProductAliasIndex`; `ProductStore.rename` și `merge` (cu snapshot `premerge`, atomic). Teste: unire fără pierderi de `PricePoint` sau linii, conflict la redenumire, o scanare după redenumire sau unire nu creează duplicat.
4. **swiftui-engineer**, aproximativ 350 de linii: redenumire, alegerea produselor de unit, confirmare cu numărul de prețuri mutate, oferta de unire la conflict, șiruri ro/en în `Localizable.xcstrings`.
5. **Release v0.10.0** (skill `release`): în note scrie „faceți backup criptat înainte de update”, apoi se adaugă linia în `frozen.txt`.

## Alternative respinse
- **Aliasuri stocate ca `key` împăturit**: cheia nu se poate inversa. O schimbare viitoare a `keyVersion` ar face aliasurile inutilizabile, fără nicio cale de migrare.
- **Model separat `ProductAlias` (1-N)**: ar adăuga o relație, o regulă de ștergere și încă o colecție de backup pentru o listă mică. `Merchant.aliases: [String]` e un precedent care funcționează deja.
- **Unire fără schemă nouă (doar reasignarea liniilor, fără alias)**: bonurile următoare ar recrea sursa, deci este exact bug-ul pe care îl rezolvăm.
- **Index compus inclus acum**: mărește riscul migrării fără un câștig măsurat (vezi §1).

## Consecințe
- (+) Redenumirea și unirea nu mai produc duplicate la scanări, iar istoricul de prețuri se păstrează integral.
- (+) Migrarea e lightweight, cu snapshot automat. Datele existente nu se transformă: se adaugă doar o coloană goală.
- (+) Backup-urile sunt compatibile în ambele direcții.
- (−) Unirea șterge rânduri `Product`. Nu există undo în aplicație, doar snapshot-ul `premerge` și backup-ul.
- (!) **Date de pe telefon:** migrarea V1→V2 e lightweight și nu modifică datele existente. Dacă se instalează din nou v0.9 peste un store V2, acesta nu se deschide (versiune necunoscută în plan). Datele rămân pe disc. Recuperarea se face prin restaurarea snapshot-ului `v1.0.0` sau importul backup-ului. Downgrade-ul nu e suportat oficial.
- (!) Pe `Product.pricePoints` e `cascade`: o reasignare incompletă la unire ar șterge prețuri. Verificarea „sursa e goală” și testul dedicat sunt obligatorii.
- (!) Netestat local: comportamentul SwiftData la lightweight cu `[String]` nou pe o entitate cu relații se verifică doar în CI (iOS 26).
