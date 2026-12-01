# Arhitectură

## Principii
1. **Local-first, local-only.** Toate datele stau în containerul App Group de pe telefon. Aplicația nu are niciun cod de rețea.
2. **Logica pură e separată de platformă.** `Packages/BudgetCore` conține parsere, reguli, statistici și calcule de buget, fără dependențe Apple-only, deci rulează și pe Linux (cloud, CI ieftin).
3. **Datele supraviețuiesc oricărui update.** Identificatori înghețați, scheme versionate, snapshot înainte de migrare, backup criptat.
4. **Fără dependențe terțe** în binar.

## Stack
Swift 6 · SwiftUI (iOS 26, Liquid Glass) · SwiftData · Swift Charts · Vision/VisionKit · Foundation Models · App Intents · WidgetKit/ActivityKit · LocalAuthentication · CryptoKit · XcodeGen (doar la build).

## Module
| Cale | Conținut | Depinde de |
|---|---|---|
| `Packages/BudgetCore` | Money, AmountParser, MerchantNormalizer, ProductNormalizer, ProductAliasIndex, RulesEngine, ReceiptLineParser, RecurrenceDetector, BudgetMath, StatsAggregator, Deduplicator | Foundation |
| `App/Persistence` | `SchemaV1…N`, `MigrationPlan`, `StoreLocator`, `StoreSnapshot` | SwiftData, BudgetCore |
| `App/Services/*` | ReceiptScanner, AICategorizer, Backup, Notifications, AppLock, CurrencyRates | Vision, FoundationModels, CryptoKit… |
| `App/Intents` | `LogTransactionIntent` (Shortcuts „Transaction”), `AppShortcutsProvider` | AppIntents |
| `App/Features/*` | Ecrane SwiftUI (Dashboard, Transactions, AddExpense, Receipts, Budgets, Subscriptions, Insights, Merchants, Products, Settings, Onboarding) | DesignSystem, Persistence |
| `App/DesignSystem` | Tokens, GlassCard, NeonGradient, animații, haptics | SwiftUI |
| `App/Shared` | `AppGroup`, `WidgetSnapshot` (format + citire/scriere fișier), chei UserDefaults comune | Foundation |
| `Widgets` | Widget-uri Home/Lock (Live Activity amânată) — citesc DOAR `widget-snapshot.json` (ADR-0003) | WidgetKit, BudgetCore, App/Shared — **fără** SwiftData/Persistence |

## Model de date (SchemaV2 de la v0.10.0, ADR-0004)
```
Category  (id, name, icon, colorHex, parent?, children[], sortOrder, isSystem)
Merchant  (id, canonicalName, aliases[String], defaultCategory?, logoSymbol?)
Transaction (id, amountMinor:Int64, currency:String, amountBaseMinor:Int64, date,
             merchant?, category?, tags[], note?, source: applePay|manual|receipt|import|recurring,
             status: pending|confirmed, rawMerchant?, cardLabel?, receipt?, splits[])
Receipt   (id, imageFileName?, ocrText, scannedAt, transaction?, items[])
ReceiptItem (id, rawText, product?, quantity:Decimal, unitPriceMinor, totalMinor, category?)
Product   (id, canonicalName, variant?, aliases[String], category?, pricePoints[], receiptItems[])   // aliases: V2
PricePoint(id, product, merchant?, date, unitPriceMinor)
Budget    (id, month (yyyy-MM) | recurring, scope: total|category|merchant, limitMinor, alertThresholds[Int])
RecurringRule (id, merchant?, expectedAmountMinor, cadence, nextDate, isConfirmed)   // nextDate = cursorul auto-înregistrării (ADR-0005)
Tag       (id, name, colorHex)
```
Sumele se stochează în **unități minore** (`Int64`, bani), cu moneda ISO separat, ca să nu apară erori de rotunjire.
`Product.aliases` (V2, ADR-0004) păstrează nume anterioare ale produsului ca text normalizat („canonical variant”), nu ca text OCR brut. Cheile se recalculează cu `ProductNormalizer` la încărcare. Redenumirea și unirea produselor le alimentează. Potrivirea la scanare se face prin `ProductAliasIndex` (BudgetCore): întâi cheia canonică, apoi aliasurile.
**Convenție de semn:** cheltuielile au `amountMinor` **pozitiv**. `amountBaseMinor` (în RON) nu se recalculează la editare dacă suma și moneda nu s-au schimbat. Veniturile și rambursările (cu semn negativ) nu sunt încă suportate; când apar, e nevoie de un ADR.

## Persistență și update-uri
- Store-ul se află la `<AppGroup>/Library/Application Support/Budget.store` (`StoreLocator`).
- **Înghețat** (`.claude/frozen.txt`): bundle ID `com.razvan08.budgettracker`, App Group `group.com.razvan08.budgettracker`, `SchemaV1` după primul release cu date.
- Orice schimbare de schemă:
  1. Adaugi `SchemaVN` nou.
  2. Adaugi o etapă în `MigrationPlan`.
  3. Adaugi un fixture generat cu V(N-1) și un test de migrare.
- La pornire, dacă versiunea store-ului e mai veche decât cea curentă, `StoreSnapshot` copiază fișierele `.store*` în `Snapshots/<timestamp>-v<versiune>/` înainte de deschidere. Acest snapshot e **fixat** (fișier `.pinned`, ADR-0004) și rămâne până apare unul fixat nou. Retenția merge pe categorii, fiecare evacuând doar în interiorul ei: fixat = cel mai recent 1, `premerge` (înainte de fiecare unire de produse) = ultimele 2, restul (`forceSnapshot`, ex. înainte de import) = ultimele 3.
- Backup: AES-GCM cu cheie PBKDF2 (200k iterații) din parola utilizatorului. Fișierul `.budgetbackup` merge în folderul ales (bookmark). Se face automat săptămânal.
- UserDefaults (App Group) păstrează doar preferințe și metadate fără valoare financiară. Singura excepție documentată ține de date: cheile de deduplicare a alertelor de buget (`BudgetAlertLedger`, format `categorie|yyyy-MM|prag`), fără sume și fără nume, curățate după 3 luni. Tot metadată este `recurringAutoLog.since` (ADR-0005): data de la care abonamentele se înregistrează automat, plus comutatorul din Setări. Datele financiare stau exclusiv în SwiftData.
- **Excepția 2 (ADR-0003): snapshot pentru widget-uri.** `<AppGroup>/Library/Application Support/widget-snapshot.json` (`WidgetSnapshot` v1): luna, suma cheltuită, limita totală și ultimele 3 cheltuieli confirmate (titlu, sumă, monedă, dată). Copie derivată și regenerabilă, scrisă doar de aplicație (`WidgetSnapshotService`), atomic, cu `completeUntilFirstUserAuthentication`, exclusă din backup. Fără UUID-uri, note, carduri sau OCR. Widget-ul **nu deschide niciodată** `Budget.store`.

## Fluxuri cheie
**Apple Pay → tranzacție**
1. iOS Shortcuts, automatizarea „Transaction”, rulează `LogTransactionIntent(amount, merchant, card)`.
2. `AmountParser` → `MerchantNormalizer` → `RulesEngine`; dacă nimic nu se potrivește → `AICategorizer`, dacă e disponibil.
3. `Deduplicator` verifică ultimele 10 minute.
4. Se salvează ca `pending` sau `confirmed` și se trimite o notificare locală cu acțiuni.

**Abonament card-on-file → tranzacție** (ADR-0005)
1. Pentru fiecare `RecurringRule` confirmată, app-ul programează din timp o notificare locală (`UNCalendarNotificationTrigger`, ora 10:00, ziua `nextDate`, id `recurring.<occId>`). Resync-ul rulează la foreground, la schimbarea unei reguli și la finalul `LogTransactionIntent`.
2. Materializatorul (`RecurringAutoLogger` + planificatorul pur din BudgetCore) rulează la foreground, la finalul `LogTransactionIntent`, în ecranul Abonamente (în locul `rollForward`) și la acțiunea din notificare. Pentru fiecare scadență `≥ recurringAutoLog.since`, în cel mult ultimele 45 de zile, creează o tranzacție `pending` cu `source = recurring` și `id = occId` (determinist din regulă + zi; fetch înainte de insert), apoi avansează `nextDate` în același `save()`.
3. Dedup: dacă există deja o plată la același comerciant (±3 zile, sumă ±25%, minim 2 lei), scadența e considerată acoperită. O plată Apple Pay care vine ulterior actualizează tranzacția `recurring` `pending`; peste una confirmată, se salvează `pending` cu nota „Posibilă dublură cu abonamentul”.
4. Suma corectată (manual sau din Apple Pay) actualizează `expectedAmountMinor` al regulii pentru scadențele următoare.

**Bon → produse**
1. VisionKit scan → Vision `RecognizeDocumentsRequest`.
2. Dacă Foundation Models e disponibil, `@Generable ParsedReceipt`; altfel `ReceiptLineParser`.
3. Review editabil.
4. Potrivire cu o tranzacție existentă (±2% sumă, ±1 zi, același comerciant) sau creare tranzacție nouă.
5. `Product` + `PricePoint`; produsul se găsește prin `ProductAliasIndex` (cheie canonică → alias), altfel se creează unul nou.

**Date → widget-uri** (ADR-0003)
1. `ModelContext.didSave` (debounce ~1 s), `scenePhase` activ/fundal, finalul `LogTransactionIntent`, restaurare backup → `WidgetSnapshotBuilder` (din `BudgetStore.monthlySummary`).
2. `WidgetSnapshotService` scrie `widget-snapshot.json` doar dacă s-a schimbat conținutul → `WidgetCenter.reloadAllTimelines()`.
3. Widget-ul citește fișierul, recalculează „rămas azi” cu `BudgetMath` pentru fiecare intrare (acum, miezul nopții), aplică `.privacySensitive()` și `.redacted(.privacy)` când `appLock.isEnabled`.

## Distribuție
Vezi `docs/RELEASE.md`. Pe scurt: CI construiește un IPA nesemnat (cu entitlements aplicate prin `ldid`), îl publică în GitHub Releases și actualizează `source.json` pe GitHub Pages. AltStore pe telefon vede update-ul și îl instalează peste versiunea existentă, cu datele păstrate.
