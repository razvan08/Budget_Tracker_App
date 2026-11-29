import Foundation

/// Utilitare pentru aliasurile unui comerciant.
public enum MerchantAliases {
    /// Lungimea maximă a numelui unui comerciant.
    static let maxNameLength = 60

    /// Unește aliasurile existente cu cele noi: scoate golurile, duplicatele (după `MerchantNormalizer.normalize`)
    /// și pe cele egale cu numele canonic normalizat. Păstrează prima apariție, ordine stabilă.
    public static func merged(canonical: String, existing: [String], adding: [String]) -> [String] {
        var seen: Set<String> = [MerchantNormalizer.normalize(canonical)]
        var result: [String] = []
        for raw in existing + adding {
            let alias = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = MerchantNormalizer.normalize(alias)
            guard !alias.isEmpty, !key.isEmpty, seen.insert(key).inserted else { continue }
            result.append(alias)
        }
        return result
    }

    /// Nume valid: negol după trim și cel mult 60 de caractere.
    public static func validateName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= maxNameLength
    }
}
