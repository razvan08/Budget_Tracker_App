import Testing
import Foundation
@testable import BudgetCore

@Suite struct SavedFilterTests {
    let catA = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    let catB = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))! }

    func roundTrip<T: Codable & Equatable>(_ v: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(v))
    }

    static let periods: [DatePeriod] = [
        .all, .thisMonth, .lastMonth, .last30Days,
        .custom(Date(timeIntervalSince1970: 1_700_000_000)...Date(timeIntervalSince1970: 1_702_000_000.5)),
        .custom(Date(timeIntervalSince1970: 5)...Date(timeIntervalSince1970: 5)),
    ]

    @Test(arguments: SavedFilterTests.periods)
    func periodRoundTrip(_ p: DatePeriod) throws {
        #expect(try roundTrip(p) == p)
    }

    @Test(arguments: SavedFilterTests.periods)
    func filterRoundTripAllCombos(_ p: DatePeriod) throws {
        let f = TransactionFilter(query: "Lídl 45,99", categoryIDs: [catA, catB], includeUncategorized: true,
                                  period: p, minAmount: Money(minorUnits: 100), maxAmount: Money(minorUnits: 999_999, currency: .eur))
        #expect(try roundTrip(f) == f)
        #expect(try roundTrip(TransactionFilter(period: p)) == TransactionFilter(period: p))
    }

    @Test func relativePeriodsStayRelative() throws {
        let json = String(decoding: try JSONEncoder().encode(DatePeriod.thisMonth), as: UTF8.self)
        #expect(json == "{\"kind\":\"thisMonth\"}")
    }

    @Test func emptyAndGarbageFilterDecodeToDefaults() throws {
        for json in ["{}", "[]", "null", "{\"period\":5,\"query\":7,\"categoryIDs\":\"x\",\"minAmount\":\"a\"}"] {
            let f = try JSONDecoder().decode(TransactionFilter.self, from: Data(json.utf8))
            #expect(f == TransactionFilter())
        }
    }

    @Test func unknownPeriodAndBadCustomFallBackToAll() throws {
        for json in ["{\"kind\":\"nextYear\"}", "{\"kind\":\"custom\"}", "{\"kind\":\"custom\",\"start\":10,\"end\":5}", "{}"] {
            #expect(try JSONDecoder().decode(DatePeriod.self, from: Data(json.utf8)) == .all)
        }
    }

    @Test func badCategoryIDsDropped() throws {
        let json = "{\"categoryIDs\":[\"nu-uuid\",\"\(catA.uuidString)\"],\"extra\":1}"
        let f = try JSONDecoder().decode(TransactionFilter.self, from: Data(json.utf8))
        #expect(f.categoryIDs == [catA])
    }

    @Test func encodingIsDeterministic() throws {
        let f = TransactionFilter(categoryIDs: [catA, catB])
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        #expect(try enc.encode(f) == enc.encode(f))
    }

    // MARK: lista

    @Test func addTrimsAndRejectsEmpty() throws {
        var l = SavedFilterList()
        let item = try l.add(name: "  Mâncare   luna asta ", filter: TransactionFilter(), id: id(1), createdAt: t0)
        #expect(item.name == "Mâncare luna asta")
        #expect(throws: SavedFilterError.emptyName) { try l.add(name: " \n ", filter: TransactionFilter(), id: id(2), createdAt: t0) }
        #expect(throws: SavedFilterError.nameTooLong) {
            try l.add(name: String(repeating: "a", count: 41), filter: TransactionFilter(), id: id(2), createdAt: t0)
        }
    }

    @Test(arguments: ["mancare luna asta", "MÂNCARE LUNA ASTA", "Mancare  Luna Asta "])
    func duplicateNamesCaseDiacriticInsensitive(_ dup: String) throws {
        var l = SavedFilterList()
        try l.add(name: "Mâncare luna asta", filter: TransactionFilter(), id: id(1), createdAt: t0)
        #expect(throws: SavedFilterError.duplicateName) { try l.add(name: dup, filter: TransactionFilter(), id: id(2), createdAt: t0) }
        #expect(l.items.count == 1)
    }

    @Test func romanianCommaAndCedillaDiacriticsEqual() {
        #expect(SavedFilterList.nameKey("Ștefan Țară") == SavedFilterList.nameKey("Ştefan Ţară"))
    }

    @Test func limitOfTwenty() throws {
        var l = SavedFilterList()
        for i in 1...20 { try l.add(name: "Filtru \(i)", filter: TransactionFilter(), id: id(i), createdAt: t0) }
        #expect(throws: SavedFilterError.limitReached) { try l.add(name: "Filtru 21", filter: TransactionFilter(), id: id(21), createdAt: t0) }
        let removed = l.delete(id: id(5))
        #expect(removed)
        #expect(throws: Never.self) { try l.add(name: "Filtru 21", filter: TransactionFilter(), id: id(21), createdAt: t0) }
    }

    @Test func renameRules() throws {
        var l = SavedFilterList()
        try l.add(name: "Mâncare", filter: TransactionFilter(), id: id(1), createdAt: t0)
        try l.add(name: "Transport", filter: TransactionFilter(), id: id(2), createdAt: t0)
        try l.rename(id: id(1), to: "MANCARE")  // același element, doar majuscule
        #expect(l.items[0].name == "MANCARE")
        #expect(throws: SavedFilterError.duplicateName) { try l.rename(id: id(1), to: "transport") }
        #expect(throws: SavedFilterError.notFound) { try l.rename(id: id(9), to: "X") }
        #expect(throws: SavedFilterError.emptyName) { try l.rename(id: id(1), to: "") }
        #expect(l.items[0].name == "MANCARE")
    }

    @Test func deleteMissingReturnsFalse() {
        var l = SavedFilterList()
        let removed = l.delete(id: id(1))
        #expect(!removed)
    }

    func names(_ l: SavedFilterList) -> [String] { l.items.map(\.name) }

    func abcde() throws -> SavedFilterList {
        var l = SavedFilterList()
        for (i, n) in ["A", "B", "C", "D", "E"].enumerated() { try l.add(name: n, filter: TransactionFilter(), id: id(i + 1), createdAt: t0) }
        return l
    }

    @Test func reorder() throws {
        var l = try abcde(); l.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(names(l) == ["B", "C", "A", "D", "E"])
        l = try abcde(); l.move(fromOffsets: IndexSet(integer: 3), toOffset: 1)
        #expect(names(l) == ["A", "D", "B", "C", "E"])
        l = try abcde(); l.move(fromOffsets: IndexSet(integer: 1), toOffset: 5)
        #expect(names(l) == ["A", "C", "D", "E", "B"])
        l = try abcde(); l.move(fromOffsets: IndexSet([0, 4]), toOffset: 2)
        #expect(names(l) == ["B", "A", "E", "C", "D"])
        l = try abcde(); l.move(fromOffsets: IndexSet(integer: 9), toOffset: 0)
        #expect(names(l) == ["A", "B", "C", "D", "E"])
    }

    // MARK: JSON versionat

    @Test func listRoundTrip() throws {
        var l = SavedFilterList()
        try l.add(name: "Mâncare luna asta", filter: TransactionFilter(query: "magazin test", categoryIDs: [catA], period: .thisMonth, minAmount: Money(minorUnits: 4599)), id: id(1), createdAt: t0)
        try l.add(name: "Mari", filter: TransactionFilter(period: .custom(t0...t0.addingTimeInterval(1000))), id: id(2), createdAt: t0)
        let data = l.encoded()
        #expect(String(decoding: data, as: UTF8.self).hasPrefix("{\"items\":["))
        #expect(String(decoding: data, as: UTF8.self).contains("\"version\":1"))
        #expect(SavedFilterList.decode(data) == l)
    }

    @Test func corruptOrUnknownVersionGivesEmpty() {
        for json in ["", "nu e json", "{\"version\":2,\"items\":[]}", "{\"items\":[]}", "[]", "{\"version\":1,\"items\":5}"] {
            #expect(SavedFilterList.decode(Data(json.utf8)).items.isEmpty)
        }
    }

    @Test func badItemsSkippedGoodKept() {
        let json = """
        {"version":1,"items":[{"name":"fără id"},{"id":"\(id(1).uuidString)","name":"Ok"},
        {"id":"\(id(2).uuidString)","name":"ok"},{"id":"\(id(3).uuidString)","name":"  "}]}
        """
        let l = SavedFilterList.decode(Data(json.utf8))
        #expect(l.items.map(\.name) == ["Ok"])
        #expect(l.items[0].filter == TransactionFilter())
    }

    @Test func decodeCapsAtTwenty() throws {
        let items = (1...25).map { "{\"id\":\"\(id($0).uuidString)\",\"name\":\"F\($0)\"}" }.joined(separator: ",")
        let l = SavedFilterList.decode(Data("{\"version\":1,\"items\":[\(items)]}".utf8))
        #expect(l.items.count == 20)
    }

    // MARK: decodeResult

    @Test func decodeResultEmpty() {
        #expect(SavedFilterList.decodeResult(Data()) == .empty)
    }

    @Test func decodeResultOkRoundTrip() throws {
        var l = SavedFilterList()
        try l.add(name: "Mâncare", filter: TransactionFilter(categoryIDs: [catA]), id: id(1), createdAt: t0)
        #expect(SavedFilterList.decodeResult(l.encoded()) == .ok(l))
        #expect(SavedFilterList.decodeResult(Data("{\"version\":1,\"items\":[]}".utf8)) == .ok(SavedFilterList()))
    }

    @Test func decodeResultUnsupported() {
        #expect(SavedFilterList.decodeResult(Data("{\"version\":2,\"items\":[]}".utf8)) == .unsupported)
        #expect(SavedFilterList.decodeResult(Data("nu e json".utf8)) == .unsupported)
        #expect(SavedFilterList.decodeResult(Data("{\"items\":[]}".utf8)) == .unsupported)
        #expect(SavedFilterList.decodeResult(Data("[]".utf8)) == .unsupported)
    }

    @Test func decodeStaysTolerant() {
        #expect(SavedFilterList.decode(Data("{\"version\":2,\"items\":[]}".utf8)).items.isEmpty)
    }

    // MARK: nume fișier

    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    // 2026-12-01 10:00 UTC
    let now = Date(timeIntervalSince1970: 1_796_119_200)

    @Test(arguments: [
        ("Mâncare luna asta", "buget-mancare-luna-asta-2026-12-01.csv"),
        ("  Ștefan & Țară!!  ", "buget-stefan-tara-2026-12-01.csv"),
        ("ȘTEFAN", "buget-stefan-2026-12-01.csv"),
        ("Cafea ☕️ 🍕 weekend", "buget-cafea-weekend-2026-12-01.csv"),
        ("../etc/passwd", "buget-etc-passwd-2026-12-01.csv"),
        ("🍕🍕", "buget-tranzactii-2026-12-01.csv"),
        ("   ", "buget-tranzactii-2026-12-01.csv"),
        ("", "buget-tranzactii-2026-12-01.csv"),
    ])
    func fileNames(_ input: String, _ expected: String) {
        #expect(CSVExportName.make(filterName: input, now: now, calendar: utc) == expected)
    }

    @Test func nilNameAndTimeZoneDate() {
        #expect(CSVExportName.make(filterName: nil, now: now, calendar: utc) == "buget-tranzactii-2026-12-01.csv")
        var cal = utc; cal.timeZone = TimeZone(identifier: "Pacific/Auckland")!  // +13 → 2026-12-01 23:00
        #expect(CSVExportName.make(filterName: nil, now: now.addingTimeInterval(8 * 3600), calendar: cal) == "buget-tranzactii-2026-12-02.csv")
    }

    @Test func longNameTruncatedAndCharsetSafe() {
        let name = CSVExportName.make(filterName: String(repeating: "mâncare ", count: 20), now: now, calendar: utc)
        #expect(name.unicodeScalars.allSatisfy { ($0.value >= 0x61 && $0.value <= 0x7A) || ($0.value >= 0x30 && $0.value <= 0x39) || $0 == "-" || $0 == "." })
        #expect(name.count <= 5 + 40 + 1 + 10 + 4)
        #expect(!name.contains("--"))
    }
}
