# ADR-0005: Abonamente auto-înregistrate — notificare programată + materializare leneșă (fără schemă nouă)

- **Status:** acceptat (decizii UX luate de orchestrator pe varianta recomandată, 2026-12-01; fără schimbare de schemă, fără permisiuni noi)
- **Data:** 2026-12-01

## Context
- Abonamentele trase automat de pe card (card-on-file, fără tap Apple Pay) nu declanșează automatizarea Shortcuts „Transaction”, deci nu ajung în app. `RecurringRule` (confirmate în ecranul Abonamente) știu deja comerciantul, suma așteptată, cadența și `nextDate`.
- Azi `RecurringStore.rollForward` (apelat din `SubscriptionsModel.reload`) avansează `nextDate` peste scadențele trecute fără să înregistreze nimic.
- Constrângeri: local-only (fără push), AltStore cu Apple ID gratuit, iOS 26, fără Mac (validare doar în CI). App-ul nu rulează în ziua scadentă decât dacă utilizatorul îl deschide, o notificare îl trezește sau rulează `LogTransactionIntent`.

## Decizie
**În ziua scadentă iOS afișează o notificare locală programată din timp. Tranzacția `pending` se creează „leneș”, idempotent, la prima rulare a app-ului (foreground, intent Apple Pay, ecranul Abonamente, acțiunea din notificare). Cursorul este `RecurringRule.nextDate`, iar id-ul tranzacției e determinist. Nu se schimbă schema.**

- **Sursă nouă `recurring`:** caz nou în `TransactionSource` (app și BudgetCore), cu rawValue `"recurring"`. `sourceRaw` e `String`, deci nu e nevoie de migrare. O versiune veche citește valoarea ca `.manual`, iar backup-ul o păstrează ca text.
- **Ocurență și idempotență:**
  - `occId = OccurrenceID.make(ruleID, zi "yyyy-MM-dd")` (BudgetCore) este un UUIDv8 din două FNV-1a pe 64 de biți. Hash-ul nu are rol de securitate și nu folosește CryptoKit, ca să ruleze pe Linux.
  - Tranzacția generată are `id = occId`. Inserarea se face **doar după un fetch-by-id**, pentru că `.unique` face upsert și ar suprascrie editările utilizatorului.
  - Crearea tranzacției și avansarea `nextDate` se salvează în același `save()`, cu `rollback` la eroare. Dacă utilizatorul șterge tranzacția, ea nu reapare.
- **Planificator pur (BudgetCore):** pentru fiecare regulă confirmată cu comerciant, parcurge ocurențele cu `due ≤ azi + 3 zile` și decide:
  - *acoperită*: există deja o plată potrivită, deci doar se avansează cursorul;
  - *creează*, dacă `due ≤ sfârșitul zilei de azi`;
  - *veche*: doar se avansează cursorul.
  `rollForward` rămâne doar pentru cazul în care comutatorul e oprit.
- **Cutover:** cheia `recurringAutoLog.since` (o dată, în UserDefaults App Group, fără valoare financiară) se setează la prima rulare a versiunii noi. Se generează doar scadențe `≥ since` și din cel mult ultimele 45 de zile.
- **Potrivire (dedup):**
  - același comerciant (`Merchant.id`; rezervă: cheia `MerchantNormalizer` din `rawMerchant`);
  - `|Δ amountBaseMinor| ≤ max(25% din suma așteptată, 2 lei)`;
  - `|Δ zile| ≤ 3`;
  - câștigă cea mai apropiată în timp; o tranzacție acoperă o singură ocurență.
- **Apple Pay după generare** (`TransactionLogger.log`):
  - Dacă o plată se potrivește cu o tranzacție `recurring` + `pending`, aceasta e **actualizată** cu datele reale: sumă, monedă, bază, dată, `source = applePay`, card, `rawMerchant`. Categoria se păstrează dacă e setată, iar statusul vine din `PaymentCapture`. Notificarea livrată `recurring.<occId>` se șterge.
  - Dacă se potrivește cu o tranzacție `recurring` **deja confirmată**, plata se salvează ca tranzacție nouă, forțat `pending`, cu nota „Posibilă dublură cu abonamentul”. Nimic confirmat nu se modifică automat.
- **Notificări** (`UNCalendarNotificationTrigger`, `repeats: false`):
  - Ora este **10:00** locală, în ziua `nextDate`, doar pentru următoarea ocurență a fiecărei reguli. Plafonul este de 50 de cereri (limita iOS: 64).
  - Identificator: `recurring.<occId>`. `userInfo`: `txID = occId`, `ruleID`, `due`.
  - Titlu: „\<Comerciant\> · \<sumă\> azi”; corp: „Confirmă sau modifică suma”. Categoriile sunt cele existente: `TRANSACTION_PENDING` (Confirmă / Schimbă categoria) dacă se poate determina categoria (`merchant.defaultCategory`, apoi `RulesEngine`), altfel `TRANSACTION_LOGGED`.
  - Confidențialitate: aceleași categorii înseamnă același `hiddenPreviewsBodyPlaceholder` ca la plățile Apple Pay („Plată nouă” / „Plată de verificat”). Cu previzualizările ascunse (setarea iOS „Când e deblocat”, recomandată în onboarding), comerciantul și suma nu apar pe ecranul blocat. `userInfo` conține doar id-uri și data, fără sume sau nume.
  - Resync-ul (șterge `recurring.*`, reprogramează) rulează la foreground, la orice schimbare a unei reguli și la finalul `LogTransactionIntent`.
  - La „Confirmă” / „Schimbă categoria”: dacă `txID` nu există, întâi se materializează `(ruleID, due)` (no-op dacă cursorul a trecut deja), apoi urmează fluxul existent.
  - Pentru o ocurență de azi materializată după 10:00, fără notificare livrată, se postează imediat o notificare cu același identificator.
- **Corecția sumei:** când utilizatorul editează suma unei tranzacții `recurring`, sau o plată Apple Pay o actualizează, `expectedAmountMinor` al regulii comerciantului primește noua sumă, pentru scadențele următoare. Apoi urmează resync-ul.
- **Comutator** în Setări: „Înregistrează automat abonamentele”, pornit implicit.

## Alternative respinse
- **BGAppRefreshTask:** cere `UIBackgroundModes: fetch` și `BGTaskSchedulerPermittedIdentifiers` în Info.plist. iOS îl rulează rar și imprevizibil la app-urile folosite rar. Este amânat ca follow-up opțional, cu aprobarea utilizatorului.
- **Generare doar la foreground:** fără notificare în ziua scadentă dacă app-ul nu e deschis.
- **`SchemaV3` cu `Transaction.recurringRule` + `occurrenceKey`:** migrarea ar fi lightweight, dar inutilă, pentru că cursorul `nextDate` și id-ul determinist dau aceeași garanție fără risc pe store.

## Consecințe
- (+) Fără migrare, fără permisiuni sau entitlement-uri noi. Notificarea vine chiar dacă app-ul nu rulează. Logica de decizie e testabilă pe Linux.
- (−) Cel mult 50 de abonamente cu notificare. Textul notificării e cel de la momentul programării, deci resync-ul e obligatoriu la orice editare. Un singur `RecurringRule` per comerciant: limitare existentă.
- (!) **Date de pe telefon:** tranzacțiile existente nu se modifică. Singura excepție sunt tranzacțiile `recurring` `pending` peste care vine o plată Apple Pay potrivită. Scadențele dinainte de cutover nu se generează retroactiv.
- (!) `rollForward` nu trebuie să ruleze în paralel cu materializatorul cât comutatorul e pornit, altfel scadențele se pierd. Testul trebuie să acopere cazul.
- (!) Neverificabil local: pornirea în fundal la „Confirmă” (fără `.foreground`, cu `authenticationRequired`). E aceeași cale ca la notificările Apple Pay existente.
