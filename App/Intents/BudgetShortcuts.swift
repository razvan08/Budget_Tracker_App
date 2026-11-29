import AppIntents

/// Fraze Siri / Spotlight / Action Button. Parametrul `amount` (String, obligatoriu) nu apare în frază:
/// Siri / Shortcuts îl cere la rulare.
struct BudgetShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogTransactionIntent(),
            phrases: [
                "Adaugă cheltuială în \(.applicationName)",
                "Înregistrează o plată în \(.applicationName)"
            ],
            shortTitle: "Adaugă cheltuială",
            systemImageName: "plus.circle")
    }
}
