import Foundation

/// Nod de categorie (proiecție pură, fără SwiftData) pentru validare și ordonare.
public struct CategoryNode: Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var parentID: UUID?
    public var sortOrder: Int

    public init(id: UUID, name: String, parentID: UUID?, sortOrder: Int) {
        self.id = id
        self.name = name
        self.parentID = parentID
        self.sortOrder = sortOrder
    }
}

/// Motivele pentru care o categorie nu poate fi salvată.
public enum CategoryValidationError: Error, Sendable, Equatable {
    case emptyName
    case nameTooLong
    case duplicateName
    case parentNotFound
    case parentIsChild
    case selfParent
    case wouldOrphanChildrenDepth
}

/// Reguli pentru ierarhia de categorii (maxim 2 niveluri: rădăcină + copii).
public enum CategoryHierarchy {
    /// Lungimea maximă a numelui (după trim).
    public static let maxNameLength = 40

    /// Validează crearea/editarea unei categorii. `editing` = id-ul categoriei editate (nil la creare).
    /// Numele duplicat se caută doar printre frați (același `parentID`), insensibil la majuscule/diacritice.
    public static func validate(
        name: String, parentID: UUID?, editing id: UUID?, in nodes: [CategoryNode]
    ) -> CategoryValidationError? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .emptyName }
        if trimmed.count > maxNameLength { return .nameTooLong }

        if let parentID {
            if let id, parentID == id { return .selfParent }
            guard let parent = nodes.first(where: { $0.id == parentID }) else { return .parentNotFound }
            if parent.parentID != nil { return .parentIsChild }
            if let id, nodes.contains(where: { $0.parentID == id }) { return .wouldOrphanChildrenDepth }
        }

        let key = nameKey(trimmed)
        let clash = nodes.contains { $0.id != id && $0.parentID == parentID && nameKey($0.name) == key }
        return clash ? .duplicateName : nil
    }

    /// Listă plată în ordine de afișare: rădăcini după (sortOrder, nume), fiecare urmată de copiii ei.
    /// Copiii cu părinte inexistent (sau cu părinte copil) apar ca rădăcini. Determinist.
    public static func ordered(_ nodes: [CategoryNode]) -> [(node: CategoryNode, depth: Int)] {
        let ids = Set(nodes.map(\.id))
        let rootIDs = Set(nodes.filter { $0.parentID == nil || !ids.contains($0.parentID!) }.map(\.id))
        let roots = nodes.filter { rootIDs.contains($0.id) }.sorted(by: areInIncreasingOrder)
        var childrenByParent: [UUID: [CategoryNode]] = [:]
        for node in nodes where !rootIDs.contains(node.id) {
            childrenByParent[node.parentID!, default: []].append(node)
        }
        var result: [(node: CategoryNode, depth: Int)] = []
        for root in roots {
            result.append((root, 0))
            for child in (childrenByParent[root.id] ?? []).sorted(by: areInIncreasingOrder) {
                result.append((child, 1))
            }
        }
        // Noduri cu părinte copil (date inconsistente): le afișăm la final ca rădăcini, deterministic.
        let shown = Set(result.map(\.node.id))
        for node in nodes.filter({ !shown.contains($0.id) }).sorted(by: areInIncreasingOrder) {
            result.append((node, 0))
        }
        return result
    }

    /// Categoriile în care se pot muta tranzacțiile la ștergere: toate, fără cea ștearsă.
    /// Copiii categoriei șterse rămân ținte valide (la ștergere devin rădăcini și își păstrează
    /// tranzacțiile); ordinea simulează promovarea lor, deci apar ca rădăcini (depth 0).
    public static func reassignmentTargets(deleting id: UUID, in nodes: [CategoryNode]) -> [CategoryNode] {
        let promoted = nodes.map { node -> CategoryNode in
            var copy = node
            if copy.parentID == id { copy.parentID = nil }
            return copy
        }
        return ordered(promoted).map(\.node).filter { $0.id != id }
    }

    private static func areInIncreasingOrder(_ a: CategoryNode, _ b: CategoryNode) -> Bool {
        if a.sortOrder != b.sortOrder { return a.sortOrder < b.sortOrder }
        let ka = nameKey(a.name), kb = nameKey(b.name)
        if ka != kb { return ka < kb }
        if a.name != b.name { return a.name < b.name }
        return a.id.uuidString < b.id.uuidString
    }

    /// Cheie de comparare: trim, lowercase, fără diacritice, spații colapsate.
    static func nameKey(_ raw: String) -> String {
        var text = raw.lowercased()
        for (from, to) in [("ă", "a"), ("â", "a"), ("î", "i"), ("ș", "s"), ("ş", "s"), ("ț", "t"), ("ţ", "t")] {
            text = text.replacingOccurrences(of: from, with: to)
        }
        text = text.folding(options: .diacriticInsensitive, locale: nil)
        return text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
