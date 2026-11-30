import BudgetCore
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Insight transformat în text pentru UI.
struct NarratedInsight: Identifiable, Sendable, Equatable {
    enum Tone: Sendable, Equatable { case positive, neutral, warning }
    /// = `Insight.id`.
    let id: String
    /// SF Symbol.
    let symbol: String
    /// Scurt, ex. „Mâncare +35%”.
    let title: String
    /// O frază în română.
    let text: String
    let tone: Tone
}

protocol InsightNarrating: Sendable {
    func narrate(_ insights: [Insight], categoryNames: [UUID: String]) async -> [NarratedInsight]
}

/// Șabloane deterministe (fallback și bază pentru varianta cu model).
struct TemplateInsightNarrator: InsightNarrating {
    func narrate(_ insights: [Insight], categoryNames: [UUID: String]) async -> [NarratedInsight] {
        insights.map { Self.narrate($0, categoryNames: categoryNames) }
    }

    static func narrate(_ insight: Insight, categoryNames: [UUID: String]) -> NarratedInsight {
        func category(_ id: UUID?) -> String {
            id.flatMap { categoryNames[$0] } ?? String(localized: "Fără categorie")
        }
        func money(_ m: Money) -> String { MoneyFormatter.format(m) }
        func make(_ symbol: String, _ title: String, _ text: String, _ tone: NarratedInsight.Tone) -> NarratedInsight {
            NarratedInsight(id: insight.id, symbol: symbol, title: title, text: text, tone: tone)
        }

        switch insight.kind {
        case let .categoryIncrease(id, current, previous, percent):
            let name = category(id)
            return make("arrow.up.right", "\(name) +\(percent)%",
                String(localized: "Ai cheltuit \(money(current)) pe \(name), față de \(money(previous)) luna trecută (+\(percent)%)."),
                .warning)
        case let .categoryDecrease(id, current, previous, percent):
            let name = category(id)
            return make("arrow.down.right", "\(name) -\(percent)%",
                String(localized: "Ai cheltuit \(money(current)) pe \(name), față de \(money(previous)) luna trecută (-\(percent)%)."),
                .positive)
        case let .projectedOverBudget(projected, limit):
            return make("exclamationmark.triangle", String(localized: "Peste buget"),
                String(localized: "La ritmul actual ajungi la \(money(projected)) luna aceasta, peste bugetul de \(money(limit))."),
                .warning)
        case let .projectedUnderBudget(projected, limit):
            return make("checkmark.seal", String(localized: "În buget"),
                String(localized: "La ritmul actual ajungi la \(money(projected)) luna aceasta, sub bugetul de \(money(limit))."),
                .positive)
        case let .topMerchant(_, name, total, count):
            let merchant = name ?? String(localized: "Un comerciant")
            return make("storefront", merchant,
                String(localized: "\(merchant) e comerciantul principal al lunii: \(money(total)) în \(count) tranzacții."),
                .neutral)
        case let .biggestExpense(amount, _, categoryID, merchantName):
            let title = String(localized: "Cea mai mare cheltuială")
            let text: String
            if let merchantName, !merchantName.isEmpty {
                text = String(localized: "Cea mai mare cheltuială a lunii: \(money(amount)) la \(merchantName).")
            } else if categoryID != nil {
                text = String(localized: "Cea mai mare cheltuială a lunii: \(money(amount)) la \(category(categoryID)).")
            } else {
                text = String(localized: "Cea mai mare cheltuială a lunii: \(money(amount)).")
            }
            return make("creditcard", title, text, .neutral)
        case let .weekendShare(percent):
            return make("calendar", String(localized: "Weekend \(percent)%"),
                String(localized: "\(percent)% din cheltuielile lunii sunt făcute în weekend."), .neutral)
        case let .totalChange(current, previous, percent):
            if current >= previous {
                return make("arrow.up.right", String(localized: "Total +\(percent)%"),
                    String(localized: "Ai cheltuit \(money(current)) luna aceasta, față de \(money(previous)) luna trecută (+\(percent)%)."),
                    .warning)
            }
            return make("arrow.down.right", String(localized: "Total -\(percent)%"),
                String(localized: "Ai cheltuit \(money(current)) luna aceasta, față de \(money(previous)) luna trecută (-\(percent)%)."),
                .positive)
        }
    }
}

/// Validarea textului rescris de model (pură, testabilă).
enum InsightTextValidator {
    static let maxLength = 300

    /// Numere de forma `1.234,56`, `35`, `7`: cifre cu separatori interni.
    static func numberTokens(in text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        let chars = Array(text)
        for (i, ch) in chars.enumerated() {
            if ch.isASCII, ch.isNumber {
                current.append(ch)
            } else if (ch == "." || ch == ","), !current.isEmpty,
                      i + 1 < chars.count, chars[i + 1].isASCII, chars[i + 1].isNumber {
                current.append(ch)
            } else if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    /// Acceptă dacă textul rescris e nevid, rezonabil de scurt și conține exact numerele din șablon (fără altele noi).
    static func accepts(rewritten: String, template: String) -> Bool {
        let trimmed = rewritten.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxLength else { return false }
        // Exact aceleași numere: toate cele din șablon și niciunul inventat de model.
        return Set(numberTokens(in: trimmed)) == Set(numberTokens(in: template))
    }
}

#if canImport(FoundationModels)
@Generable
struct RewrittenInsights {
    @Guide(description: "One rewritten Romanian sentence per input sentence, in the same order and count")
    var texts: [String]
}

/// Rescrie doar `text` cu modelul on-device; titlu, simbol și ton rămân din șablon.
struct FoundationModelInsightNarrator: InsightNarrating {
    static let maxInsights = 5
    static let timeoutSeconds = 4.0

    private let template = TemplateInsightNarrator()

    func narrate(_ insights: [Insight], categoryNames: [UUID: String]) async -> [NarratedInsight] {
        let base = await template.narrate(insights, categoryNames: categoryNames)
        let count = min(base.count, Self.maxInsights)
        guard count > 0, case .available = SystemLanguageModel.default.availability else { return base }

        let instructions = """
            You rewrite short Romanian sentences about personal spending so they sound natural and friendly.
            Rewrite each numbered sentence in Romanian, at most 20 words. \
            Never change, round, drop or add any number, percentage or amount; copy them exactly.
            Return exactly one rewritten sentence per input, in the same order.
            """
        let prompt = base.prefix(count).enumerated().map { "\($0.offset + 1). \($0.element.text)" }.joined(separator: "\n")
        let rewritten: [String]? = await withSoftTimeout(seconds: Self.timeoutSeconds) {
            do {
                let session = LanguageModelSession(instructions: instructions)
                return try await session.respond(to: prompt, generating: RewrittenInsights.self).content.texts
            } catch {
                return nil
            }
        }
        guard let rewritten, rewritten.count == count else { return base }
        return base.enumerated().map { index, item in
            guard index < count, InsightTextValidator.accepts(rewritten: rewritten[index], template: item.text) else { return item }
            return NarratedInsight(
                id: item.id, symbol: item.symbol, title: item.title,
                text: rewritten[index].trimmingCharacters(in: .whitespacesAndNewlines), tone: item.tone)
        }
    }
}
#endif

enum InsightNarratorFactory {
    /// Model on-device dacă e disponibil acum, altfel șabloane.
    static func make() -> any InsightNarrating {
        #if canImport(FoundationModels)
        if case .available = SystemLanguageModel.default.availability { return FoundationModelInsightNarrator() }
        #endif
        return TemplateInsightNarrator()
    }
}
