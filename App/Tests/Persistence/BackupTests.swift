import BudgetCore
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import Budget

// Iterații minime permise de envelope: testele rămân rapide, dar trec prin același cod ca în producție.
private let testIterations = BackupEnvelope.minimumIterations
private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
private let password = "cal verde 🐴 baterie"

private func makeBackupStack() throws -> (container: ModelContainer, context: ModelContext) {
    let container = try PersistenceController.makeContainer(inMemory: true)
    return (container, ModelContext(container))
}

private func capturedError(_ body: () throws -> Void) -> (any Error)? {
    do { try body(); return nil } catch { return error }
}

/// Date sintetice care ating toate cele 12 entități, toate relațiile și valori-limită.
private func populateSample(_ ctx: ModelContext) throws {
    let parent = BudgetCategory(name: "Mâncare 🍎", icon: "cart", colorHex: "#FF0000", sortOrder: 2, isSystem: true)
    let child = BudgetCategory(name: "Lactate", icon: "drop", colorHex: "#00FF00", sortOrder: 5)
    let other = BudgetCategory(name: "Transport")
    for c in [parent, child, other] { ctx.insert(c) }
    child.parent = parent

    let merchant = BudgetMerchant(canonicalName: "Magazin Test", aliases: ["MAGAZIN TEST 123", "Magazin Test; Cluj"], logoSymbol: "cart.fill")
    ctx.insert(merchant)
    merchant.defaultCategory = parent

    let tagA = BudgetTag(name: "vacanță", colorHex: "#123456")
    let tagB = BudgetTag(name: "aniversare")
    ctx.insert(tagA); ctx.insert(tagB)

    let tx1 = BudgetTransaction(amountMinor: Int64.max - 7, currency: "EUR", amountBaseMinor: Int64.min + 3,
                                date: Date(timeIntervalSinceReferenceDate: 800_000_000.123456),
                                source: .applePay, status: .pending,
                                note: "linie 1\nlinie \"2\"; ș ț ă", rawMerchant: "MAGAZIN TEST 123", cardLabel: "•••• 1234")
    tx1.createdAt = Date(timeIntervalSinceReferenceDate: 799_999_000.5)
    tx1.updatedAt = Date(timeIntervalSinceReferenceDate: 799_999_500.25)
    let tx2 = BudgetTransaction(amountMinor: 0, date: Date(timeIntervalSinceReferenceDate: 700_000_000))
    ctx.insert(tx1); ctx.insert(tx2)
    tx1.merchant = merchant; tx1.category = child; tx1.tags = [tagA, tagB]

    let receipt = BudgetReceipt(imageFileName: "bon-1.jpg", ocrText: "LAPTE 1,375 x 7,99", scannedAt: Date(timeIntervalSinceReferenceDate: 800_000_100.75))
    ctx.insert(receipt)
    receipt.transaction = tx1

    let product = BudgetProduct(canonicalName: "Lapte", variant: "1.5% grăsime")
    ctx.insert(product)
    product.category = child
    product.aliases = ["Lapte Brand Test 1L", "Lapte Vechi; Test ș"]

    let item = BudgetReceiptItem(rawText: "LAPTE", quantity: Decimal(string: "1.375")!, unitPriceMinor: 799, totalMinor: 1099, currency: "RON")
    ctx.insert(item)
    item.receipt = receipt; item.product = product; item.category = child

    let price = BudgetPricePoint(date: Date(timeIntervalSinceReferenceDate: 800_000_000), unitPriceMinor: 799)
    ctx.insert(price)
    price.product = product; price.merchant = merchant

    for (i, minor) in [Int64(400), Int64(699)].enumerated() {
        let split = BudgetTransactionSplit(amountMinor: minor, note: i == 0 ? "parte" : nil)
        ctx.insert(split)
        split.transaction = tx1; split.category = i == 0 ? child : nil
    }

    let catBudget = BudgetLimit(month: "2026-11", scope: .category, limitMinor: 150_000, currency: "RON", alertThresholds: [50, 90, 100])
    let merchantBudget = BudgetLimit(scope: .merchant, limitMinor: 20_000)
    let totalBudget = BudgetLimit(limitMinor: 500_000)
    for b in [catBudget, merchantBudget, totalBudget] { ctx.insert(b) }
    catBudget.category = parent; merchantBudget.merchant = merchant

    let recurring = BudgetRecurringRule(expectedAmountMinor: 4999, currency: "RON", cadence: .yearly,
                                        nextDate: Date(timeIntervalSinceReferenceDate: 810_000_000.5), isConfirmed: true)
    ctx.insert(recurring)
    recurring.merchant = merchant

    let rule = StoredCategorizationRule(pattern: "magazin test", kindRaw: "prefix", priority: 7, minAmountMinor: 100,
                                        maxAmountMinor: 99_999, currency: nil, isLearned: true,
                                        createdAt: Date(timeIntervalSinceReferenceDate: 750_000_000.5))
    ctx.insert(rule)
    rule.category = parent
    try ctx.save()
}

private func count<M: PersistentModel>(_ type: M.Type, _ ctx: ModelContext) throws -> Int {
    try ctx.fetchCount(FetchDescriptor<M>())
}

@Suite("Backup")
struct BackupTests {
    // MARK: - Criptare

    @Test func pbkdf2MatchesKnownVectors() throws {
        func hex(_ key: SymmetricKey) -> String {
            key.withUnsafeBytes { Data($0) }.map { String(format: "%02x", $0) }.joined()
        }
        let salt = Data("salt".utf8)
        #expect(hex(try BackupCrypto.deriveKey(password: "password", salt: salt, iterations: 1))
                == "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")
        #expect(hex(try BackupCrypto.deriveKey(password: "password", salt: salt, iterations: 4096))
                == "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
    }

    @Test func cryptoRoundTripAndFreshSalt() throws {
        let plain = Data("conținut secret ăîșț".utf8)
        let a = try BackupCrypto.seal(plain, password: password, iterations: testIterations)
        let b = try BackupCrypto.seal(plain, password: password, iterations: testIterations)
        #expect(a != b)
        let envelopeA = try BackupEnvelope.parse(a)
        let envelopeB = try BackupEnvelope.parse(b)
        #expect(envelopeA.salt != envelopeB.salt)
        #expect(envelopeA.iterations == testIterations)
        #expect(try BackupCrypto.open(a, password: password) == plain)
        #expect(try BackupCrypto.open(b, password: password) == plain)
    }

    @Test func emptyPasswordIsRejected() throws {
        #expect((capturedError { _ = try BackupCrypto.seal(Data("x".utf8), password: "", iterations: testIterations) } as? BackupError) == .emptyPassword)
        let sealed = try BackupCrypto.seal(Data("x".utf8), password: password, iterations: testIterations)
        #expect((capturedError { _ = try BackupCrypto.open(sealed, password: "") } as? BackupError) == .emptyPassword)
    }

    @Test func iterationsBelowMinimumRejected() {
        let error = capturedError { _ = try BackupCrypto.seal(Data("x".utf8), password: password, iterations: 1_000) }
        #expect((error as? BackupError) == .invalidIterations)
    }

    @Test func passwordIsNormalizedToNFC() throws {
        let composed = "parola-\u{00E9}"
        let decomposed = "parola-e\u{0301}"
        #expect(composed.unicodeScalars.count != decomposed.unicodeScalars.count) // formă diferită la nivel de scalari
        let sealed = try BackupCrypto.seal(Data("x".utf8), password: composed, iterations: testIterations)
        #expect(try BackupCrypto.open(sealed, password: decomposed) == Data("x".utf8))
    }

    @Test func headerIsAuthenticatedAndMatchesSerializedPrefix() throws {
        let sealed = try BackupCrypto.seal(Data("conținut".utf8), password: password, iterations: testIterations)
        let envelope = try BackupEnvelope.parse(sealed)
        #expect(sealed.prefix(BackupEnvelope.headerLength) == BackupCrypto.header(iterations: envelope.iterations, salt: envelope.salt))

        var iterationsFlipped = sealed
        iterationsFlipped[9] ^= 0x01
        #expect((capturedError { _ = try BackupCrypto.open(iterationsFlipped, password: password) } as? BackupError) == .wrongPasswordOrCorrupted)

        var saltFlipped = sealed
        saltFlipped[10] ^= 0x01
        #expect((capturedError { _ = try BackupCrypto.open(saltFlipped, password: password) } as? BackupError) == .wrongPasswordOrCorrupted)
    }

    @Test func tamperedOrTruncatedFilesFail() throws {
        let sealed = try BackupCrypto.seal(Data("conținut de test suficient de lung".utf8), password: password, iterations: testIterations)

        var flipped = sealed
        flipped[flipped.count - 5] ^= 0x01
        #expect((capturedError { _ = try BackupCrypto.open(flipped, password: password) } as? BackupError) == .wrongPasswordOrCorrupted)

        var flippedNonce = sealed
        flippedNonce[BackupEnvelope.headerLength + 2] ^= 0x80
        #expect((capturedError { _ = try BackupCrypto.open(flippedNonce, password: password) } as? BackupError) == .wrongPasswordOrCorrupted)

        let truncated = sealed.prefix(sealed.count - 10)
        #expect((capturedError { _ = try BackupCrypto.open(Data(truncated), password: password) } as? BackupError) == .wrongPasswordOrCorrupted)

        let tooShort = sealed.prefix(10)
        #expect((capturedError { _ = try BackupCrypto.open(Data(tooShort), password: password) } as? BackupError) == .invalidFile)

        var badMagic = sealed
        badMagic[0] ^= 0xFF
        #expect((capturedError { _ = try BackupCrypto.open(badMagic, password: password) } as? BackupError) == .invalidFile)

        #expect((capturedError { _ = try BackupCrypto.open(sealed, password: "alta") } as? BackupError) == .wrongPasswordOrCorrupted)
    }

    // MARK: - Round-trip

    @Test func fullRoundTripIntoAnotherStore() throws {
        let (c1, ctx1) = try makeBackupStack()
        let (c2, ctx2) = try makeBackupStack()
        defer { withExtendedLifetime((c1, c2)) {} }
        try populateSample(ctx1)

        let data = try BackupService.exportBackup(context: ctx1, password: password, appBuild: "7", now: fixedNow, iterations: testIterations)
        let snapshot = StoreSnapshot(storeURL: FileManager.default.temporaryDirectory.appending(path: "absent-\(UUID().uuidString)/Budget.store"))
        let summary = try BackupService.importBackup(data, password: password, context: ctx2, snapshot: snapshot)

        let original = try BackupMapper.makePayload(from: ctx1, appBuild: "7", now: fixedNow)
        let restored = try BackupMapper.makePayload(from: ctx2, appBuild: "7", now: fixedNow)
        #expect(original == restored)
        #expect(summary == BackupSummary(original))
        #expect(summary.categories == 3 && summary.merchants == 1 && summary.transactions == 2)
        #expect(summary.splits == 2 && summary.receipts == 1 && summary.receiptItems == 1)
        #expect(summary.products == 1 && summary.pricePoints == 1 && summary.budgets == 3)
        #expect(summary.recurringRules == 1 && summary.tags == 2 && summary.rules == 1)
        #expect(summary.total == 19)

        // Relații și valori verificate direct pe modelele din store-ul țintă.
        let big = Int64.max - 7
        let tx = try #require(try ctx2.fetch(FetchDescriptor<BudgetTransaction>()).first { $0.amountMinor == big })
        #expect(tx.amountBaseMinor == Int64.min + 3)
        #expect(tx.currency == "EUR" && tx.source == .applePay && tx.status == .pending)
        #expect(tx.note == "linie 1\nlinie \"2\"; ș ț ă")
        #expect(tx.merchant?.canonicalName == "Magazin Test")
        #expect(tx.category?.name == "Lactate" && tx.category?.parent?.name == "Mâncare 🍎")
        #expect(Set(tx.tags.map { $0.name }) == ["vacanță", "aniversare"])
        #expect(tx.splits.count == 2)
        #expect(tx.receipt?.items.first?.quantity == Decimal(string: "1.375")!)
        #expect(tx.receipt?.items.first?.product?.category?.name == "Lactate")
        #expect(tx.date == Date(timeIntervalSinceReferenceDate: 800_000_000.123456))
        let tag = try #require(tx.tags.first)
        #expect(tag.transactions.count == 1)
        let product = try #require(try ctx2.fetch(FetchDescriptor<BudgetProduct>()).first)
        #expect(product.aliases == ["Lapte Brand Test 1L", "Lapte Vechi; Test ș"])
    }

    @Test func payloadCarriesAliasesAndSchemaVersion200() throws {
        let (container, ctx) = try makeBackupStack()
        defer { withExtendedLifetime(container) {} }
        try populateSample(ctx)
        let payload = try BackupMapper.makePayload(from: ctx, appBuild: "1", now: fixedNow)
        #expect(payload.schemaVersion == "2.0.0")
        #expect(payload.formatVersion == 1)
        #expect(payload.products.first?.aliases == ["Lapte Brand Test 1L", "Lapte Vechi; Test ș"])
        // Prin JSON: cheia `aliases` apare și se decodează înapoi identic.
        let decoded = try BackupPayload.makeDecoder().decode(BackupPayload.self, from: BackupPayload.makeEncoder().encode(payload))
        #expect(decoded.schemaVersion == "2.0.0")
        #expect(decoded.products == payload.products)
    }

    @Test func restoringOldPayloadWithoutAliasesGivesEmptyAliases() throws {
        let (c1, source) = try makeBackupStack()
        let (c2, target) = try makeBackupStack()
        defer { withExtendedLifetime((c1, c2)) {} }
        try populateSample(source)
        let current = try BackupMapper.makePayload(from: source, appBuild: "1", now: fixedNow)

        // Payload în forma v0.9: fără cheia `aliases` pe produse, schemaVersion 1.0.0.
        var json = try #require(try JSONSerialization.jsonObject(with: BackupPayload.makeEncoder().encode(current)) as? [String: Any])
        var products = try #require(json["products"] as? [[String: Any]])
        for index in products.indices { products[index].removeValue(forKey: "aliases") }
        json["products"] = products
        json["schemaVersion"] = "1.0.0"
        let old = try BackupPayload.makeDecoder().decode(BackupPayload.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.products.count == 1 && old.products.allSatisfy { $0.aliases.isEmpty })
        try old.validate()

        // Țintă care are deja aliasuri pe același produs: restaurarea înlocuiește complet → goale.
        try BackupMapper.restore(current, into: target)
        #expect(try #require(try target.fetch(FetchDescriptor<BudgetProduct>()).first).aliases.count == 2)
        try BackupMapper.restore(old, into: target)
        let products2 = try target.fetch(FetchDescriptor<BudgetProduct>())
        #expect(products2.count == 1)
        #expect(products2.allSatisfy { $0.aliases == [] })
        #expect(products2.first?.canonicalName == "Lapte")
        #expect(try count(BudgetPricePoint.self, target) == 1)
        #expect(try count(BudgetReceiptItem.self, target) == 1)
    }

    @Test func importRestoresIntoSameStoreWithIdenticalIDs() throws {
        let (container, ctx) = try makeBackupStack()
        defer { withExtendedLifetime(container) {} }
        try populateSample(ctx)
        let before = try BackupMapper.makePayload(from: ctx, appBuild: "1", now: fixedNow)
        let data = try BackupService.exportBackup(context: ctx, password: password, appBuild: "1", now: fixedNow, iterations: testIterations)

        // Modificări ulterioare exportului: una nouă, una ștearsă, una editată.
        ctx.insert(BudgetTransaction(amountMinor: 999_999))
        let editable = try #require(try ctx.fetch(FetchDescriptor<BudgetMerchant>()).first)
        editable.canonicalName = "Altceva"
        ctx.insert(BudgetCategory(name: "Nouă"))
        for t in try ctx.fetch(FetchDescriptor<BudgetTag>()) { ctx.delete(t) }
        try ctx.save()

        let snapshot = StoreSnapshot(storeURL: FileManager.default.temporaryDirectory.appending(path: "absent-\(UUID().uuidString)/Budget.store"))
        try BackupService.importBackup(data, password: password, context: ctx, snapshot: snapshot)
        let after = try BackupMapper.makePayload(from: ctx, appBuild: "1", now: fixedNow)
        #expect(after == before)
    }

    @Test func importReplacesExistingData() throws {
        let (c1, source) = try makeBackupStack()
        let (c2, target) = try makeBackupStack()
        defer { withExtendedLifetime((c1, c2)) {} }
        let kept = BudgetTransaction(amountMinor: 1234)
        source.insert(kept)
        try source.save()
        let data = try BackupService.exportBackup(context: source, password: password, appBuild: "1", now: fixedNow, iterations: testIterations)

        try populateSample(target)
        #expect(try count(BudgetTransaction.self, target) == 2)
        let snapshot = StoreSnapshot(storeURL: FileManager.default.temporaryDirectory.appending(path: "absent-\(UUID().uuidString)/Budget.store"))
        let summary = try BackupService.importBackup(data, password: password, context: target, snapshot: snapshot)

        #expect(summary.transactions == 1 && summary.total == 1)
        let txs = try target.fetch(FetchDescriptor<BudgetTransaction>())
        #expect(txs.count == 1 && txs.first?.id == kept.id && txs.first?.amountMinor == 1234)
        #expect(try count(BudgetCategory.self, target) == 0)
        #expect(try count(BudgetMerchant.self, target) == 0)
        #expect(try count(BudgetTag.self, target) == 0)
        #expect(try count(BudgetTransactionSplit.self, target) == 0)
        #expect(try count(BudgetReceipt.self, target) == 0)
        #expect(try count(BudgetReceiptItem.self, target) == 0)
        #expect(try count(BudgetProduct.self, target) == 0)
        #expect(try count(BudgetPricePoint.self, target) == 0)
        #expect(try count(BudgetLimit.self, target) == 0)
        #expect(try count(BudgetRecurringRule.self, target) == 0)
        #expect(try count(StoredCategorizationRule.self, target) == 0)
    }

    // MARK: - Erori: store-ul țintă rămâne neatins

    @Test func wrongPasswordAndCorruptionLeaveTargetUntouched() throws {
        let (c1, source) = try makeBackupStack()
        let (c2, target) = try makeBackupStack()
        defer { withExtendedLifetime((c1, c2)) {} }
        try populateSample(source)
        try populateSample(target)
        let data = try BackupService.exportBackup(context: source, password: password, appBuild: "1", now: fixedNow, iterations: testIterations)
        let before = try BackupMapper.makePayload(from: target, appBuild: "1", now: fixedNow)
        let snapshot = StoreSnapshot(storeURL: FileManager.default.temporaryDirectory.appending(path: "absent-\(UUID().uuidString)/Budget.store"))

        let wrong = capturedError { _ = try BackupService.importBackup(data, password: "greșită", context: target, snapshot: snapshot) }
        #expect((wrong as? BackupError) == .wrongPasswordOrCorrupted)

        var altered = data
        altered[altered.count - 3] ^= 0x42
        let corrupted = capturedError { _ = try BackupService.importBackup(altered, password: password, context: target, snapshot: snapshot) }
        #expect((corrupted as? BackupError) == .wrongPasswordOrCorrupted)

        let truncated = Data(data.prefix(data.count / 2))
        let cut = capturedError { _ = try BackupService.importBackup(truncated, password: password, context: target, snapshot: snapshot) }
        #expect(cut is BackupError)

        let after = try BackupMapper.makePayload(from: target, appBuild: "1", now: fixedNow)
        #expect(after == before)
    }

    @Test func invalidPayloadDeletesNothing() throws {
        let (container, target) = try makeBackupStack()
        defer { withExtendedLifetime(container) {} }
        try populateSample(target)
        let before = try BackupMapper.makePayload(from: target, appBuild: "1", now: fixedNow)
        let snapshot = StoreSnapshot(storeURL: FileManager.default.temporaryDirectory.appending(path: "absent-\(UUID().uuidString)/Budget.store"))

        // Referință lipsă: tranzacție cu categoria inexistentă.
        let missing = UUID()
        let bad = BackupPayload(createdAt: fixedNow, appBuild: "1", transactions: [
            TransactionRecord(id: UUID(), amountMinor: 1, currency: "RON", amountBaseMinor: 1, date: fixedNow, note: nil,
                              sourceRaw: "manual", statusRaw: "confirmed", rawMerchant: nil, cardLabel: nil,
                              createdAt: fixedNow, updatedAt: fixedNow, merchantID: nil, categoryID: missing, tagIDs: []),
        ])
        let sealedBad = try BackupCrypto.seal(try BackupPayload.makeEncoder().encode(bad), password: password, iterations: testIterations)
        let error = capturedError { _ = try BackupService.importBackup(sealedBad, password: password, context: target, snapshot: snapshot) }
        if case .missingReference(_, _, _, let id)? = error as? BackupValidationError {
            #expect(id == missing)
        } else {
            Issue.record("Se aștepta BackupValidationError.missingReference, am primit \(String(describing: error))")
        }

        // Versiune de format necunoscută.
        var future = BackupPayload(createdAt: fixedNow, appBuild: "1")
        future.formatVersion = BackupPayload.currentFormatVersion + 1
        let sealedFuture = try BackupCrypto.seal(try BackupPayload.makeEncoder().encode(future), password: password, iterations: testIterations)
        let futureError = capturedError { _ = try BackupService.importBackup(sealedFuture, password: password, context: target, snapshot: snapshot) }
        #expect((futureError as? BackupValidationError) == .unsupportedFormatVersion(BackupPayload.currentFormatVersion + 1))

        // Decriptare reușită, dar conținut care nu e JSON de payload.
        let sealedJunk = try BackupCrypto.seal(Data("nu e json".utf8), password: password, iterations: testIterations)
        let junkError = capturedError { _ = try BackupService.importBackup(sealedJunk, password: password, context: target, snapshot: snapshot) }
        #expect((junkError as? BackupError) == .invalidPayload)

        let after = try BackupMapper.makePayload(from: target, appBuild: "1", now: fixedNow)
        #expect(after == before)
    }

    @Test func duplicateReceiptForSameTransactionIsRejectedBeforeAnyChange() throws {
        let (container, target) = try makeBackupStack()
        defer { withExtendedLifetime(container) {} }
        try populateSample(target)
        let before = try BackupMapper.makePayload(from: target, appBuild: "1", now: fixedNow)
        let txID = UUID()
        let tx = TransactionRecord(id: txID, amountMinor: 1, currency: "RON", amountBaseMinor: 1, date: fixedNow, note: nil,
                                   sourceRaw: "manual", statusRaw: "confirmed", rawMerchant: nil, cardLabel: nil,
                                   createdAt: fixedNow, updatedAt: fixedNow, merchantID: nil, categoryID: nil, tagIDs: [])
        let payload = BackupPayload(createdAt: fixedNow, appBuild: "1", transactions: [tx], receipts: [
            ReceiptRecord(id: UUID(), imageFileName: nil, ocrText: "a", scannedAt: fixedNow, transactionID: txID),
            ReceiptRecord(id: UUID(), imageFileName: nil, ocrText: "b", scannedAt: fixedNow, transactionID: txID),
        ])
        let error = capturedError { try BackupMapper.restore(payload, into: target) }
        #expect((error as? BackupError) == .inconsistentPayload)
        let after = try BackupMapper.makePayload(from: target, appBuild: "1", now: fixedNow)
        #expect(after == before)
    }

    // MARK: - Snapshot pre-import

    @Test func preImportSnapshotIsCreatedOnDiskBeforeReplacing() throws {
        try withTempDirectory { (dir: URL) throws in
            let url = StoreLocator.storeURL(in: dir)
            let container = try PersistenceController.makeContainer(url: url)
            defer { withExtendedLifetime(container) {} }
            let ctx = ModelContext(container)
            ctx.insert(BudgetTransaction(amountMinor: 111))
            try ctx.save()

            let (c2, source) = try makeBackupStack()
            defer { withExtendedLifetime(c2) {} }
            try populateSample(source)
            let data = try BackupService.exportBackup(context: source, password: password, appBuild: "1", now: fixedNow, iterations: testIterations)

            let snapshot = StoreSnapshot(storeURL: url, appBuild: "t")
            // Parolă greșită ⇒ niciun snapshot (eșecul vine înaintea oricărei acțiuni).
            let wrong = capturedError { _ = try BackupService.importBackup(data, password: "greșită", context: ctx, snapshot: snapshot) }
            #expect(wrong is BackupError)
            #expect(snapshot.snapshots().isEmpty)

            try BackupService.importBackup(data, password: password, context: ctx, snapshot: snapshot)
            let snapshots = snapshot.snapshots()
            #expect(snapshots.count == 1)
            let info = try #require(snapshots.first)
            #expect(info.name.hasSuffix("-vpre_import"))
            #expect(FileManager.default.fileExists(atPath: info.url.appending(path: "Budget.store").path))

            // Store-ul live conține datele din backup…
            #expect(try count(BudgetTransaction.self, ctx) == 2)
            // …iar snapshot-ul pe cele de dinainte de import.
            let copyDir = dir.appending(path: "snapshot-copy", directoryHint: .isDirectory)
            try FileManager.default.copyItem(at: info.url, to: copyDir)
            let oldContainer = try PersistenceController.makeContainer(url: StoreLocator.storeURL(in: copyDir))
            defer { withExtendedLifetime(oldContainer) {} }
            let old = try ModelContext(oldContainer).fetch(FetchDescriptor<BudgetTransaction>())
            #expect(old.count == 1 && old.first?.amountMinor == 111)
        }
    }

    @Test func forceSnapshotSkipsMissingStoreAndSanitizesLabel() throws {
        try withTempDirectory { (dir: URL) throws in
            let url = StoreLocator.storeURL(in: dir)
            let snapshot = StoreSnapshot(storeURL: url)
            #expect(try snapshot.forceSnapshot(label: "pre-import") == nil)
            try Data("store".utf8).write(to: url)
            let info = try #require(try snapshot.forceSnapshot(label: "pre-import"))
            #expect(info.version == "pre_import")
        }
    }

    // MARK: - Nume fișier

    @Test func suggestedFileNameFormat() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 10, minute: 15)))
        #expect(BackupService.suggestedFileName(now: date, timeZone: TimeZone(identifier: "UTC")!) == "Buget-2026-11-28-1015.budgetbackup")
    }
}
