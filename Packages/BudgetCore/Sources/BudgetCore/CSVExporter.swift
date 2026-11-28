import Foundation

/// Un rând de export: valorile sunt deja rezolvate în text (numele categoriei etc.).
public struct CSVTransactionRow: Sendable {
    public var date: Date
    public var amount: Money
    public var merchant: String?
    public var category: String?
    public var subcategory: String?
    public var note: String?
    public var source: String
    public var status: String
    public var tags: [String]

    public init(date: Date, amount: Money, merchant: String? = nil, category: String? = nil,
                subcategory: String? = nil, note: String? = nil, source: String, status: String,
                tags: [String] = []) {
        self.date = date; self.amount = amount; self.merchant = merchant; self.category = category
        self.subcategory = subcategory; self.note = note; self.source = source; self.status = status
        self.tags = tags
    }
}

/// Export CSV pentru Excel românesc: `;` ca separator, UTF-8 cu BOM, CRLF, virgulă zecimală.
public enum CSVExporter {
    public static let header = "Data;Sumă;Monedă;Comerciant;Categorie;Subcategorie;Etichete;Notă;Sursă;Status"

    /// Generează fișierul CSV. Data se formatează `yyyy-MM-dd HH:mm` în `timeZone`.
    public static func export(_ rows: [CSVTransactionRow], timeZone: TimeZone) -> Data {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")

        var text = header + "\r\n"
        for row in rows {
            let fields: [String] = [
                formatDate(row.date, calendar: calendar),
                formatAmount(row.amount),
                row.amount.currency.rawValue,
                textField(row.merchant),
                textField(row.category),
                textField(row.subcategory),
                textField(row.tags.joined(separator: ", ")),
                textField(row.note),
                textField(row.source),
                textField(row.status),
            ]
            text += fields.joined(separator: ";") + "\r\n"
        }
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(text.utf8))
        return data
    }

    static func formatDate(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        func pad(_ v: Int?, _ width: Int) -> String {
            let s = String(v ?? 0)
            return String(repeating: "0", count: max(0, width - s.count)) + s
        }
        return "\(pad(c.year, 4))-\(pad(c.month, 2))-\(pad(c.day, 2)) \(pad(c.hour, 2)):\(pad(c.minute, 2))"
    }

    /// Sumă cu virgulă zecimală, fără separator de mii, după zecimalele monedei.
    static func formatAmount(_ money: Money) -> String {
        let scale = UInt64(money.currency.minorUnitScale)
        let magnitude = money.minorUnits.magnitude
        let sign = money.minorUnits < 0 ? "-" : ""
        if scale == 1 { return sign + String(magnitude) }
        let whole = magnitude / scale
        let frac = String(magnitude % scale)
        return sign + String(whole) + "," + String(repeating: "0", count: 2 - frac.count) + frac
    }

    /// Neutralizează formulele (CSV injection) și aplică escaping.
    static func textField(_ value: String?) -> String {
        guard var s = value, !s.isEmpty else { return "" }
        if let first = s.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first) {
            s = "'" + s
        }
        if s.contains(where: { $0 == ";" || $0 == "\"" || $0 == "\n" || $0 == "\r" || $0 == "\r\n" }) {
            s = "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }
}
