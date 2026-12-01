import Foundation

/// O cheltuială (sau rambursare) proiectată pentru defalcare — fără SwiftData.
public struct SpendRecord: Sendable, Hashable {
    /// Pozitiv = cheltuială, negativ = rambursare (în moneda de bază).
    public var amount: Money
    public var date: Date
    public var categoryID: UUID?
    public var merchantID: UUID?
    public var merchantName: String?
    /// Cheltuială fixă (comerciant cu regulă recurentă): nu se extrapolează în proiecție.
    public var isRecurring: Bool

    public init(
        amount: Money, date: Date, categoryID: UUID?, merchantID: UUID?, merchantName: String?,
        isRecurring: Bool = false
    ) {
        self.isRecurring = isRecurring
        self.amount = amount
        self.date = date
        self.categoryID = categoryID
        self.merchantID = merchantID
        self.merchantName = merchantName
    }
}

/// O felie a defalcării (categorie, subcategorie sau comerciant).
public struct BreakdownSlice: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case category(UUID)
        case uncategorized
        case directInParent(UUID)
        case merchant(UUID)
        case unknownMerchant
    }

    public var kind: Kind
    public var id: Kind { kind }
    /// `nil` pentru uncategorized / unknownMerchant / directInParent (UI-ul localizează).
    public var title: String?
    public var total: Money
    /// total / suma totalurilor pozitive din listă, în [0, 1]; 0 dacă suma ≤ 0.
    public var share: Decimal
    public var count: Int

    public init(kind: Kind, title: String?, total: Money, share: Decimal, count: Int) {
        self.kind = kind
        self.title = title
        self.total = total
        self.share = share
        self.count = count
    }
}

/// Defalcarea cheltuielilor pentru drill-down categorie → subcategorie → comerciant.
/// Doar înregistrările în `currency` contribuie; sumele sunt saturate la `Int64`.
public enum SpendingBreakdown {
    /// Nivelul rădăcină: fiecare înregistrare e atribuită categoriei-rădăcină a categoriei ei
    /// (urcă pe `parentID`; ciclu sau părinte lipsă → se oprește la ultimul nod valid).
    /// `categoryID` nil sau necunoscut → `.uncategorized`.
    public static func byRootCategory(
        _ records: [SpendRecord], categories: [CategoryNode], currency: Currency = .ron
    ) -> [BreakdownSlice] {
        let index = nodeIndex(categories)
        var groups: [BreakdownSlice.Kind: Group] = [:]
        for record in records where record.amount.currency == currency {
            guard let cid = record.categoryID, let root = chain(from: cid, index: index).last else {
                groups[.uncategorized, default: Group()].add(record)
                continue
            }
            groups[.category(root.id), default: Group(title: root.name)].add(record)
        }
        return slices(groups, currency: currency)
    }

    /// Copiii direcți ai lui `parent` (fiecare cu subarborele lui) + `.directInParent(parent)`
    /// pentru înregistrările puse direct pe `parent`. Ignoră ce nu e în subarborele lui `parent`.
    public static func children(
        of parent: UUID, _ records: [SpendRecord], categories: [CategoryNode], currency: Currency = .ron
    ) -> [BreakdownSlice] {
        let index = nodeIndex(categories)
        var groups: [BreakdownSlice.Kind: Group] = [:]
        for record in records where record.amount.currency == currency {
            guard let cid = record.categoryID else { continue }
            let path = chain(from: cid, index: index)
            guard let at = path.firstIndex(where: { $0.id == parent }) else { continue }
            if at == 0 {
                groups[.directInParent(parent), default: Group()].add(record)
            } else {
                let child = path[at - 1]
                groups[.category(child.id), default: Group(title: child.name)].add(record)
            }
        }
        return slices(groups, currency: currency)
    }

    /// Comercianții din subarborele categoriei (`category == nil` → doar înregistrările fără
    /// categorie sau cu categorie necunoscută). `merchantID` nil → `.unknownMerchant`.
    /// Titlul = ultimul `merchantName` nenul văzut (după dată).
    public static func merchants(
        in category: UUID?, _ records: [SpendRecord], categories: [CategoryNode], currency: Currency = .ron
    ) -> [BreakdownSlice] {
        let index = nodeIndex(categories)
        var groups: [BreakdownSlice.Kind: Group] = [:]
        for record in records where record.amount.currency == currency {
            let path = record.categoryID.map { chain(from: $0, index: index) } ?? []
            if let category {
                guard path.contains(where: { $0.id == category }) else { continue }
            } else if !path.isEmpty {
                continue
            }
            if let mid = record.merchantID {
                groups[.merchant(mid), default: Group()].add(record)
            } else {
                groups[.unknownMerchant, default: Group()].add(record)
            }
        }
        return slices(groups, currency: currency)
    }

    /// Filtru pe perioadă `[start, end)`.
    public static func records(_ records: [SpendRecord], in period: MonthPeriod) -> [SpendRecord] {
        records.filter { $0.date >= period.start && $0.date < period.end }
    }

    // MARK: - Intern

    private struct Group {
        var total: Int64 = 0
        var count = 0
        var title: String?
        var latestName: (date: Date, name: String)?

        init(title: String? = nil) { self.title = title }

        mutating func add(_ record: SpendRecord) {
            let value = record.amount.minorUnits
            let (sum, overflow) = total.addingReportingOverflow(value)
            total = overflow ? (value > 0 ? Int64.max : Int64.min) : sum
            count += 1
            if let raw = record.merchantName {
                let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    if let current = latestName {
                        if record.date > current.date || (record.date == current.date && name > current.name) {
                            latestName = (record.date, name)
                        }
                    } else {
                        latestName = (record.date, name)
                    }
                }
            }
        }
    }

    static func nodeIndex(_ nodes: [CategoryNode]) -> [UUID: CategoryNode] {
        // La id duplicat câștigă primul nod (determinist după ordinea intrării).
        Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Nodul `id` urmat de strămoșii lui, până la rădăcină; se oprește la părinte lipsă sau ciclu.
    /// Gol dacă `id` e necunoscut.
    static func chain(from id: UUID, index: [UUID: CategoryNode]) -> [CategoryNode] {
        var result: [CategoryNode] = []
        var seen: Set<UUID> = []
        var current: UUID? = id
        while let cid = current, !seen.contains(cid), let node = index[cid] {
            seen.insert(cid)
            result.append(node)
            current = node.parentID
        }
        return result
    }

    private static func slices(_ groups: [BreakdownSlice.Kind: Group], currency: Currency) -> [BreakdownSlice] {
        var positiveSum = Decimal(0)
        for group in groups.values where group.total > 0 { positiveSum += Decimal(group.total) }

        var result: [BreakdownSlice] = []
        for (kind, group) in groups where group.total != 0 {
            var title = group.title
            if case .merchant = kind { title = group.latestName?.name }
            var share = Decimal(0)
            if positiveSum > 0, group.total > 0 {
                share = min(1, Decimal(group.total) / positiveSum)
            }
            result.append(BreakdownSlice(
                kind: kind, title: title, total: Money(minorUnits: group.total, currency: currency),
                share: share, count: group.count))
        }
        return result.sorted(by: areInIncreasingOrder)
    }

    private static func areInIncreasingOrder(_ a: BreakdownSlice, _ b: BreakdownSlice) -> Bool {
        if a.total.minorUnits != b.total.minorUnits { return a.total.minorUnits > b.total.minorUnits }
        switch (a.title, b.title) {
        case let (x?, y?) where x != y: return x < y
        case (nil, _?): return false
        case (_?, nil): return true
        default: break
        }
        let ka = sortKey(a.kind), kb = sortKey(b.kind)
        if ka.rank != kb.rank { return ka.rank < kb.rank }
        return ka.uuid < kb.uuid
    }

    private static func sortKey(_ kind: BreakdownSlice.Kind) -> (rank: Int, uuid: String) {
        switch kind {
        case .category(let id): return (0, id.uuidString)
        case .merchant(let id): return (1, id.uuidString)
        case .directInParent(let id): return (2, id.uuidString)
        case .uncategorized: return (3, "")
        case .unknownMerchant: return (4, "")
        }
    }
}
