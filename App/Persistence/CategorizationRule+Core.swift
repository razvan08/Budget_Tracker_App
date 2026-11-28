import BudgetCore
import Foundation

extension SchemaV1.CategorizationRule {
    /// Conversie spre motorul din BudgetCore. `nil` dacă regula nu are categorie sau `kindRaw` e necunoscut.
    /// Sumele min/max au moneda regulii (implicit RON).
    func toCore() -> BudgetCore.CategorizationRule? {
        guard let categoryID = category?.id,
              let kind = BudgetCore.CategorizationRule.Kind(rawValue: kindRaw) else { return nil }
        let cur = Currency(rawValue: currency ?? "RON")
        return BudgetCore.CategorizationRule(
            id: id, pattern: pattern, kind: kind, categoryID: categoryID, priority: priority,
            minAmount: minAmountMinor.map { Money(minorUnits: $0, currency: cur) },
            maxAmount: maxAmountMinor.map { Money(minorUnits: $0, currency: cur) })
    }
}
