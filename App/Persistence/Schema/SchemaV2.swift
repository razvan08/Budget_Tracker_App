import Foundation
import SwiftData

/// Schema SwiftData V2 (ADR-0004). Copie a tuturor modelelor din `SchemaV1` (relațiile inverse indică tipurile V2),
/// cu o singură diferență: `Product.aliases`. Migrarea V1→V2 e lightweight (câmp nou cu valoare implicită).
/// V1 rămâne neatinsă (înghețată). După release-ul care o conține, V2 devine la rândul ei înghețată (`.claude/frozen.txt`).
enum SchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [Category.self, Merchant.self, Transaction.self, TransactionSplit.self, Receipt.self,
         ReceiptItem.self, Product.self, PricePoint.self, Budget.self, RecurringRule.self,
         Tag.self, CategorizationRule.self]
    }

    @Model final class Category {
        @Attribute(.unique) var id: UUID = UUID()
        var name: String = ""
        var icon: String = "questionmark.circle"
        var colorHex: String = "#8E8E93"
        var sortOrder: Int = 0
        var isSystem: Bool = false

        var parent: Category?
        @Relationship(deleteRule: .nullify, inverse: \Category.parent) var children: [Category] = []
        @Relationship(deleteRule: .nullify, inverse: \Transaction.category) var transactions: [Transaction] = []
        @Relationship(deleteRule: .nullify, inverse: \TransactionSplit.category) var splits: [TransactionSplit] = []
        @Relationship(deleteRule: .nullify, inverse: \ReceiptItem.category) var receiptItems: [ReceiptItem] = []
        @Relationship(deleteRule: .nullify, inverse: \Product.category) var products: [Product] = []
        @Relationship(deleteRule: .nullify, inverse: \Merchant.defaultCategory) var merchants: [Merchant] = []
        @Relationship(deleteRule: .cascade, inverse: \Budget.category) var budgets: [Budget] = []
        @Relationship(deleteRule: .nullify, inverse: \CategorizationRule.category) var rules: [CategorizationRule] = []

        init(id: UUID = UUID(), name: String, icon: String = "questionmark.circle",
             colorHex: String = "#8E8E93", sortOrder: Int = 0, isSystem: Bool = false) {
            self.id = id; self.name = name; self.icon = icon
            self.colorHex = colorHex; self.sortOrder = sortOrder; self.isSystem = isSystem
        }
    }

    @Model final class Merchant {
        #Index<Merchant>([\.canonicalName])
        @Attribute(.unique) var id: UUID = UUID()
        var canonicalName: String = ""
        var aliases: [String] = []
        var logoSymbol: String?
        var defaultCategory: Category?

        @Relationship(deleteRule: .nullify, inverse: \Transaction.merchant) var transactions: [Transaction] = []
        @Relationship(deleteRule: .cascade, inverse: \Budget.merchant) var budgets: [Budget] = []
        @Relationship(deleteRule: .nullify, inverse: \RecurringRule.merchant) var recurringRules: [RecurringRule] = []
        @Relationship(deleteRule: .nullify, inverse: \PricePoint.merchant) var pricePoints: [PricePoint] = []

        init(id: UUID = UUID(), canonicalName: String, aliases: [String] = [], logoSymbol: String? = nil) {
            self.id = id; self.canonicalName = canonicalName
            self.aliases = aliases; self.logoSymbol = logoSymbol
        }
    }

    @Model final class Transaction {
        #Index<Transaction>([\.date], [\.statusRaw])
        @Attribute(.unique) var id: UUID = UUID()
        var amountMinor: Int64 = 0
        var currency: String = "RON"
        var amountBaseMinor: Int64 = 0
        var date: Date = Date()
        var note: String?
        var sourceRaw: String = "manual"
        var statusRaw: String = "confirmed"
        var rawMerchant: String?
        var cardLabel: String?
        var createdAt: Date = Date()
        var updatedAt: Date = Date()

        var merchant: Merchant?
        var category: Category?
        @Relationship(deleteRule: .nullify, inverse: \Tag.transactions) var tags: [Tag] = []
        @Relationship(deleteRule: .nullify, inverse: \Receipt.transaction) var receipt: Receipt?
        @Relationship(deleteRule: .cascade, inverse: \TransactionSplit.transaction) var splits: [TransactionSplit] = []

        var source: TransactionSource {
            get { TransactionSource(rawValue: sourceRaw) ?? .manual }
            set { sourceRaw = newValue.rawValue }
        }
        var status: TransactionStatus {
            get { TransactionStatus(rawValue: statusRaw) ?? .confirmed }
            set { statusRaw = newValue.rawValue }
        }

        init(id: UUID = UUID(), amountMinor: Int64, currency: String = "RON", amountBaseMinor: Int64? = nil,
             date: Date = Date(), source: TransactionSource = .manual, status: TransactionStatus = .confirmed,
             note: String? = nil, rawMerchant: String? = nil, cardLabel: String? = nil) {
            let now = Date()
            self.id = id; self.amountMinor = amountMinor; self.currency = currency
            self.amountBaseMinor = amountBaseMinor ?? amountMinor
            self.date = date; self.sourceRaw = source.rawValue; self.statusRaw = status.rawValue
            self.note = note; self.rawMerchant = rawMerchant; self.cardLabel = cardLabel
            self.createdAt = now; self.updatedAt = now
        }
    }

    @Model final class TransactionSplit {
        @Attribute(.unique) var id: UUID = UUID()
        var amountMinor: Int64 = 0
        var note: String?
        var category: Category?
        var transaction: Transaction?

        init(id: UUID = UUID(), amountMinor: Int64, note: String? = nil) {
            self.id = id; self.amountMinor = amountMinor; self.note = note
        }
    }

    @Model final class Receipt {
        @Attribute(.unique) var id: UUID = UUID()
        var imageFileName: String?
        var ocrText: String = ""
        var scannedAt: Date = Date()
        var transaction: Transaction?
        @Relationship(deleteRule: .cascade, inverse: \ReceiptItem.receipt) var items: [ReceiptItem] = []

        init(id: UUID = UUID(), imageFileName: String? = nil, ocrText: String = "", scannedAt: Date = Date()) {
            self.id = id; self.imageFileName = imageFileName
            self.ocrText = ocrText; self.scannedAt = scannedAt
        }
    }

    @Model final class ReceiptItem {
        @Attribute(.unique) var id: UUID = UUID()
        var rawText: String = ""
        var quantity: Decimal = 1
        var unitPriceMinor: Int64 = 0
        var totalMinor: Int64 = 0
        var currency: String = "RON"
        var receipt: Receipt?
        var product: Product?
        var category: Category?

        init(id: UUID = UUID(), rawText: String, quantity: Decimal = 1, unitPriceMinor: Int64 = 0,
             totalMinor: Int64 = 0, currency: String = "RON") {
            self.id = id; self.rawText = rawText; self.quantity = quantity
            self.unitPriceMinor = unitPriceMinor; self.totalMinor = totalMinor; self.currency = currency
        }
    }

    @Model final class Product {
        @Attribute(.unique) var id: UUID = UUID()
        var canonicalName: String = ""
        var variant: String?
        var category: Category?
        /// Nume anterioare (text normalizat „canonical variant”, NU text brut OCR și NU cheia împăturită). Nou în V2.
        var aliases: [String] = []
        @Relationship(deleteRule: .cascade, inverse: \PricePoint.product) var pricePoints: [PricePoint] = []
        @Relationship(deleteRule: .nullify, inverse: \ReceiptItem.product) var receiptItems: [ReceiptItem] = []

        init(id: UUID = UUID(), canonicalName: String, variant: String? = nil) {
            self.id = id; self.canonicalName = canonicalName; self.variant = variant
        }
    }

    @Model final class PricePoint {
        @Attribute(.unique) var id: UUID = UUID()
        var date: Date = Date()
        var unitPriceMinor: Int64 = 0
        var currency: String = "RON"
        var product: Product?
        var merchant: Merchant?

        init(id: UUID = UUID(), date: Date = Date(), unitPriceMinor: Int64, currency: String = "RON") {
            self.id = id; self.date = date; self.unitPriceMinor = unitPriceMinor; self.currency = currency
        }
    }

    @Model final class Budget {
        #Index<Budget>([\.month], [\.scopeRaw])
        @Attribute(.unique) var id: UUID = UUID()
        /// "yyyy-MM" pentru o lună anume; `nil` = buget recurent (în fiecare lună).
        var month: String?
        var scopeRaw: String = "total"
        var limitMinor: Int64 = 0
        var currency: String = "RON"
        var alertThresholds: [Int] = [80, 100]
        var category: Category?
        var merchant: Merchant?

        var scope: BudgetScope {
            get { BudgetScope(rawValue: scopeRaw) ?? .total }
            set { scopeRaw = newValue.rawValue }
        }

        init(id: UUID = UUID(), month: String? = nil, scope: BudgetScope = .total, limitMinor: Int64,
             currency: String = "RON", alertThresholds: [Int] = [80, 100]) {
            self.id = id; self.month = month; self.scopeRaw = scope.rawValue; self.limitMinor = limitMinor
            self.currency = currency; self.alertThresholds = alertThresholds
        }
    }

    @Model final class RecurringRule {
        #Index<RecurringRule>([\.nextDate])
        @Attribute(.unique) var id: UUID = UUID()
        var expectedAmountMinor: Int64 = 0
        var currency: String = "RON"
        var cadenceRaw: String = "monthly"
        var nextDate: Date = Date()
        var isConfirmed: Bool = false
        var merchant: Merchant?

        var cadence: RecurrenceCadence {
            get { RecurrenceCadence(rawValue: cadenceRaw) ?? .monthly }
            set { cadenceRaw = newValue.rawValue }
        }

        init(id: UUID = UUID(), expectedAmountMinor: Int64, currency: String = "RON",
             cadence: RecurrenceCadence = .monthly, nextDate: Date = Date(), isConfirmed: Bool = false) {
            self.id = id; self.expectedAmountMinor = expectedAmountMinor; self.currency = currency
            self.cadenceRaw = cadence.rawValue; self.nextDate = nextDate; self.isConfirmed = isConfirmed
        }
    }

    @Model final class Tag {
        @Attribute(.unique) var id: UUID = UUID()
        var name: String = ""
        var colorHex: String = "#8E8E93"
        var transactions: [Transaction] = []

        init(id: UUID = UUID(), name: String, colorHex: String = "#8E8E93") {
            self.id = id; self.name = name; self.colorHex = colorHex
        }
    }

    /// Regulă de categorisire persistată; conversia spre `BudgetCore.CategorizationRule` e în `CategorizationRule+Core.swift`.
    @Model final class CategorizationRule {
        @Attribute(.unique) var id: UUID = UUID()
        var pattern: String = ""
        var kindRaw: String = "contains"
        var priority: Int = 0
        var minAmountMinor: Int64?
        var maxAmountMinor: Int64?
        var currency: String?
        var isLearned: Bool = false
        var createdAt: Date = Date()
        var category: Category?

        init(id: UUID = UUID(), pattern: String, kindRaw: String = "contains", priority: Int = 0,
             minAmountMinor: Int64? = nil, maxAmountMinor: Int64? = nil, currency: String? = nil,
             isLearned: Bool = false, createdAt: Date = Date()) {
            self.id = id; self.pattern = pattern; self.kindRaw = kindRaw; self.priority = priority
            self.minAmountMinor = minAmountMinor; self.maxAmountMinor = maxAmountMinor
            self.currency = currency; self.isLearned = isLearned; self.createdAt = createdAt
        }
    }
}
