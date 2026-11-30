import Foundation

// MARK: - DTO-uri (oglindesc SchemaV1; relațiile sunt ID-uri, doar partea „to-one”)

/// Categorie (SchemaV1.Category). Ierarhia se reconstruiește din `parentID`.
public struct CategoryRecord: Codable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var icon: String
    public var colorHex: String
    public var sortOrder: Int
    public var isSystem: Bool
    public var parentID: UUID?

    public init(id: UUID, name: String, icon: String, colorHex: String, sortOrder: Int,
                isSystem: Bool, parentID: UUID?) {
        self.id = id; self.name = name; self.icon = icon; self.colorHex = colorHex
        self.sortOrder = sortOrder; self.isSystem = isSystem; self.parentID = parentID
    }
}

/// Comerciant (SchemaV1.Merchant).
public struct MerchantRecord: Codable, Sendable, Equatable {
    public var id: UUID
    public var canonicalName: String
    public var aliases: [String]
    public var logoSymbol: String?
    public var defaultCategoryID: UUID?

    public init(id: UUID, canonicalName: String, aliases: [String], logoSymbol: String?,
                defaultCategoryID: UUID?) {
        self.id = id; self.canonicalName = canonicalName; self.aliases = aliases
        self.logoSymbol = logoSymbol; self.defaultCategoryID = defaultCategoryID
    }
}

/// Tranzacție (SchemaV1.Transaction). Etichetele sunt `tagIDs`; bonul se leagă din `ReceiptRecord.transactionID`.
public struct TransactionRecord: Codable, Sendable, Equatable {
    public var id: UUID
    public var amountMinor: Int64
    public var currency: String
    public var amountBaseMinor: Int64
    public var date: Date
    public var note: String?
    public var sourceRaw: String
    public var statusRaw: String
    public var rawMerchant: String?
    public var cardLabel: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var merchantID: UUID?
    public var categoryID: UUID?
    public var tagIDs: [UUID]

    public init(id: UUID, amountMinor: Int64, currency: String, amountBaseMinor: Int64, date: Date,
                note: String?, sourceRaw: String, statusRaw: String, rawMerchant: String?,
                cardLabel: String?, createdAt: Date, updatedAt: Date, merchantID: UUID?,
                categoryID: UUID?, tagIDs: [UUID]) {
        self.id = id; self.amountMinor = amountMinor; self.currency = currency
        self.amountBaseMinor = amountBaseMinor; self.date = date; self.note = note
        self.sourceRaw = sourceRaw; self.statusRaw = statusRaw; self.rawMerchant = rawMerchant
        self.cardLabel = cardLabel; self.createdAt = createdAt; self.updatedAt = updatedAt
        self.merchantID = merchantID; self.categoryID = categoryID; self.tagIDs = tagIDs
    }
}

/// Împărțire de tranzacție (SchemaV1.TransactionSplit).
public struct TransactionSplitRecord: Codable, Sendable, Equatable {
    public var id: UUID
    public var amountMinor: Int64
    public var note: String?
    public var categoryID: UUID?
    public var transactionID: UUID?

    public init(id: UUID, amountMinor: Int64, note: String?, categoryID: UUID?, transactionID: UUID?) {
        self.id = id; self.amountMinor = amountMinor; self.note = note
        self.categoryID = categoryID; self.transactionID = transactionID
    }
}

/// Bon scanat (SchemaV1.Receipt).
public struct ReceiptRecord: Codable, Sendable, Equatable {
    public var id: UUID
    public var imageFileName: String?
    public var ocrText: String
    public var scannedAt: Date
    public var transactionID: UUID?

    public init(id: UUID, imageFileName: String?, ocrText: String, scannedAt: Date, transactionID: UUID?) {
        self.id = id; self.imageFileName = imageFileName; self.ocrText = ocrText
        self.scannedAt = scannedAt; self.transactionID = transactionID
    }
}

/// Linie de bon (SchemaV1.ReceiptItem).
public struct ReceiptItemRecord: Codable, Sendable, Equatable {
    public var id: UUID
    public var rawText: String
    public var quantity: Decimal
    public var unitPriceMinor: Int64
    public var totalMinor: Int64
    public var currency: String
    public var receiptID: UUID?
    public var productID: UUID?
    public var categoryID: UUID?

    public init(id: UUID, rawText: String, quantity: Decimal, unitPriceMinor: Int64, totalMinor: Int64,
                currency: String, receiptID: UUID?, productID: UUID?, categoryID: UUID?) {
        self.id = id; self.rawText = rawText; self.quantity = quantity
        self.unitPriceMinor = unitPriceMinor; self.totalMinor = totalMinor; self.currency = currency
        self.receiptID = receiptID; self.productID = productID; self.categoryID = categoryID
    }
}

/// Produs normalizat (SchemaV1.Product; `aliases` din SchemaV2, ADR-0004).
public struct ProductRecord: Codable, Sendable, Equatable {
    public var id: UUID
    public var canonicalName: String
    public var variant: String?
    public var categoryID: UUID?
    /// Titluri anterioare (text normalizat „canonical variant”). Lipsă în backup-uri vechi → `[]`.
    public var aliases: [String]

    public init(id: UUID, canonicalName: String, variant: String?, categoryID: UUID?, aliases: [String] = []) {
        self.id = id; self.canonicalName = canonicalName; self.variant = variant; self.categoryID = categoryID
        self.aliases = aliases
    }

    private enum CodingKeys: String, CodingKey {
        case id, canonicalName, variant, categoryID, aliases
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        canonicalName = try c.decode(String.self, forKey: .canonicalName)
        variant = try c.decodeIfPresent(String.self, forKey: .variant)
        categoryID = try c.decodeIfPresent(UUID.self, forKey: .categoryID)
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(canonicalName, forKey: .canonicalName)
        try c.encodeIfPresent(variant, forKey: .variant)
        try c.encodeIfPresent(categoryID, forKey: .categoryID)
        try c.encode(aliases, forKey: .aliases)
    }
}

/// Punct de preț (SchemaV1.PricePoint).
public struct PricePointRecord: Codable, Sendable, Equatable {
    public var id: UUID
    public var date: Date
    public var unitPriceMinor: Int64
    public var currency: String
    public var productID: UUID?
    public var merchantID: UUID?

    public init(id: UUID, date: Date, unitPriceMinor: Int64, currency: String, productID: UUID?,
                merchantID: UUID?) {
        self.id = id; self.date = date; self.unitPriceMinor = unitPriceMinor; self.currency = currency
        self.productID = productID; self.merchantID = merchantID
    }
}

/// Buget (SchemaV1.Budget).
public struct BudgetRecord: Codable, Sendable, Equatable {
    public var id: UUID
    public var month: String?
    public var scopeRaw: String
    public var limitMinor: Int64
    public var currency: String
    public var alertThresholds: [Int]
    public var categoryID: UUID?
    public var merchantID: UUID?

    public init(id: UUID, month: String?, scopeRaw: String, limitMinor: Int64, currency: String,
                alertThresholds: [Int], categoryID: UUID?, merchantID: UUID?) {
        self.id = id; self.month = month; self.scopeRaw = scopeRaw; self.limitMinor = limitMinor
        self.currency = currency; self.alertThresholds = alertThresholds
        self.categoryID = categoryID; self.merchantID = merchantID
    }
}

/// Regulă recurentă (SchemaV1.RecurringRule).
public struct RecurringRuleRecord: Codable, Sendable, Equatable {
    public var id: UUID
    public var expectedAmountMinor: Int64
    public var currency: String
    public var cadenceRaw: String
    public var nextDate: Date
    public var isConfirmed: Bool
    public var merchantID: UUID?

    public init(id: UUID, expectedAmountMinor: Int64, currency: String, cadenceRaw: String,
                nextDate: Date, isConfirmed: Bool, merchantID: UUID?) {
        self.id = id; self.expectedAmountMinor = expectedAmountMinor; self.currency = currency
        self.cadenceRaw = cadenceRaw; self.nextDate = nextDate; self.isConfirmed = isConfirmed
        self.merchantID = merchantID
    }
}

/// Etichetă (SchemaV1.Tag). Legătura cu tranzacțiile e în `TransactionRecord.tagIDs`.
public struct TagRecord: Codable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var colorHex: String

    public init(id: UUID, name: String, colorHex: String) {
        self.id = id; self.name = name; self.colorHex = colorHex
    }
}

/// Regulă de categorisire persistată (SchemaV1.CategorizationRule).
public struct RuleRecord: Codable, Sendable, Equatable {
    public var id: UUID
    public var pattern: String
    public var kindRaw: String
    public var priority: Int
    public var minAmountMinor: Int64?
    public var maxAmountMinor: Int64?
    public var currency: String?
    public var isLearned: Bool
    public var createdAt: Date
    public var categoryID: UUID?

    public init(id: UUID, pattern: String, kindRaw: String, priority: Int, minAmountMinor: Int64?,
                maxAmountMinor: Int64?, currency: String?, isLearned: Bool, createdAt: Date,
                categoryID: UUID?) {
        self.id = id; self.pattern = pattern; self.kindRaw = kindRaw; self.priority = priority
        self.minAmountMinor = minAmountMinor; self.maxAmountMinor = maxAmountMinor
        self.currency = currency; self.isLearned = isLearned; self.createdAt = createdAt
        self.categoryID = categoryID
    }
}

// MARK: - Erori de validare

/// Motivele pentru care un `BackupPayload` nu poate fi importat.
public enum BackupValidationError: Error, Sendable, Equatable {
    /// `formatVersion` mai mare decât `BackupPayload.currentFormatVersion` (sau mai mic de 1).
    case unsupportedFormatVersion(Int)
    /// Același ID apare de două ori în aceeași colecție.
    case duplicateID(collection: String, id: UUID)
    /// `field` din înregistrarea `id` din `collection` indică un ID care nu există.
    case missingReference(collection: String, id: UUID, field: String, target: UUID)
    /// Ierarhia de categorii conține un ciclu care trece prin această categorie.
    case categoryCycle(id: UUID)
}

// MARK: - Payload

/// Conținutul complet al unui backup (înainte de criptare), serializabil JSON.
public struct BackupPayload: Codable, Sendable, Equatable {
    /// Versiunea formatului payload-ului; crește la schimbări incompatibile.
    public static let currentFormatVersion = 1

    public var formatVersion: Int
    /// Versiunea schemei SwiftData din care provine (ex. "1.0.0").
    public var schemaVersion: String
    public var createdAt: Date
    public var appBuild: String

    public var categories: [CategoryRecord]
    public var merchants: [MerchantRecord]
    public var transactions: [TransactionRecord]
    public var splits: [TransactionSplitRecord]
    public var receipts: [ReceiptRecord]
    public var receiptItems: [ReceiptItemRecord]
    public var products: [ProductRecord]
    public var pricePoints: [PricePointRecord]
    public var budgets: [BudgetRecord]
    public var recurringRules: [RecurringRuleRecord]
    public var tags: [TagRecord]
    public var rules: [RuleRecord]

    public init(formatVersion: Int = BackupPayload.currentFormatVersion, schemaVersion: String = "1.0.0",
                createdAt: Date, appBuild: String,
                categories: [CategoryRecord] = [], merchants: [MerchantRecord] = [],
                transactions: [TransactionRecord] = [], splits: [TransactionSplitRecord] = [],
                receipts: [ReceiptRecord] = [], receiptItems: [ReceiptItemRecord] = [],
                products: [ProductRecord] = [], pricePoints: [PricePointRecord] = [],
                budgets: [BudgetRecord] = [], recurringRules: [RecurringRuleRecord] = [],
                tags: [TagRecord] = [], rules: [RuleRecord] = []) {
        self.formatVersion = formatVersion; self.schemaVersion = schemaVersion
        self.createdAt = createdAt; self.appBuild = appBuild
        self.categories = categories; self.merchants = merchants; self.transactions = transactions
        self.splits = splits; self.receipts = receipts; self.receiptItems = receiptItems
        self.products = products; self.pricePoints = pricePoints; self.budgets = budgets
        self.recurringRules = recurringRules; self.tags = tags; self.rules = rules
    }

    // MARK: JSON

    /// Encoder determinist: chei sortate; `Date` ca secunde față de epoca de referință (`Double`,
    /// round-trip exact, inclusiv fracțiuni de secundă).
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .deferredToDate
        return encoder
    }

    /// Decoder pereche pentru `makeEncoder()`.
    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        return decoder
    }

    // MARK: Validare

    /// Verifică versiunea, unicitatea ID-urilor, integritatea referințelor și lipsa ciclurilor în categorii.
    /// Aruncă prima problemă găsită (ordinea: versiune, duplicate, referințe, cicluri).
    public func validate() throws {
        guard formatVersion >= 1, formatVersion <= BackupPayload.currentFormatVersion else {
            throw BackupValidationError.unsupportedFormatVersion(formatVersion)
        }

        func idSet(_ collection: String, _ ids: [UUID]) throws -> Set<UUID> {
            var seen = Set<UUID>()
            for id in ids where !seen.insert(id).inserted {
                throw BackupValidationError.duplicateID(collection: collection, id: id)
            }
            return seen
        }
        let categoryIDs = try idSet("categories", categories.map(\.id))
        let merchantIDs = try idSet("merchants", merchants.map(\.id))
        let transactionIDs = try idSet("transactions", transactions.map(\.id))
        _ = try idSet("splits", splits.map(\.id))
        let receiptIDs = try idSet("receipts", receipts.map(\.id))
        _ = try idSet("receiptItems", receiptItems.map(\.id))
        let productIDs = try idSet("products", products.map(\.id))
        _ = try idSet("pricePoints", pricePoints.map(\.id))
        _ = try idSet("budgets", budgets.map(\.id))
        _ = try idSet("recurringRules", recurringRules.map(\.id))
        let tagIDs = try idSet("tags", tags.map(\.id))
        _ = try idSet("rules", rules.map(\.id))

        func check(_ collection: String, _ id: UUID, _ field: String, _ target: UUID?,
                   in valid: Set<UUID>) throws {
            if let target, !valid.contains(target) {
                throw BackupValidationError.missingReference(
                    collection: collection, id: id, field: field, target: target)
            }
        }

        for c in categories { try check("categories", c.id, "parentID", c.parentID, in: categoryIDs) }
        for m in merchants { try check("merchants", m.id, "defaultCategoryID", m.defaultCategoryID, in: categoryIDs) }
        for t in transactions {
            try check("transactions", t.id, "merchantID", t.merchantID, in: merchantIDs)
            try check("transactions", t.id, "categoryID", t.categoryID, in: categoryIDs)
            for tag in t.tagIDs { try check("transactions", t.id, "tagIDs", tag, in: tagIDs) }
        }
        for s in splits {
            try check("splits", s.id, "categoryID", s.categoryID, in: categoryIDs)
            try check("splits", s.id, "transactionID", s.transactionID, in: transactionIDs)
        }
        for r in receipts { try check("receipts", r.id, "transactionID", r.transactionID, in: transactionIDs) }
        for i in receiptItems {
            try check("receiptItems", i.id, "receiptID", i.receiptID, in: receiptIDs)
            try check("receiptItems", i.id, "productID", i.productID, in: productIDs)
            try check("receiptItems", i.id, "categoryID", i.categoryID, in: categoryIDs)
        }
        for p in products { try check("products", p.id, "categoryID", p.categoryID, in: categoryIDs) }
        for p in pricePoints {
            try check("pricePoints", p.id, "productID", p.productID, in: productIDs)
            try check("pricePoints", p.id, "merchantID", p.merchantID, in: merchantIDs)
        }
        for b in budgets {
            try check("budgets", b.id, "categoryID", b.categoryID, in: categoryIDs)
            try check("budgets", b.id, "merchantID", b.merchantID, in: merchantIDs)
        }
        for r in recurringRules { try check("recurringRules", r.id, "merchantID", r.merchantID, in: merchantIDs) }
        for r in rules { try check("rules", r.id, "categoryID", r.categoryID, in: categoryIDs) }

        try validateCategoryHierarchy()
    }

    private func validateCategoryHierarchy() throws {
        let parent = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.parentID) })
        var verified = Set<UUID>()
        for start in categories.map(\.id) where !verified.contains(start) {
            var path = Set<UUID>()
            var current: UUID? = start
            while let node = current, !verified.contains(node) {
                guard path.insert(node).inserted else {
                    throw BackupValidationError.categoryCycle(id: node)
                }
                current = parent[node] ?? nil
            }
            verified.formUnion(path)
        }
    }
}
