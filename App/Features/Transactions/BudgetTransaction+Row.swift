import BudgetCore
import Foundation

extension BudgetTransaction {
    /// Proiecția pură (BudgetCore) folosită la filtrare și grupare.
    var row: TransactionRow {
        TransactionRow(
            id: id,
            amount: Money(minorUnits: amountMinor, currency: Currency(rawValue: currency)),
            date: date,
            merchantName: merchant?.canonicalName,
            rawMerchant: rawMerchant,
            categoryID: category?.id,
            categoryName: category?.name,
            note: note)
    }
}
