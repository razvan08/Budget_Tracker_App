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

/// Rulează `operation` cu o limită soft de timp; la depășire întoarce `nil`.
func withSoftTimeout<T: Sendable>(
    seconds: Double, _ operation: @escaping @Sendable () async -> T?
) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { await operation() }
        group.addTask {
            try? await Task.sleep(for: .seconds(seconds))
            return nil
        }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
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
        guard !name.isEmpty, !catalog.isEmpty else { return nil }
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let instructions = Self.instructions(catalog: catalog)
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
              let entry = CategoryCatalog.match(name: pick.categoryName, in: catalog) else { return nil }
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
