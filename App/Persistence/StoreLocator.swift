import Foundation

/// Singurul loc din care se deschide store-ul SwiftData (container App Group).
enum StoreLocator {
    static let fileName = "Budget.store"

    /// `<AppGroup>/Library/Application Support/Budget.store`
    static var storeURL: URL { storeURL(in: AppGroup.storageDirectory) }

    static func storeURL(in directory: URL) -> URL {
        directory.appending(path: fileName, directoryHint: .notDirectory)
    }
}
