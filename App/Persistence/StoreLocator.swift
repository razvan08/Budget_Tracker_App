import Foundation

/// Singurul loc din care se deschide store-ul SwiftData (container App Group).
enum StoreLocator {
    static let fileName = "Budget.store"

    /// `<AppGroup>/Library/Application Support/Budget.store`
    static var storeURL: URL { storeURL(in: AppGroup.storageDirectory) }

    static func storeURL(in directory: URL) -> URL {
        directory.appending(path: fileName, directoryHint: .notDirectory)
    }

    /// Creează directorul (dacă lipsește) cu `completeUntilFirstUserAuthentication`: widget-urile și
    /// intent-urile trebuie să-l poată citi în background, după primul unlock (aceeași politică ca `UpdateProbe`).
    /// Store-ul rămâne în backup-ul dispozitivului: NU se setează `isExcludedFromBackup`.
    /// Dacă `url` există ca fișier, `createDirectory` aruncă eroare; setarea clasei pe un director deja
    /// existent e best-effort (fișierele din el își păstrează clasa).
    static func ensureDirectory(_ url: URL, fileManager: FileManager = .default) throws {
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true, attributes: attributes)
        try? fileManager.setAttributes(attributes, ofItemAtPath: url.path)
    }
}
