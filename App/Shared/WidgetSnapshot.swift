import Foundation

/// Rezumat agregat și minimal pentru widget-uri (ADR-0003). Îl scrie aplicația; widget-ul doar îl citește.
/// Banii: unități minore (`Int64`) + cod ISO. Interzis: UUID-uri, note, tag-uri, card, OCR, produse, istoric.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    static let currentVersion = 1
    static let maxRecent = 3
    static let maxTitleLength = 40

    var version: Int
    var generatedAt: Date
    /// `MonthPeriod.key` (`yyyy-MM`) al lunii pentru care s-a calculat.
    var monthKey: String
    /// Moneda de bază (ISO).
    var currency: String
    /// Cheltuieli confirmate în `monthKey`, în moneda de bază.
    var spentMinor: Int64
    /// Bugetul total efectiv; `nil` = fără buget.
    var limitMinor: Int64?
    /// Max `maxRecent`, confirmate, cele mai noi întâi.
    var recent: [RecentExpense]

    struct RecentExpense: Codable, Equatable, Sendable {
        var title: String
        var amountMinor: Int64
        var currency: String
        var date: Date
        var categorySymbol: String?
    }

    init(version: Int = WidgetSnapshot.currentVersion, generatedAt: Date, monthKey: String, currency: String,
         spentMinor: Int64, limitMinor: Int64?, recent: [RecentExpense]) {
        self.version = version
        // Secunde întregi: `.iso8601` pierde fracțiunile, iar comparația cu fișierul existent trebuie să fie stabilă.
        self.generatedAt = Self.wholeSeconds(generatedAt)
        self.monthKey = monthKey
        self.currency = currency
        self.spentMinor = spentMinor
        self.limitMinor = limitMinor
        self.recent = Array(recent.prefix(Self.maxRecent)).map { item in
            var item = item
            item.title = String(item.title.prefix(Self.maxTitleLength))
            item.date = Self.wholeSeconds(item.date)
            return item
        }
    }

    static func wholeSeconds(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    /// Conținutul fără `generatedAt`: decide dacă fișierul trebuie rescris.
    func hasSameContent(as other: WidgetSnapshot) -> Bool {
        var lhs = self
        lhs.generatedAt = other.generatedAt
        return lhs == other
    }
}

/// Citire/scriere a fișierului `widget-snapshot.json` din App Group. Fără SwiftData; folosit de ambele target-uri.
enum WidgetSnapshotFile {
    static let fileName = "widget-snapshot.json"

    static var defaultURL: URL {
        AppGroup.storageDirectory.appending(path: fileName, directoryHint: .notDirectory)
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// `nil` dacă fișierul lipsește, e corupt sau are o versiune necunoscută.
    static func load(from url: URL = defaultURL) -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? makeDecoder().decode(WidgetSnapshot.self, from: data),
              snapshot.version <= WidgetSnapshot.currentVersion
        else { return nil }
        return snapshot
    }

    /// Scrie doar dacă s-a schimbat conținutul. Întoarce `true` dacă fișierul a fost rescris.
    @discardableResult
    static func save(_ snapshot: WidgetSnapshot, to url: URL = defaultURL) throws -> Bool {
        if let existing = load(from: url), existing.hasSameContent(as: snapshot) {
            excludeFromBackup(url)  // reaplicat: un eșec anterior nu rămâne permanent
            return false
        }
        let data = try makeEncoder().encode(snapshot)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        excludeFromBackup(url)
        return true
    }

    /// Copie derivată, regenerabilă: nu intră în backup-ul iCloud/Finder al telefonului.
    private static func excludeFromBackup(_ url: URL) {
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }
}
