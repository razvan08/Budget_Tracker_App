import BudgetCore
import Foundation
import Observation

/// Erori la modificarea filtrelor salvate (validare din BudgetCore sau mod doar-citire).
enum SavedFiltersStoreError: Error, Equatable {
    case readOnly
    case writeFailed
    case invalid(SavedFilterError)

    /// Mesaj scurt, în română, pentru utilizator.
    var userMessage: String {
        switch self {
        case .readOnly:
            String(localized: "Filtrele salvate provin dintr-o versiune mai nouă a aplicației și nu pot fi modificate.")
        case .writeFailed:
            String(localized: "Filtrele nu au putut fi scrise pe dispozitiv. Încearcă din nou.")
        case .invalid(.emptyName):
            String(localized: "Numele filtrului nu poate fi gol.")
        case .invalid(.nameTooLong):
            String(localized: "Numele poate avea cel mult \(SavedFilterList.maxNameLength) de caractere.")
        case .invalid(.duplicateName):
            String(localized: "Există deja un filtru cu acest nume.")
        case .invalid(.limitReached):
            String(localized: "Poți salva cel mult \(SavedFilterList.maxItems) de filtre. Șterge unul ca să adaugi altul.")
        case .invalid(.notFound):
            String(localized: "Filtrul nu mai există.")
        }
    }
}

/// Filtrele salvate ale ecranului Tranzacții, păstrate ca JSON într-un fișier din containerul aplicației
/// (`Application Support/SavedFilters/saved-filters.json`, scriere atomică cu protecție completă). Dacă datele existente sunt nevide dar necunoscute (versiune nouă /
/// corupte), store-ul intră în mod doar-citire și NU le suprascrie.
@MainActor @Observable
final class SavedFiltersStore {
    static var defaultURL: URL {
        URL.applicationSupportDirectory
            .appending(path: "SavedFilters", directoryHint: .isDirectory)
            .appending(path: "saved-filters.json", directoryHint: .notDirectory)
    }

    private let fileURL: URL
    private(set) var list = SavedFilterList()
    private(set) var isReadOnly = false

    var items: [SavedFilter] { list.items }

    init(fileURL: URL = SavedFiltersStore.defaultURL) {
        self.fileURL = fileURL
        reload()
    }

    /// Reîncarcă din fișier. Fișier lipsă = listă goală; fișier existent dar ilizibil/necunoscut = doar-citire.
    func reload() {
        let data: Data
        if FileManager.default.fileExists(atPath: fileURL.path) {
            guard let read = try? Data(contentsOf: fileURL) else {
                list = SavedFilterList(); isReadOnly = true; return
            }
            data = read
        } else {
            data = Data()
        }
        switch SavedFilterList.decodeResult(data) {
        case .ok(let loaded): list = loaded; isReadOnly = false
        case .empty: list = SavedFilterList(); isReadOnly = false
        case .unsupported: list = SavedFilterList(); isReadOnly = true
        }
    }

    @discardableResult
    func save(name: String, filter: TransactionFilter, id: UUID = UUID(), now: Date = Date()) throws -> SavedFilter {
        var next = list
        let item = try mutate(&next) { try $0.add(name: name, filter: filter, id: id, createdAt: now) }
        return item
    }

    func rename(id: UUID, to name: String) throws {
        var next = list
        try mutate(&next) { try $0.rename(id: id, to: name) }
    }

    func delete(id: UUID) throws {
        var next = list
        try mutate(&next) { if !$0.delete(id: id) { throw SavedFilterError.notFound } }
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) throws {
        var next = list
        try mutate(&next) { $0.move(fromOffsets: source, toOffset: destination) }
    }

    /// Filtrul salvat identic cu `filter`, dacă există.
    func match(for filter: TransactionFilter) -> SavedFilter? {
        list.items.first { $0.filter == filter }
    }

    private func mutate<T>(_ next: inout SavedFilterList, _ change: (inout SavedFilterList) throws -> T) throws -> T {
        guard !isReadOnly else { throw SavedFiltersStoreError.readOnly }
        let result: T
        do { result = try change(&next) } catch let error as SavedFilterError { throw SavedFiltersStoreError.invalid(error) }
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try next.encoded().write(to: fileURL, options: [.atomic, .completeFileProtection])
        } catch {
            throw SavedFiltersStoreError.writeFailed
        }
        list = next
        return result
    }
}
