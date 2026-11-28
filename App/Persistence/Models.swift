import Foundation

// Alias-uri către modelele din ULTIMA schemă. La `SchemaV2` se schimbă DOAR acest fișier.
//
// Prefix `Budget*` intenționat: `Transaction` e tip SwiftUI, `Tag` e tip Swift Testing,
// `CategorizationRule` există și în BudgetCore, iar `Budget` e numele modulului aplicației.
typealias BudgetCategory = SchemaV1.Category
typealias BudgetMerchant = SchemaV1.Merchant
typealias BudgetTransaction = SchemaV1.Transaction
typealias BudgetTransactionSplit = SchemaV1.TransactionSplit
typealias BudgetReceipt = SchemaV1.Receipt
typealias BudgetReceiptItem = SchemaV1.ReceiptItem
typealias BudgetProduct = SchemaV1.Product
typealias BudgetPricePoint = SchemaV1.PricePoint
typealias BudgetLimit = SchemaV1.Budget
typealias BudgetRecurringRule = SchemaV1.RecurringRule
typealias BudgetTag = SchemaV1.Tag
typealias StoredCategorizationRule = SchemaV1.CategorizationRule

// Enum-uri de stocare: valorile raw sunt CONTRACT cu datele de pe disc — nu se redenumesc, doar se adaugă.
enum TransactionSource: String, Sendable, CaseIterable {
    case applePay, manual, receipt
    case importFile = "import"
}

enum TransactionStatus: String, Sendable, CaseIterable { case pending, confirmed }

enum BudgetScope: String, Sendable, CaseIterable { case total, category, merchant }

enum RecurrenceCadence: String, Sendable, CaseIterable { case weekly, biweekly, monthly, quarterly, yearly }
