import Foundation

/// Index pur pentru potrivirea titlurilor de pe bon cu produsele existente (ADR-0004).
///
/// Potrivirea are două etape: (1) cheia proprie a fiecărui produs (`ProductNormalizer.normalize(titlu).key`,
/// cu `titlu = canonicalName + " " + variant`), (2) doar dacă (1) nu găsește nimic, cheile aliasurilor.
/// Cheile se calculează la construcția indexului (nu se persistă; vezi `ProductNormalizer.keyVersion`).
/// La chei duplicate (ex. moștenite din V1) câștigă `id`-ul cu cel mai mic `String(describing:)`
/// (pentru `UUID` = `uuidString`), deci rezultatul nu depinde de ordinea intrărilor.
public struct ProductAliasIndex<ID: Hashable & Sendable & CustomStringConvertible>: Sendable {
    /// Un produs așa cum îl vede indexul.
    public struct Entry: Sendable {
        public var id: ID
        public var canonicalName: String
        public var variant: String?
        /// Titluri normalizate anterioare („canonical variant”), NU chei împăturite.
        public var aliases: [String]

        public init(id: ID, canonicalName: String, variant: String? = nil, aliases: [String] = []) {
            self.id = id
            self.canonicalName = canonicalName
            self.variant = variant
            self.aliases = aliases
        }

        /// Titlul produsului: „canonicalName variant” (fără variantă: doar numele).
        public var title: String { ProductAliasIndex.title(canonicalName: canonicalName, variant: variant) }

        /// Cheia proprie (din titlu).
        public var key: String { ProductAliasIndex.key(forTitle: title) }
    }

    private var ownKeys: [String: ID] = [:]
    private var aliasKeys: [String: ID] = [:]

    /// Construiește indexul. Cheile goale (titluri fără conținut) sunt ignorate.
    public init(_ entries: [Entry]) {
        for entry in entries {
            Self.insert(&ownKeys, key: entry.key, id: entry.id)
        }
        for entry in entries {
            for alias in entry.aliases {
                Self.insert(&aliasKeys, key: Self.key(forTitle: alias), id: entry.id)
            }
        }
    }

    /// Adaugă un produs creat între timp (același bon).
    public mutating func add(_ entry: Entry) {
        Self.insert(&ownKeys, key: entry.key, id: entry.id)
        for alias in entry.aliases {
            Self.insert(&aliasKeys, key: Self.key(forTitle: alias), id: entry.id)
        }
    }

    /// Titlul unei linii de bon → id produs (cheie proprie, apoi alias); `nil` = produs nou.
    public func resolve(rawName: String) -> ID? {
        let key = Self.key(forTitle: rawName)
        return key.isEmpty ? nil : owner(ofKey: key)
    }

    /// Proprietarul unei chei: cheia proprie are prioritate față de aliasuri. Pentru detectarea coliziunilor.
    public func owner(ofKey key: String) -> ID? {
        guard !key.isEmpty else { return nil }
        return ownKeys[key] ?? aliasKeys[key]
    }

    // MARK: - Helperi

    /// Titlul de produs: „canonicalName variant”.
    public static func title(canonicalName: String, variant: String?) -> String {
        guard let variant, !variant.trimmingCharacters(in: .whitespaces).isEmpty else { return canonicalName }
        return canonicalName + " " + variant
    }

    /// Cheia unui titlu (funcția de cheie existentă a `ProductNormalizer`).
    /// Titlurile fără nicio literă/cifră (gol, „***”) întorc `""` și sunt ignorate de index
    /// (altfel normalizatorul le-ar mapa pe „Produs”).
    public static func key(forTitle title: String) -> String {
        guard title.contains(where: { $0.isLetter || $0.isNumber }) else { return "" }
        return ProductNormalizer.normalize(title).key
    }

    /// Aliasurile țintei după unire: aliasurile ei + titlul fiecărei surse + aliasurile surselor,
    /// deduplicate după cheie (prima apariție), fără cheia proprie a țintei, sortate stabil (cheie, apoi text).
    public static func mergedAliases(target: Entry, sources: [Entry]) -> [String] {
        var candidates = target.aliases
        for source in sources {
            candidates.append(source.title)
            candidates.append(contentsOf: source.aliases)
        }
        return cleaned(candidates, excludingKey: target.key)
    }

    /// Aliasurile după redenumire: aliasurile vechi + titlul vechi, fără cheia noului nume
    /// (deci titlul vechi devine alias doar dacă cheia lui diferă), deduplicate și sortate.
    public static func renamedAliases(old: Entry, newCanonical: String, newVariant: String?) -> [String] {
        let newKey = key(forTitle: title(canonicalName: newCanonical, variant: newVariant))
        return cleaned(old.aliases + [old.title], excludingKey: newKey)
    }

    private static func cleaned(_ candidates: [String], excludingKey: String) -> [String] {
        var seen: Set<String> = [excludingKey]
        var result: [(key: String, text: String)] = []
        for text in candidates {
            let key = key(forTitle: text)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            result.append((key, text))
        }
        result.sort { $0.key != $1.key ? $0.key < $1.key : $0.text < $1.text }
        return result.map(\.text)
    }

    private static func insert(_ dict: inout [String: ID], key: String, id: ID) {
        guard !key.isEmpty else { return }
        if let existing = dict[key], existing.description <= id.description { return }
        dict[key] = id
    }
}
