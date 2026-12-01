import Foundation

// Alias-uri către modelele din ULTIMA schemă (acum `SchemaV2`). La `SchemaV3` se schimbă DOAR acest fișier.
//
// Prefix `Budget*` intenționat: `Transaction` e tip SwiftUI, `Tag` e tip Swift Testing,
// `CategorizationRule` există și în BudgetCore, iar `Budget` e numele modulului aplicației.
typealias BudgetCategory = SchemaV2.Category
typealias BudgetMerchant = SchemaV2.Merchant
typealias BudgetTransaction = SchemaV2.Transaction
typealias BudgetTransactionSplit = SchemaV2.TransactionSplit
typealias BudgetReceipt = SchemaV2.Receipt
typealias BudgetReceiptItem = SchemaV2.ReceiptItem
typealias BudgetProduct = SchemaV2.Product
typealias BudgetPricePoint = SchemaV2.PricePoint
typealias BudgetLimit = SchemaV2.Budget
typealias BudgetRecurringRule = SchemaV2.RecurringRule
typealias BudgetTag = SchemaV2.Tag
typealias StoredCategorizationRule = SchemaV2.CategorizationRule

// Enum-uri de stocare: valorile raw sunt CONTRACT cu datele de pe disc — nu se redenumesc, doar se adaugă.
enum TransactionSource: String, Sendable, CaseIterable {
    case applePay, manual, receipt
    case importFile = "import"
    case recurring
}

enum TransactionStatus: String, Sendable, CaseIterable { case pending, confirmed }

enum BudgetScope: String, Sendable, CaseIterable { case total, category, merchant }

enum RecurrenceCadence: String, Sendable, CaseIterable { case weekly, biweekly, monthly, quarterly, yearly }
