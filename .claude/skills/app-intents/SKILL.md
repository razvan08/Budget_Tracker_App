---
name: app-intents
description: Cum se construiesc App Intents pentru aplicație — în special LogTransactionIntent folosit de automatizarea Shortcuts „Transaction” (Apple Pay) — plus App Shortcuts, notificări cu acțiuni și reguli de rulare în fundal. Folosește-l pentru orice intent, shortcut sau integrare Siri.
---

# App Intents

## LogTransactionIntent (detectare automată Apple Pay)
Automatizarea iOS Shortcuts **Transaction** („When I tap any of my cards”) oferă variabilele `Amount`, `Merchant`, `Card` și `Name`. Utilizatorul le leagă de intent-ul nostru (ghid: `docs/SHORTCUTS_SETUP.md`).

```swift
struct LogTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Înregistrează plată"
    static let openAppWhenRun = false
    static var parameterSummary: some ParameterSummary { Summary("Plată de \(\.$amount) la \(\.$merchant)") }

    @Parameter(title: "Sumă") var amount: String
    @Parameter(title: "Comerciant") var merchant: String
    @Parameter(title: "Card") var card: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog { … }
}
```

## Reguli
- **Nu crapă niciodată.** O sumă neparsabilă se salvează ca `pending`, cu textul brut, și se întoarce `.result(dialog:)` prietenos.
- Timp sub 5 s. Fără AI sincron lent: categorisirea AI se face ulterior, la deschiderea aplicației, dacă regulile nu au găsit nimic.
- Store-ul se deschide prin `StoreLocator` (App Group), cu un singur `ModelContainer` partajat (`SharedModelContainer.shared`).
- Deduplicare: aceeași sumă și același comerciant normalizat în ultimele 10 minute înseamnă duplicat (`Deduplicator` din BudgetCore).
- După salvare:
  - notificare locală „45,99 lei · Lidl → Supermarket” cu acțiuni;
  - `WidgetCenter.shared.reloadAllTimelines()`;
  - verificare de buget (alertă la 80% și 100%).

## App Shortcuts
```swift
struct BudgetShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddExpenseIntent(), phrases: ["Adaugă cheltuială în \(.applicationName)"],
                    shortTitle: "Cheltuială", systemImageName: "plus.circle")
    }
}
```
Pot fi legate de Action Button și de controalele din Control Center (iOS 18+, `ControlWidget`).

## Notificări
- Categoria `TRANSACTION_LOGGED` are acțiunile `CONFIRM`, `CHANGE_CATEGORY` (deschide app-ul) și `ADD_RECEIPT` (deschide scanner-ul).
- Permisiunea se cere în onboarding, după ce utilizatorul a înțeles beneficiul. Niciodată la prima pornire.

## Testare
- Logica intent-ului se extrage într-o funcție pură, testabilă:
  ```swift
  TransactionLogger.log(amount:merchant:card:now:context:)
  ```
- Cazuri: „45,99 RON”, „RON 45.99”, „€12.50”, comerciant gol, card nil, duplicat.
