import BudgetCore
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Sursă de sugestii de categorie pentru un comerciant. Totul rulează local.
protocol CategorySuggesting: Sendable {
    /// `nil` = nicio sugestie sigură. Nu aruncă: orice eroare internă devine `nil`.
    func suggest(merchant: String, catalog: [CategoryCatalog.Entry]) async -> CategorySuggestion?
}

/// Fallback fără Apple Intelligence: dicționarul din BudgetCore, dar doar pentru categorii încă existente.
struct HeuristicCategorizer: CategorySuggesting {
    func suggest(merchant: String, catalog: [CategoryCatalog.Entry]) async -> CategorySuggestion? {
        guard let suggestion = MerchantCategoryHeuristics.suggest(merchant: merchant, amount: nil),
              catalog.contains(where: { $0.id == suggestion.categoryID }) else { return nil }
        return suggestion
    }
}

/// Alege sursa: euristică brand (≥ 0,9) → model on-device (dacă există) → euristică generică.
struct AICategorizer: CategorySuggesting {
    let heuristic: any CategorySuggesting
    /// `nil` când Foundation Models lipsește (dispozitiv, limbă, dezactivat).
    let model: (any CategorySuggesting)?

    init(heuristic: any CategorySuggesting = HeuristicCategorizer(), model: (any CategorySuggesting)?) {
        self.heuristic = heuristic
        self.model = model
    }

    /// Verifică disponibilitatea modelului la momentul apelului.
    static func makeDefault() -> AICategorizer {
        AICategorizer(model: FoundationModelCategorizer.makeIfAvailable())
    }

    func suggest(merchant: String, catalog: [CategoryCatalog.Entry]) async -> CategorySuggestion? {
        let fromHeuristic = await heuristic.suggest(merchant: merchant, catalog: catalog)
        if let h = fromHeuristic, h.confidence >= MerchantCategoryHeuristics.brandConfidence { return h }
        if let model, let m = await model.suggest(merchant: merchant, catalog: catalog) { return m }
        return fromHeuristic
    }
}

/// Rezolvă o continuare o singură dată (primul dintre rezultat / timer) și anulează task-urile asociate.
private final class TimeoutGate<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T?, Never>?
    private var done = false
    private var tasks: [Task<Void, Never>] = []

    func install(_ c: CheckedContinuation<T?, Never>) { lock.withLock { continuation = c } }

    func track(_ t: Task<Void, Never>) {
        let cancelNow = lock.withLock { () -> Bool in
            if !done { tasks.append(t) }
            return done
        }
        if cancelNow { t.cancel() }
    }

    func resolve(_ value: T?) {
        let (c, pending) = lock.withLock { () -> (CheckedContinuation<T?, Never>?, [Task<Void, Never>]) in
            guard !done else { return (nil, []) }
            done = true
            defer { continuation = nil; tasks = [] }
            return (continuation, tasks)
        }
        pending.forEach { $0.cancel() }
        c?.resume(returning: value)
    }
}

/// Rulează `operation` cu o limită de timp reală: la depășire întoarce `nil` chiar dacă `operation`
/// ignoră anularea (task-ul e anulat, dar nu așteptat).
func withSoftTimeout<T: Sendable>(
    seconds: Double, _ operation: @escaping @Sendable () async -> T?
) async -> T? {
    let gate = TimeoutGate<T>()
    return await withCheckedContinuation { (c: CheckedContinuation<T?, Never>) in
        gate.install(c)
        gate.track(Task {
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            gate.resolve(nil)
        })
        gate.track(Task { gate.resolve(await operation()) })
    }
}

/// Alege categoria din răspunsul modelului: doar frunze, nume neambiguu.
enum CategoryPickResolver {
    /// Categoriile frunză (fără copii) — singurele oferite modelului.
    static func leaves(_ catalog: [CategoryCatalog.Entry]) -> [CategoryCatalog.Entry] {
        let parents = catalog.compactMap(\.parentName)
        return catalog.filter { entry in CategoryCatalog.match(name: entry.name, in: parents.map { .init(id: UUID(), name: $0) }) == nil }
    }

    /// `nil` dacă numele nu există printre frunze sau apare de mai multe ori (case/diacritic-insensitive).
    static func resolve(name: String, in catalog: [CategoryCatalog.Entry]) -> CategoryCatalog.Entry? {
        let hits = leaves(catalog).filter { CategoryCatalog.match(name: name, in: [$0]) != nil }
        return hits.count == 1 ? hits[0] : nil
    }
}

#if canImport(FoundationModels)
/// Răspunsul structurat cerut modelului.
@Generable
struct CategoryPick {
    @Guide(description: "Exactly one category name copied verbatim from the allowed list, without the group part")
    var categoryName: String
    @Guide(description: "Confidence from 0 to 100")
    var confidence: Int
}

/// Categorisire cu modelul on-device (Foundation Models). În prompt intră doar numele comerciantului.
struct FoundationModelCategorizer: CategorySuggesting {
    static let minConfidence = 60
    static let timeoutSeconds = 8.0

    /// `nil` dacă modelul nu e disponibil pe acest dispozitiv.
    static func makeIfAvailable() -> FoundationModelCategorizer? {
        if case .available = SystemLanguageModel.default.availability { return FoundationModelCategorizer() }
        return nil
    }

    func suggest(merchant: String, catalog: [CategoryCatalog.Entry]) async -> CategorySuggestion? {
        let name = String(merchant.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        let allowed = CategoryPickResolver.leaves(catalog)
        guard !name.isEmpty, !allowed.isEmpty else { return nil }
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let instructions = Self.instructions(catalog: allowed)
        let prompt = "Merchant: \(name)"
        let pick: CategoryPick? = await withSoftTimeout(seconds: Self.timeoutSeconds) {
            do {
                // Sesiune nouă per comerciant: contextul modelului e mic.
                let session = LanguageModelSession(instructions: instructions)
                return try await session.respond(to: prompt, generating: CategoryPick.self).content
            } catch {
                return nil
            }
        }
        guard let pick, pick.confidence >= Self.minConfidence,
              let entry = CategoryPickResolver.resolve(name: pick.categoryName, in: catalog) else { return nil }
        return CategorySuggestion(
            categoryID: entry.id, confidence: Double(min(pick.confidence, 100)) / 100, source: .model)
    }

    static func instructions(catalog: [CategoryCatalog.Entry]) -> String {
        let lines = catalog.map { entry in
            entry.parentName.map { "- \(entry.name) (group: \($0))" } ?? "- \(entry.name)"
        }
        return """
            You classify a merchant name from a Romanian bank or card payment into one spending category.
            Reply with exactly one category name copied verbatim from the allowed list, \
            and a confidence from 0 to 100. If the merchant is unclear, use a low confidence.
            Allowed categories:
            \(lines.joined(separator: "\n"))
            """
    }
}
#else
/// Fără FoundationModels în SDK: nu există model.
enum FoundationModelCategorizer {
    static func makeIfAvailable() -> (any CategorySuggesting)? { nil }
}
#endif
