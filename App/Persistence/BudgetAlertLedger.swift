import Foundation

/// Cheile alertelor de buget deja trimise (`BudgetAlert.key` = "UUID|yyyy-MM|prag").
/// NU sunt date financiare. Stocate sub o singură cheie, ca `[String]`, în `UserDefaults` (App Group).
/// Se păstrează doar cheile din ultimele 3 luni (luna curentă + 2 anterioare); curățarea se face la scriere.
struct BudgetAlertLedger {
    static let storageKey = "budgetAlerts.sentKeys"
    static let retainedMonths = 3

    let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    static func shared() -> BudgetAlertLedger {
        BudgetAlertLedger(defaults: UserDefaults(suiteName: AppGroup.identifier) ?? .standard)
    }

    func sent() -> Set<String> {
        Set(defaults.stringArray(forKey: Self.storageKey) ?? [])
    }

    func markSent(_ keys: Set<String>, currentMonthKey: String) {
        var merged = sent()
        merged.formUnion(keys)
        if let cutoff = Self.cutoffKey(for: currentMonthKey) {
            merged = merged.filter { key in
                guard let month = Self.monthKey(of: key) else { return true }
                return month >= cutoff
            }
        }
        defaults.set(merged.sorted(), forKey: Self.storageKey)
    }

    // MARK: - Intern

    /// Componenta "yyyy-MM" dintr-o cheie "UUID|yyyy-MM|prag".
    private static func monthKey(of key: String) -> String? {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 3, parseMonth(String(parts[1])) != nil else { return nil }
        return String(parts[1])
    }

    private static func parseMonth(_ text: String) -> (year: Int, month: Int)? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, let year = Int(parts[0]), let month = Int(parts[1]),
              (1...12).contains(month) else { return nil }
        return (year, month)
    }

    /// Cea mai veche lună păstrată ("yyyy-MM"), comparabilă lexicografic.
    private static func cutoffKey(for currentMonthKey: String) -> String? {
        guard let parsed = parseMonth(currentMonthKey) else { return nil }
        var index = parsed.year * 12 + (parsed.month - 1) - (retainedMonths - 1)
        if index < 0 { index = 0 }
        let year = index / 12
        let month = index % 12 + 1
        let yearText = String(year)
        let padded = String(repeating: "0", count: max(0, 4 - yearText.count)) + yearText
        return padded + "-" + (month < 10 ? "0" : "") + String(month)
    }
}
