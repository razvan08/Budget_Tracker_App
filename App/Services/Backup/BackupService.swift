import BudgetCore
import Foundation
import SwiftData

/// Numărul de entități dintr-un backup (afișat după import).
struct BackupSummary: Equatable, Sendable {
    var categories = 0, merchants = 0, transactions = 0, splits = 0, receipts = 0, receiptItems = 0
    var products = 0, pricePoints = 0, budgets = 0, recurringRules = 0, tags = 0, rules = 0

    var total: Int {
        categories + merchants + transactions + splits + receipts + receiptItems
            + products + pricePoints + budgets + recurringRules + tags + rules
    }

    init() {}

    init(_ payload: BackupPayload) {
        categories = payload.categories.count; merchants = payload.merchants.count
        transactions = payload.transactions.count; splits = payload.splits.count
        receipts = payload.receipts.count; receiptItems = payload.receiptItems.count
        products = payload.products.count; pricePoints = payload.pricePoints.count
        budgets = payload.budgets.count; recurringRules = payload.recurringRules.count
        tags = payload.tags.count; rules = payload.rules.count
    }
}

/// Export / import de backup criptat. Lucrează doar cu `Data` în memorie: scrierea/citirea fișierului e a UI-ului
/// (`fileExporter` / `fileImporter`).
enum BackupService {
    static let fileExtension = "budgetbackup"
    static let preImportSnapshotLabel = "pre-import"

    /// `Buget-<yyyy-MM-dd-HHmm>.budgetbackup`
    static func suggestedFileName(now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return "Buget-\(formatter.string(from: now)).\(fileExtension)"
    }

    /// Pasul 1 (rapid, pe actorul contextului): modele → payload → JSON determinist (necriptat, doar în memorie).
    static func makePayloadJSON(context: ModelContext, appBuild: String = StoreSnapshot.currentAppBuild,
                                now: Date = Date()) throws -> Data {
        let payload = try BackupMapper.makePayload(from: context, appBuild: appBuild, now: now)
        return try BackupPayload.makeEncoder().encode(payload)
    }

    /// payload → JSON determinist → AES-GCM. `iterations` injectabil doar pentru teste.
    /// Apelanții care nu vor să blocheze main actor folosesc `makePayloadJSON` + `BackupCrypto.seal` în `Task.detached`.
    static func exportBackup(context: ModelContext, password: String,
                             appBuild: String = StoreSnapshot.currentAppBuild, now: Date = Date(),
                             iterations: UInt32 = BackupEnvelope.defaultIterations) throws -> Data {
        guard !password.isEmpty else { throw BackupError.emptyPassword }
        let json = try makePayloadJSON(context: context, appBuild: appBuild, now: now)
        return try BackupCrypto.seal(json, password: password, iterations: iterations)
    }

    /// Ordinea e parte din contract (nimic nu se șterge înainte de pașii 1–3):
    /// 1. decriptare (parolă greșită/fișier alterat ⇒ eroare, store neatins, fără snapshot);
    /// 2. decodare JSON; 3. `validate()`;
    /// 4. salvarea modificărilor nesalvate + snapshot forțat „pre-import” (eșec ⇒ aruncă, nu se șterge nimic;
    ///    store inexistent pe disc, ex. in-memory ⇒ se omite);
    /// 5. restaurare = înlocuire completă într-o singură salvare (rollback la eroare).
    @discardableResult
    static func importBackup(_ data: Data, password: String, context: ModelContext,
                             snapshot: StoreSnapshot) throws -> BackupSummary {
        let json = try BackupCrypto.open(data, password: password)
        let payload: BackupPayload
        do { payload = try BackupPayload.makeDecoder().decode(BackupPayload.self, from: json) }
        catch { throw BackupError.invalidPayload }
        try payload.validate()

        if context.hasChanges { try context.save() }
        try snapshot.forceSnapshot(label: preImportSnapshotLabel)

        try BackupMapper.restore(payload, into: context)
        return BackupSummary(payload)
    }
}
