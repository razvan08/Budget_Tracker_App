import Foundation

// MARK: - Codare stabilă și tolerantă pentru filtre

extension DatePeriod: Codable {
    private enum CodingKeys: String, CodingKey { case kind, start, end }

    /// Codare: `{"kind":"thisMonth"}`; `custom` poartă `start`/`end` (secunde Unix). Perioadele relative
    /// rămân relative (se reevaluează la aplicare). Tip necunoscut sau interval invalid → `.all`.
    public init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { self = .all; return }
        let kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? nil
        switch kind {
        case "thisMonth": self = .thisMonth
        case "lastMonth": self = .lastMonth
        case "last30Days": self = .last30Days
        case "custom":
            let s = (try? c.decodeIfPresent(Double.self, forKey: .start)) ?? nil
            let e = (try? c.decodeIfPresent(Double.self, forKey: .end)) ?? nil
            if let s, let e, s.isFinite, e.isFinite, s <= e {
                self = .custom(Date(timeIntervalSince1970: s)...Date(timeIntervalSince1970: e))
            } else {
                self = .all
            }
        default: self = .all
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .all: try c.encode("all", forKey: .kind)
        case .thisMonth: try c.encode("thisMonth", forKey: .kind)
        case .lastMonth: try c.encode("lastMonth", forKey: .kind)
        case .last30Days: try c.encode("last30Days", forKey: .kind)
        case .custom(let range):
            try c.encode("custom", forKey: .kind)
            try c.encode(range.lowerBound.timeIntervalSince1970, forKey: .start)
            try c.encode(range.upperBound.timeIntervalSince1970, forKey: .end)
        }
    }
}

extension TransactionFilter: Codable {
    private enum CodingKeys: String, CodingKey {
        case query, categoryIDs, includeUncategorized, period, minAmount, maxAmount
    }

    private struct AmountDTO: Codable {
        var minor: Int64
        var currency: String
    }

    /// Decodare tolerantă: orice cheie lipsă/invalidă primește valoarea implicită; ID-urile de categorie
    /// invalide sunt ignorate. Textul de căutare (`query`) face parte din filtrul salvat.
    public init(from decoder: Decoder) throws {
        self.init()
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        query = ((try? c.decodeIfPresent(String.self, forKey: .query)) ?? nil) ?? ""
        let ids = ((try? c.decodeIfPresent([String].self, forKey: .categoryIDs)) ?? nil) ?? []
        categoryIDs = Set(ids.compactMap { UUID(uuidString: $0) })
        includeUncategorized = ((try? c.decodeIfPresent(Bool.self, forKey: .includeUncategorized)) ?? nil) ?? false
        period = ((try? c.decodeIfPresent(DatePeriod.self, forKey: .period)) ?? nil) ?? .all
        minAmount = Self.money((try? c.decodeIfPresent(AmountDTO.self, forKey: .minAmount)) ?? nil)
        maxAmount = Self.money((try? c.decodeIfPresent(AmountDTO.self, forKey: .maxAmount)) ?? nil)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(query, forKey: .query)
        try c.encode(categoryIDs.map(\.uuidString).sorted(), forKey: .categoryIDs)
        try c.encode(includeUncategorized, forKey: .includeUncategorized)
        try c.encode(period, forKey: .period)
        if let minAmount { try c.encode(AmountDTO(minor: minAmount.minorUnits, currency: minAmount.currency.rawValue), forKey: .minAmount) }
        if let maxAmount { try c.encode(AmountDTO(minor: maxAmount.minorUnits, currency: maxAmount.currency.rawValue), forKey: .maxAmount) }
    }

    private static func money(_ dto: AmountDTO?) -> Money? {
        guard let dto, !dto.currency.isEmpty else { return nil }
        return Money(minorUnits: dto.minor, currency: Currency(rawValue: dto.currency))
    }
}

// MARK: - SavedFilter

/// Un filtru salvat de utilizator (ex. „Mâncare luna asta”).
public struct SavedFilter: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    public var filter: TransactionFilter
    public var createdAt: Date

    public init(id: UUID, name: String, filter: TransactionFilter, createdAt: Date) {
        self.id = id
        self.name = name
        self.filter = filter
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey { case id, name, filter, createdAt }

    /// Aruncă dacă `id` sau `name` lipsesc; restul au valori implicite.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let idString = try c.decode(String.self, forKey: .id)
        guard let id = UUID(uuidString: idString) else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "UUID invalid")
        }
        self.id = id
        self.name = try c.decode(String.self, forKey: .name)
        self.filter = ((try? c.decodeIfPresent(TransactionFilter.self, forKey: .filter)) ?? nil) ?? TransactionFilter()
        let ts = ((try? c.decodeIfPresent(Double.self, forKey: .createdAt)) ?? nil) ?? 0
        self.createdAt = Date(timeIntervalSince1970: ts)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id.uuidString, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(filter, forKey: .filter)
        try c.encode(createdAt.timeIntervalSince1970, forKey: .createdAt)
    }
}

/// Erori la modificarea listei de filtre salvate.
public enum SavedFilterError: Error, Sendable, Hashable {
    case emptyName
    case nameTooLong
    case duplicateName
    case limitReached
    case notFound
}

/// Lista (pură) de filtre salvate: nume unice (insensibile la majuscule/diacritice/spații), max 20.
public struct SavedFilterList: Sendable, Hashable {
    public static let maxItems = 20
    public static let maxNameLength = 40
    public static let currentVersion = 1

    public private(set) var items: [SavedFilter]

    public init(items: [SavedFilter] = []) {
        self.items = Array(items.prefix(Self.maxItems))
    }

    /// Cheia de comparare a numelor: trim, spații comprimate, fără diacritice, fără majuscule.
    public static func nameKey(_ name: String) -> String {
        normalizedName(name)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
    }

    private static func normalizedName(_ name: String) -> String {
        name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private func validated(_ name: String, excluding id: UUID?) throws -> String {
        let clean = Self.normalizedName(name)
        if clean.isEmpty { throw SavedFilterError.emptyName }
        if clean.count > Self.maxNameLength { throw SavedFilterError.nameTooLong }
        let key = Self.nameKey(clean)
        if items.contains(where: { $0.id != id && Self.nameKey($0.name) == key }) { throw SavedFilterError.duplicateName }
        return clean
    }

    /// Adaugă la final un filtru salvat. `id`/`createdAt` se injectează (fără `Date()` ascuns).
    @discardableResult
    public mutating func add(name: String, filter: TransactionFilter, id: UUID, createdAt: Date) throws -> SavedFilter {
        if items.count >= Self.maxItems { throw SavedFilterError.limitReached }
        let item = SavedFilter(id: id, name: try validated(name, excluding: nil), filter: filter, createdAt: createdAt)
        items.append(item)
        return item
    }

    /// Redenumește (permite schimbarea doar a majusculelor/diacriticelor propriului nume).
    public mutating func rename(id: UUID, to name: String) throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else { throw SavedFilterError.notFound }
        items[index].name = try validated(name, excluding: id)
    }

    /// Înlocuiește condițiile unui filtru salvat.
    public mutating func update(id: UUID, filter: TransactionFilter) throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else { throw SavedFilterError.notFound }
        items[index].filter = filter
    }

    /// Șterge; `false` dacă nu există.
    @discardableResult
    public mutating func delete(id: UUID) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        items.remove(at: index)
        return true
    }

    /// Mută elementele de la `source` înaintea poziției `destination` (semantica `onMove` din SwiftUI;
    /// `destination` se măsoară în lista inițială). Indecși în afara listei sunt ignorați.
    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let valid = source.filter { items.indices.contains($0) }
        guard !valid.isEmpty else { return }
        let dest = min(max(destination, 0), items.count)
        let moving = valid.map { items[$0] }
        let before = valid.filter { $0 < dest }.count
        var rest = items
        for index in valid.sorted(by: >) { rest.remove(at: index) }
        rest.insert(contentsOf: moving, at: dest - before)
        items = rest
    }

    // MARK: JSON versionat

    private struct Envelope: Encodable {
        var version: Int
        var items: [SavedFilter]
    }

    private struct LossyItem: Decodable {
        let value: SavedFilter?
        init(from decoder: Decoder) throws { value = try? SavedFilter(from: decoder) }
    }

    private struct DecodedEnvelope: Decodable {
        var version: Int
        var items: [LossyItem]
    }

    /// `{"version":1,"items":[...]}` — chei sortate pentru ieșire deterministă.
    public func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(Envelope(version: Self.currentVersion, items: items))) ?? Data("{\"items\":[],\"version\":1}".utf8)
    }

    /// Rezultatul decodării datelor persistate (pentru a nu suprascrie date necunoscute).
    public enum DecodeOutcome: Sendable, Hashable {
        /// Date valide, versiune cunoscută (elementele invalide/duplicate/peste limită sunt ignorate).
        case ok(SavedFilterList)
        /// Fără date (lipsă sau `Data` gol): se poate scrie liber.
        case empty
        /// Date nevide care nu se pot decoda sau cu versiune necunoscută: NU se suprascriu.
        case unsupported
    }

    /// Ca `decode`, dar distinge datele goale de cele necunoscute/corupte.
    public static func decodeResult(_ data: Data) -> DecodeOutcome {
        if data.isEmpty { return .empty }
        guard let env = try? JSONDecoder().decode(DecodedEnvelope.self, from: data),
              env.version == currentVersion else { return .unsupported }
        var list = SavedFilterList()
        var seenIDs = Set<UUID>()
        for case let item? in env.items.map(\.value) {
            guard seenIDs.insert(item.id).inserted else { continue }
            _ = try? list.add(name: item.name, filter: item.filter, id: item.id, createdAt: item.createdAt)
        }
        return .ok(list)
    }

    /// Decodare tolerantă: JSON corupt sau versiune necunoscută → listă goală; elementele invalide,
    /// cele cu nume duplicat și cele peste limită sunt ignorate.
    public static func decode(_ data: Data) -> SavedFilterList {
        if case .ok(let list) = decodeResult(data) { return list }
        return SavedFilterList()
    }
}

// MARK: - Nume fișier CSV

/// Numele fișierului CSV exportat pe filtru.
public enum CSVExportName {
    static let fallbackPrefix = "buget-tranzactii"
    static let maxSlugLength = 40

    /// Ex. „Mâncare luna asta” → `buget-mancare-luna-asta-2026-12-01.csv`; fără nume utilizabil →
    /// `buget-tranzactii-2026-12-01.csv`. Doar `[a-z0-9-]`, data în calendarul dat.
    public static func make(filterName: String?, now: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: now)
        let date = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        let slug = slugify(filterName ?? "")
        return slug.isEmpty ? "\(fallbackPrefix)-\(date).csv" : "buget-\(slug)-\(date).csv"
    }

    static func slugify(_ text: String) -> String {
        let folded = text
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        var out = ""
        var pendingDash = false
        for scalar in folded.unicodeScalars {
            let v = scalar.value
            if (v >= 0x61 && v <= 0x7A) || (v >= 0x30 && v <= 0x39) {
                if pendingDash && !out.isEmpty { out.append("-") }
                pendingDash = false
                out.unicodeScalars.append(scalar)
            } else {
                pendingDash = true
            }
        }
        if out.count > maxSlugLength {
            out = String(out.prefix(maxSlugLength))
            while out.hasSuffix("-") { out.removeLast() }
        }
        return out
    }
}
