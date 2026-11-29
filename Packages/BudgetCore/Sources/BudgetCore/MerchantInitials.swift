import Foundation

/// Calculează inițialele afișate în avatarul unui comerciant.
public enum MerchantInitials {
    /// Inițialele (1 sau 2 caractere, majuscule) ale primelor două cuvinte ale numelui.
    ///
    /// Reguli:
    /// - Cuvintele se separă la orice caracter care nu e literă/cifră (spațiu, `-`, `.`, `&`...).
    /// - Din fiecare cuvânt se ia prima literă; cuvintele fără litere (ex. „2341”) sunt
    ///   ignorate cât timp există cel puțin un cuvânt cu litere. „7-Eleven” → „E”
    ///   (decizie: cifrele sunt ignorate când există litere), „KAUFLAND 2341” → „K”.
    /// - Dacă nu există nicio literă, se folosesc primele cifre ale primelor 2 cuvinte.
    /// - Fiecare inițială e exact un `Character`; diacriticele se păstrează („Ștefan” → „Ș”).
    ///   Pentru majusculare cu expansiune („ß” → „SS”) se păstrează primul caracter.
    /// - Nume gol sau fără litere/cifre → „?”.
    public static func initials(for name: String) -> String {
        let words = name.split(whereSeparator: { !($0.isLetter || $0.isNumber) })
        let lettered = words.compactMap { word in word.first(where: { $0.isLetter }) }
        let picks: [Character]
        if !lettered.isEmpty {
            picks = Array(lettered.prefix(2))
        } else {
            picks = Array(words.compactMap { $0.first }.prefix(2))
        }
        guard !picks.isEmpty else { return "?" }
        return String(picks.compactMap { String($0).uppercased().first })
    }
}
