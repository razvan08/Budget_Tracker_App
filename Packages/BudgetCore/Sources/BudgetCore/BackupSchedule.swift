import Foundation

/// Logica pură a backup-ului automat săptămânal: când e scadent și ce se șterge la rotație.
public enum BackupSchedule {
    /// Intervalul implicit între backup-uri: 7 zile.
    public static let defaultInterval: TimeInterval = 7 * 24 * 60 * 60
    /// Câte backup-uri se păstrează implicit.
    public static let defaultKeep: Int = 4

    /// Toleranța pentru un `lastBackup` din viitor (ceas schimbat): o zi.
    private static let futureTolerance: TimeInterval = 24 * 60 * 60

    /// Due dacă nu a existat niciun backup, dacă au trecut >= interval de la ultimul
    /// sau dacă `lastBackup` e în viitor cu mai mult de o zi (ceas schimbat).
    public static func isDue(lastBackup: Date?, now: Date, interval: TimeInterval = defaultInterval) -> Bool {
        guard let last = lastBackup else { return true }
        let elapsed = now.timeIntervalSince(last)
        if elapsed < -futureTolerance { return true }
        return elapsed >= interval
    }

    /// Momentul următorului backup (`now` dacă e due).
    public static func nextDue(lastBackup: Date?, now: Date, interval: TimeInterval = defaultInterval) -> Date {
        if isDue(lastBackup: lastBackup, now: now, interval: interval) { return now }
        // isDue == false implică lastBackup != nil.
        return (lastBackup ?? now).addingTimeInterval(interval)
    }

    /// Din numele de fișiere dintr-un folder, întoarce ce trebuie șters ca să rămână cele
    /// mai noi `keep` backup-uri. Se iau în calcul doar numele de forma
    /// `Buget-yyyy-MM-dd-HHmm.budgetbackup` (format validat strict); restul se ignoră.
    /// `keep <= 0` e tratat ca 1. Rezultatul e sortat crescător.
    public static func filesToPrune(_ fileNames: [String], keep: Int = defaultKeep) -> [String] {
        let effectiveKeep = max(keep, 1)
        let valid = Set(fileNames.filter(isBackupName)).sorted()
        guard valid.count > effectiveKeep else { return [] }
        return Array(valid.prefix(valid.count - effectiveKeep))
    }

    // MARK: - Validare nume

    private static let prefix = Array("Buget-".utf8)
    private static let suffix = Array(".budgetbackup".utf8)

    /// `Buget-yyyy-MM-dd-HHmm.budgetbackup`, cu cifre ASCII și valori calendaristice valide.
    static func isBackupName(_ name: String) -> Bool {
        let b = Array(name.utf8)
        // 6 + 4 + 1 + 2 + 1 + 2 + 1 + 4 + 13
        guard b.count == prefix.count + 15 + suffix.count else { return false }
        guard Array(b[0..<prefix.count]) == prefix,
              Array(b[(b.count - suffix.count)...]) == suffix else { return false }
        let body = Array(b[prefix.count..<(b.count - suffix.count)]) // yyyy-MM-dd-HHmm
        func digits(_ r: Range<Int>) -> Int? {
            var v = 0
            for i in r {
                let c = body[i]
                guard c >= 0x30, c <= 0x39 else { return nil }
                v = v * 10 + Int(c - 0x30)
            }
            return v
        }
        guard body[4] == 0x2D, body[7] == 0x2D, body[10] == 0x2D,
              let year = digits(0..<4), let month = digits(5..<7), let day = digits(8..<10),
              let hour = digits(11..<13), let minute = digits(13..<15) else { return false }
        guard (1...12).contains(month), hour < 24, minute < 60, day >= 1 else { return false }
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return day <= days[month - 1]
    }
}
