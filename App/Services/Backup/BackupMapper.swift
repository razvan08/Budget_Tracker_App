import BudgetCore
import Foundation
import SwiftData

/// Conversie între modelele SwiftData (schema curentă) și `BackupPayload`. Rulează pe `ModelContext`-ul primit,
/// sincron, pe firul apelantului.
enum BackupMapper {
    // MARK: - Export

    static func makePayload(from context: ModelContext, appBuild: String, now: Date = Date()) throws -> BackupPayload {
        func byID<T>(_ items: [T], _ id: (T) -> UUID) -> [T] { items.sorted { id($0).uuidString < id($1).uuidString } }
        func ids(_ models: [UUID]) -> [UUID] { models.sorted { $0.uuidString < $1.uuidString } }

        let categories = try context.fetch(FetchDescriptor<BudgetCategory>())
        let merchants = try context.fetch(FetchDescriptor<BudgetMerchant>())
        let transactions = try context.fetch(FetchDescriptor<BudgetTransaction>())
        let splits = try context.fetch(FetchDescriptor<BudgetTransactionSplit>())
        let receipts = try context.fetch(FetchDescriptor<BudgetReceipt>())
        let items = try context.fetch(FetchDescriptor<BudgetReceiptItem>())
        let products = try context.fetch(FetchDescriptor<BudgetProduct>())
        let pricePoints = try context.fetch(FetchDescriptor<BudgetPricePoint>())
        let budgets = try context.fetch(FetchDescriptor<BudgetLimit>())
        let recurring = try context.fetch(FetchDescriptor<BudgetRecurringRule>())
        let tags = try context.fetch(FetchDescriptor<BudgetTag>())
        let rules = try context.fetch(FetchDescriptor<StoredCategorizationRule>())

        let categoryRecords: [CategoryRecord] = byID(categories, { $0.id }).map {
            CategoryRecord(id: $0.id, name: $0.name, icon: $0.icon, colorHex: $0.colorHex,
                           sortOrder: $0.sortOrder, isSystem: $0.isSystem, parentID: $0.parent?.id)
        }
        let merchantRecords: [MerchantRecord] = byID(merchants, { $0.id }).map {
            MerchantRecord(id: $0.id, canonicalName: $0.canonicalName, aliases: $0.aliases,
                           logoSymbol: $0.logoSymbol, defaultCategoryID: $0.defaultCategory?.id)
        }
        let transactionRecords: [TransactionRecord] = byID(transactions, { $0.id }).map {
            TransactionRecord(id: $0.id, amountMinor: $0.amountMinor, currency: $0.currency,
                              amountBaseMinor: $0.amountBaseMinor, date: $0.date, note: $0.note,
                              sourceRaw: $0.sourceRaw, statusRaw: $0.statusRaw, rawMerchant: $0.rawMerchant,
                              cardLabel: $0.cardLabel, createdAt: $0.createdAt, updatedAt: $0.updatedAt,
                              merchantID: $0.merchant?.id, categoryID: $0.category?.id,
                              tagIDs: ids($0.tags.map { $0.id }))
        }
        let splitRecords: [TransactionSplitRecord] = byID(splits, { $0.id }).map {
            TransactionSplitRecord(id: $0.id, amountMinor: $0.amountMinor, note: $0.note,
                                   categoryID: $0.category?.id, transactionID: $0.transaction?.id)
        }
        let receiptRecords: [ReceiptRecord] = byID(receipts, { $0.id }).map {
            ReceiptRecord(id: $0.id, imageFileName: $0.imageFileName, ocrText: $0.ocrText,
                          scannedAt: $0.scannedAt, transactionID: $0.transaction?.id)
        }
        let itemRecords: [ReceiptItemRecord] = byID(items, { $0.id }).map {
            ReceiptItemRecord(id: $0.id, rawText: $0.rawText, quantity: $0.quantity,
                              unitPriceMinor: $0.unitPriceMinor, totalMinor: $0.totalMinor,
                              currency: $0.currency, receiptID: $0.receipt?.id,
                              productID: $0.product?.id, categoryID: $0.category?.id)
        }
        let productRecords: [ProductRecord] = byID(products, { $0.id }).map {
            ProductRecord(id: $0.id, canonicalName: $0.canonicalName, variant: $0.variant,
                          categoryID: $0.category?.id, aliases: $0.aliases)
        }
        let pricePointRecords: [PricePointRecord] = byID(pricePoints, { $0.id }).map {
            PricePointRecord(id: $0.id, date: $0.date, unitPriceMinor: $0.unitPriceMinor,
                             currency: $0.currency, productID: $0.product?.id, merchantID: $0.merchant?.id)
        }
        let budgetRecords: [BudgetRecord] = byID(budgets, { $0.id }).map {
            BudgetRecord(id: $0.id, month: $0.month, scopeRaw: $0.scopeRaw, limitMinor: $0.limitMinor,
                         currency: $0.currency, alertThresholds: $0.alertThresholds,
                         categoryID: $0.category?.id, merchantID: $0.merchant?.id)
        }
        let recurringRecords: [RecurringRuleRecord] = byID(recurring, { $0.id }).map {
            RecurringRuleRecord(id: $0.id, expectedAmountMinor: $0.expectedAmountMinor, currency: $0.currency,
                                cadenceRaw: $0.cadenceRaw, nextDate: $0.nextDate, isConfirmed: $0.isConfirmed,
                                merchantID: $0.merchant?.id)
        }
        let tagRecords: [TagRecord] = byID(tags, { $0.id }).map {
            TagRecord(id: $0.id, name: $0.name, colorHex: $0.colorHex)
        }
        let ruleRecords: [RuleRecord] = byID(rules, { $0.id }).map {
            RuleRecord(id: $0.id, pattern: $0.pattern, kindRaw: $0.kindRaw, priority: $0.priority,
                       minAmountMinor: $0.minAmountMinor, maxAmountMinor: $0.maxAmountMinor,
                       currency: $0.currency, isLearned: $0.isLearned, createdAt: $0.createdAt,
                       categoryID: $0.category?.id)
        }

        return BackupPayload(
            schemaVersion: StoreVersion(BudgetMigrationPlan.currentSchemaVersion).description,
            createdAt: now, appBuild: appBuild,
            categories: categoryRecords, merchants: merchantRecords, transactions: transactionRecords,
            splits: splitRecords, receipts: receiptRecords, receiptItems: itemRecords,
            products: productRecords, pricePoints: pricePointRecords, budgets: budgetRecords,
            recurringRules: recurringRecords, tags: tagRecords, rules: ruleRecords)
    }

    // MARK: - Restaurare (înlocuire completă)

    /// Înlocuiește COMPLET conținutul store-ului cu `payload`: după `validate()`, rezultatul final conține exact
    /// entitățile din payload și nimic altceva. Implementare: potrivire după `id` (upsert) + ștergerea entităților
    /// care nu sunt în payload, apoi UN singur `save()`. Motiv: `id` e `@Attribute(.unique)`, iar la o restaurare pe
    /// același dispozitiv ID-urile din payload coincid cu cele existente — „șterge tot + inserează aceleași ID-uri”
    /// în aceeași salvare ar intra în conflictul de unicitate/upsert al SwiftData. Orice eroare înainte de `save()`
    /// ⇒ `context.rollback()` (store-ul rămâne neatins; modificările nesalvate anterioare ale contextului se pierd
    /// — apelantul salvează înainte, vezi `BackupService.importBackup`).
    static func restore(_ payload: BackupPayload, into context: ModelContext) throws {
        try payload.validate()
        // Un tranzacție poate avea un singur bon (relație one-to-one).
        var receiptTransactions = Set<UUID>()
        for r in payload.receipts {
            if let t = r.transactionID, !receiptTransactions.insert(t).inserted { throw BackupError.inconsistentPayload }
        }

        do {
            // 0. Existente
            let oldCategories = try context.fetch(FetchDescriptor<BudgetCategory>())
            let oldMerchants = try context.fetch(FetchDescriptor<BudgetMerchant>())
            let oldTransactions = try context.fetch(FetchDescriptor<BudgetTransaction>())
            let oldSplits = try context.fetch(FetchDescriptor<BudgetTransactionSplit>())
            let oldReceipts = try context.fetch(FetchDescriptor<BudgetReceipt>())
            let oldItems = try context.fetch(FetchDescriptor<BudgetReceiptItem>())
            let oldProducts = try context.fetch(FetchDescriptor<BudgetProduct>())
            let oldPricePoints = try context.fetch(FetchDescriptor<BudgetPricePoint>())
            let oldBudgets = try context.fetch(FetchDescriptor<BudgetLimit>())
            let oldRecurring = try context.fetch(FetchDescriptor<BudgetRecurringRule>())
            let oldTags = try context.fetch(FetchDescriptor<BudgetTag>())
            let oldRules = try context.fetch(FetchDescriptor<StoredCategorizationRule>())

            // 1. Câmpuri scalare (insert sau actualizare)
            let categories = upsert(payload.categories, existing: oldCategories, context: context,
                                    recordID: { $0.id }, modelID: { $0.id },
                                    make: { BudgetCategory(id: $0.id, name: $0.name) }) { m, r in
                m.name = r.name; m.icon = r.icon; m.colorHex = r.colorHex
                m.sortOrder = r.sortOrder; m.isSystem = r.isSystem
            }
            let merchants = upsert(payload.merchants, existing: oldMerchants, context: context,
                                   recordID: { $0.id }, modelID: { $0.id },
                                   make: { BudgetMerchant(id: $0.id, canonicalName: $0.canonicalName) }) { m, r in
                m.canonicalName = r.canonicalName; m.aliases = r.aliases; m.logoSymbol = r.logoSymbol
            }
            let transactions = upsert(payload.transactions, existing: oldTransactions, context: context,
                                      recordID: { $0.id }, modelID: { $0.id },
                                      make: { BudgetTransaction(id: $0.id, amountMinor: $0.amountMinor) }) { m, r in
                m.amountMinor = r.amountMinor; m.currency = r.currency; m.amountBaseMinor = r.amountBaseMinor
                m.date = r.date; m.note = r.note; m.sourceRaw = r.sourceRaw; m.statusRaw = r.statusRaw
                m.rawMerchant = r.rawMerchant; m.cardLabel = r.cardLabel
                m.createdAt = r.createdAt; m.updatedAt = r.updatedAt
            }
            let splits = upsert(payload.splits, existing: oldSplits, context: context,
                                recordID: { $0.id }, modelID: { $0.id },
                                make: { BudgetTransactionSplit(id: $0.id, amountMinor: $0.amountMinor) }) { m, r in
                m.amountMinor = r.amountMinor; m.note = r.note
            }
            let receipts = upsert(payload.receipts, existing: oldReceipts, context: context,
                                  recordID: { $0.id }, modelID: { $0.id },
                                  make: { BudgetReceipt(id: $0.id) }) { m, r in
                m.imageFileName = r.imageFileName; m.ocrText = r.ocrText; m.scannedAt = r.scannedAt
            }
            let items = upsert(payload.receiptItems, existing: oldItems, context: context,
                               recordID: { $0.id }, modelID: { $0.id },
                               make: { BudgetReceiptItem(id: $0.id, rawText: $0.rawText) }) { m, r in
                m.rawText = r.rawText; m.quantity = r.quantity; m.unitPriceMinor = r.unitPriceMinor
                m.totalMinor = r.totalMinor; m.currency = r.currency
            }
            let products = upsert(payload.products, existing: oldProducts, context: context,
                                  recordID: { $0.id }, modelID: { $0.id },
                                  make: { BudgetProduct(id: $0.id, canonicalName: $0.canonicalName) }) { m, r in
                m.canonicalName = r.canonicalName; m.variant = r.variant; m.aliases = r.aliases
            }
            let pricePoints = upsert(payload.pricePoints, existing: oldPricePoints, context: context,
                                     recordID: { $0.id }, modelID: { $0.id },
                                     make: { BudgetPricePoint(id: $0.id, unitPriceMinor: $0.unitPriceMinor) }) { m, r in
                m.date = r.date; m.unitPriceMinor = r.unitPriceMinor; m.currency = r.currency
            }
            let budgets = upsert(payload.budgets, existing: oldBudgets, context: context,
                                 recordID: { $0.id }, modelID: { $0.id },
                                 make: { BudgetLimit(id: $0.id, limitMinor: $0.limitMinor) }) { m, r in
                m.month = r.month; m.scopeRaw = r.scopeRaw; m.limitMinor = r.limitMinor
                m.currency = r.currency; m.alertThresholds = r.alertThresholds
            }
            let recurring = upsert(payload.recurringRules, existing: oldRecurring, context: context,
                                   recordID: { $0.id }, modelID: { $0.id },
                                   make: { BudgetRecurringRule(id: $0.id, expectedAmountMinor: $0.expectedAmountMinor) }) { m, r in
                m.expectedAmountMinor = r.expectedAmountMinor; m.currency = r.currency
                m.cadenceRaw = r.cadenceRaw; m.nextDate = r.nextDate; m.isConfirmed = r.isConfirmed
            }
            let tags = upsert(payload.tags, existing: oldTags, context: context,
                              recordID: { $0.id }, modelID: { $0.id },
                              make: { BudgetTag(id: $0.id, name: $0.name) }) { m, r in
                m.name = r.name; m.colorHex = r.colorHex
            }
            let rules = upsert(payload.rules, existing: oldRules, context: context,
                               recordID: { $0.id }, modelID: { $0.id },
                               make: { StoredCategorizationRule(id: $0.id, pattern: $0.pattern) }) { m, r in
                m.pattern = r.pattern; m.kindRaw = r.kindRaw; m.priority = r.priority
                m.minAmountMinor = r.minAmountMinor; m.maxAmountMinor = r.maxAmountMinor
                m.currency = r.currency; m.isLearned = r.isLearned; m.createdAt = r.createdAt
            }

            // 2. Relații (toate câmpurile se setează explicit, inclusiv la nil, ca să nu rămână legături vechi).
            //    Se fac ÎNAINTE de ștergeri: nicio entitate păstrată nu mai indică spre una ștearsă, deci regulile
            //    de cascadă nu pot lua cu ele entități care trebuie să rămână.
            for r in payload.categories { categories[r.id]?.parent = try pick(r.parentID, categories) }
            for r in payload.merchants { merchants[r.id]?.defaultCategory = try pick(r.defaultCategoryID, categories) }
            for r in payload.transactions {
                guard let m = transactions[r.id] else { continue }
                m.merchant = try pick(r.merchantID, merchants)
                m.category = try pick(r.categoryID, categories)
                m.tags = try r.tagIDs.map { id in
                    guard let tag = tags[id] else { throw BackupError.inconsistentPayload }
                    return tag
                }
            }
            for r in payload.splits {
                guard let m = splits[r.id] else { continue }
                m.category = try pick(r.categoryID, categories)
                m.transaction = try pick(r.transactionID, transactions)
            }
            for r in payload.receipts { receipts[r.id]?.transaction = try pick(r.transactionID, transactions) }
            for r in payload.receiptItems {
                guard let m = items[r.id] else { continue }
                m.receipt = try pick(r.receiptID, receipts)
                m.product = try pick(r.productID, products)
                m.category = try pick(r.categoryID, categories)
            }
            for r in payload.products { products[r.id]?.category = try pick(r.categoryID, categories) }
            for r in payload.pricePoints {
                guard let m = pricePoints[r.id] else { continue }
                m.product = try pick(r.productID, products)
                m.merchant = try pick(r.merchantID, merchants)
            }
            for r in payload.budgets {
                guard let m = budgets[r.id] else { continue }
                m.category = try pick(r.categoryID, categories)
                m.merchant = try pick(r.merchantID, merchants)
            }
            for r in payload.recurringRules { recurring[r.id]?.merchant = try pick(r.merchantID, merchants) }
            for r in payload.rules { rules[r.id]?.category = try pick(r.categoryID, categories) }

            // 3. Ștergerea a tot ce nu e în payload.
            for m in oldTransactions where transactions[m.id] == nil { context.delete(m) }
            for m in oldSplits where splits[m.id] == nil { context.delete(m) }
            for m in oldReceipts where receipts[m.id] == nil { context.delete(m) }
            for m in oldItems where items[m.id] == nil { context.delete(m) }
            for m in oldPricePoints where pricePoints[m.id] == nil { context.delete(m) }
            for m in oldBudgets where budgets[m.id] == nil { context.delete(m) }
            for m in oldRecurring where recurring[m.id] == nil { context.delete(m) }
            for m in oldRules where rules[m.id] == nil { context.delete(m) }
            for m in oldProducts where products[m.id] == nil { context.delete(m) }
            for m in oldMerchants where merchants[m.id] == nil { context.delete(m) }
            for m in oldTags where tags[m.id] == nil { context.delete(m) }
            for m in oldCategories where categories[m.id] == nil { context.delete(m) }

            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    // MARK: - Intern

    private static func upsert<M: PersistentModel, R>(
        _ records: [R], existing: [M], context: ModelContext,
        recordID: (R) -> UUID, modelID: (M) -> UUID,
        make: (R) -> M, apply: (M, R) -> Void
    ) -> [UUID: M] {
        let current = Dictionary(existing.map { (modelID($0), $0) }, uniquingKeysWith: { first, _ in first })
        var result: [UUID: M] = [:]
        for record in records {
            let id = recordID(record)
            let model: M
            if let found = current[id] {
                model = found
            } else {
                model = make(record)
                context.insert(model)
            }
            apply(model, record)
            result[id] = model
        }
        return result
    }

    private static func pick<M>(_ id: UUID?, _ models: [UUID: M]) throws -> M? {
        guard let id else { return nil }
        guard let model = models[id] else { throw BackupError.inconsistentPayload }
        return model
    }
}
