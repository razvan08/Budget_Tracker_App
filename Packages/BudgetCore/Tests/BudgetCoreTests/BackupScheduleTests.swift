import Foundation
import Testing
@testable import BudgetCore

@Suite("BackupSchedule")
struct BackupScheduleTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let week = BackupSchedule.defaultInterval

    @Test func defaults() {
        #expect(BackupSchedule.defaultInterval == 604_800)
        #expect(BackupSchedule.defaultKeep == 4)
    }

    @Test func nilIsDue() {
        #expect(BackupSchedule.isDue(lastBackup: nil, now: now))
        #expect(BackupSchedule.nextDue(lastBackup: nil, now: now) == now)
    }

    @Test func exactlyOneIntervalIsDue() {
        #expect(BackupSchedule.isDue(lastBackup: now.addingTimeInterval(-week), now: now))
        #expect(!BackupSchedule.isDue(lastBackup: now.addingTimeInterval(-week + 1), now: now))
        #expect(BackupSchedule.isDue(lastBackup: now.addingTimeInterval(-week - 1), now: now))
    }

    @Test func clockSetBack() {
        #expect(BackupSchedule.isDue(lastBackup: now.addingTimeInterval(2 * 86_400), now: now))
        #expect(!BackupSchedule.isDue(lastBackup: now.addingTimeInterval(3_600), now: now))
    }

    @Test func nextDueValues() {
        let last = now.addingTimeInterval(-86_400)
        #expect(BackupSchedule.nextDue(lastBackup: last, now: now) == last.addingTimeInterval(week))
        let old = now.addingTimeInterval(-week - 5)
        #expect(BackupSchedule.nextDue(lastBackup: old, now: now) == now)
        #expect(BackupSchedule.nextDue(lastBackup: last, now: now, interval: 3_600) == now)
    }

    @Test func prunesOldestSix() {
        let names = [
            "Buget-2026-03-01-1200.budgetbackup",
            "Buget-2026-01-01-0900.budgetbackup",
            "Buget-2026-05-01-1200.budgetbackup",
            "Buget-2026-02-01-1200.budgetbackup",
            "Buget-2026-04-01-1200.budgetbackup",
            "Buget-2026-06-01-1200.budgetbackup",
        ]
        #expect(BackupSchedule.filesToPrune(names) == [
            "Buget-2026-01-01-0900.budgetbackup",
            "Buget-2026-02-01-1200.budgetbackup",
        ])
    }

    @Test func ignoresForeignAndInvalidNames() {
        let invalid = [
            "Buget-2026-13-01-1200.budgetbackup",
            "Buget-2026-02-30-1200.budgetbackup",
            "Buget-2026-01-01-2400.budgetbackup",
            "Buget-2026-01-01-1260.budgetbackup",
            "Buget-x.budgetbackup",
            "notes.txt",
            "Buget-2026-01-01-1200.budgetbackup.tmp",
            "buget-2026-01-01-1200.budgetbackup",
            "Buget-2026-01-01-12000.budgetbackup",
            "Buget-2026-01-0١-1200.budgetbackup",
        ]
        #expect(BackupSchedule.filesToPrune(invalid, keep: 1).isEmpty)
        let valid = (1...3).map { "Buget-2026-0\($0)-01-1200.budgetbackup" }
        #expect(BackupSchedule.filesToPrune(invalid + valid, keep: 2) == [valid[0]])
    }

    @Test func keepZeroOrNegativeActsAsOne() {
        let names = (1...3).map { "Buget-2026-0\($0)-01-1200.budgetbackup" }
        #expect(BackupSchedule.filesToPrune(names, keep: 0) == Array(names.prefix(2)))
        #expect(BackupSchedule.filesToPrune(names, keep: -5) == Array(names.prefix(2)))
    }

    @Test func emptyAndUnderKeep() {
        #expect(BackupSchedule.filesToPrune([]).isEmpty)
        #expect(BackupSchedule.filesToPrune(["Buget-2026-01-01-1200.budgetbackup"]).isEmpty)
    }

    @Test func leapDay() {
        #expect(BackupSchedule.isBackupName("Buget-2028-02-29-1200.budgetbackup"))
        #expect(!BackupSchedule.isBackupName("Buget-2027-02-29-1200.budgetbackup"))
    }
}
