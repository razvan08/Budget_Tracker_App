# ADR-0003: Widget-urile citesc un snapshot agregat, nu store-ul SwiftData

- **Status:** acceptat
- **Data:** 2026-11-30

## Context
M6 aduce widget-uri: mic („rămas azi” / buget lunar), mediu (inel + ultimele 3 cheltuieli) și accessory pe ecranul blocat. Sumele se ascund pe ecranul blocat și cât timp blocarea Face ID e pornită (`appLock.isEnabled`, UserDefaults App Group). Constrângeri: aplicație local-only, AltStore cu Apple ID gratuit, iOS 26, fără Mac (validare doar în CI). Extensia rulează în alt proces, cu limite stricte de memorie și timp. `PersistenceController.openStore` poate face snapshot și migrare, iar `SharedModelContainer` presupune un singur proces pe store. `ARCHITECTURE.md` spune că datele financiare stau exclusiv în SwiftData.

## Decizie
**Aplicația scrie un snapshot JSON agregat și minimal în App Group, iar widget-ul doar îl citește (varianta B). Widget-ul nu deschide niciodată SwiftData.**

**Format** (`App/Shared/WidgetSnapshot.swift`, în ambele target-uri, doar `Foundation`):
```swift
struct WidgetSnapshot: Codable, Equatable, Sendable {
    static let currentVersion = 1
    var version: Int              // = currentVersion; widget-ul respinge > currentVersion
    var generatedAt: Date         // ISO-8601
    var monthKey: String          // "yyyy-MM", luna pentru care s-a calculat
    var currency: String          // ISO, moneda de bază (azi "RON")
    var spentMinor: Int64         // confirmate, amountBaseMinor, luna monthKey (= BudgetStore.monthlySummary)
    var limitMinor: Int64?        // bugetul total efectiv (BudgetResolver); nil = fără buget
    var recent: [RecentExpense]   // max 3, confirmate, cele mai noi întâi
    struct RecentExpense: Codable, Equatable, Sendable {
        var title: String         // Merchant.canonicalName ?? numele categoriei (fără rawMerchant: textul brut al băncii poate conține fragmente de card); max 40 caractere
        var amountMinor: Int64    // suma plătită (amountMinor), cu moneda ei
        var currency: String
        var date: Date
        var categorySymbol: String?   // SF Symbol al categoriei, opțional
    }
}
```
- Banii sunt doar minor units (`Int64`) + ISO. Widget-ul îi transformă în `Money` și îi formatează cu `MoneyFormatter`. Fără `Double`.
- **Interzis în snapshot:** UUID-uri, note, tag-uri, `cardLabel`, OCR, produse, tranzacții dincolo de ultimele 3, istoric pe luni.
- **Compatibilitate:** câmpurile noi sunt opționale (decodare tolerantă). O schimbare incompatibilă crește `version`. La eroare sau versiune necunoscută, widget-ul afișează starea „Deschide aplicația”, fără sume.

**Fișier:** `AppGroup.storageDirectory/widget-snapshot.json`. Scrierea folosește `.atomic` + `.completeFileProtectionUntilFirstUserAuthentication` (aceeași clasă ca store-ul, pentru reîncărcări în background după primul unlock) și `isExcludedFromBackup = true`, fiindcă e o copie derivată și regenerabilă. Se suprascrie doar dacă s-a schimbat conținutul (fără `generatedAt`). Abia apoi se cheamă `WidgetCenter.shared.reloadAllTimelines()`.

**Cine scrie:** `App/Persistence/WidgetSnapshotBuilder.swift` (`@MainActor`, construiește din `ModelContext` și reutilizează `BudgetStore.monthlySummary`) + `App/Persistence/WidgetSnapshotService.swift` (debounce, I/O, `WidgetCenter`). Codul de citire și scriere a fișierului (`WidgetSnapshotFile`) stă în `App/Shared`.

**Când se actualizează:**
1. La `ModelContext.didSave` din proces, cu debounce de ~1 s. Acoperă UI, notificările cu acțiuni și auto-categorizarea.
2. Explicit și fără debounce: la finalul `LogTransactionIntent.perform` (procesul poate fi suspendat), după restaurarea dintr-un backup și la pornire, după `openStore`.
3. La `scenePhase` `.active` (luna sau ziua s-au putut schimba) și `.background`.
4. La comutarea `appLock`: doar `reloadAllTimelines()`.

**Widget:** timeline cu o intrare acum și una la miezul nopții locale, apoi politica `.atEnd`. `safeToSpendToday` se **recalculează** în widget cu `BudgetMath` din `spentMinor`/`limitMinor` și data intrării, ca valoarea să rămână corectă și peste zi. Dacă `monthKey` diferă de luna curentă, afișează „Deschide aplicația”, fără sume.

**Confidențialitate în widget:** sumele **și** titlurile comercianților au `.privacySensitive()`, deci sistemul le ascunde pe ecranul blocat. Dacă `appLock.isEnabled == true` (citit din UserDefaults App Group la fiecare timeline), view-ul aplică `.redacted(reason: .privacy)` pe tot conținutul financiar, indiferent de ecran. Cheia trece într-o constantă comună din `App/Shared/SharedKeys.swift`, folosită de `AppLockController`.

## Alternative respinse
- **A, SwiftData direct în widget:** al doilea proces pe store. Migrarea și `StoreSnapshot` ar putea porni din extensie, cu limite de memorie și timp, deci risc direct pentru datele de pe telefon. Ar cere `App/Persistence` + SwiftData în extensie. Nici un `ModelConfiguration` read-only nu scapă de verificarea versiunii schemei.
- **UserDefaults App Group pentru agregate:** încalcă regula „UserDefaults doar pentru preferințe” și nu oferă clasă de protecție controlabilă per fișier sau excludere din backup.
- **App Intent / AppEntity cu interogare live din widget:** tot acces la store din alt proces. Complexitate mare fără câștig față de B.

## Consecințe
- (+) Extensia nu atinge niciodată `Budget.store`, deci zero risc de migrare sau corupere din widget. Memoria și timpul de rulare rămân mici.
- (+) Datele expuse extensiei sunt minime: 2 sume agregate + 3 cheltuieli.
- (−) **A doua excepție de la „financiar doar în SwiftData”**: o copie derivată, regenerabilă, exclusă din backup. E documentată în `ARCHITECTURE.md`.
- (−) Widget-ul poate rămâne în urmă dacă o salvare se face din alt proces. Azi nu există alt proces care scrie.
- (!) **Datele existente de pe telefon:** niciun impact. Fără schimbare de schemă și fără migrare. Snapshot-ul se creează la prima pornire după update. Ștergerea lui e sigură, fiindcă se regenerează.
- (!) Redactarea `.privacySensitive()` pe ecranul blocat și comportamentul în StandBy se verifică doar pe telefon (QA manual).
