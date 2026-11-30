import Foundation
import SwiftData

/// Un singur `ModelContainer` pe proces. App-ul și App Intents rulează în același proces, iar două
/// containere pe același store sunt interzise. Se deschide lazy; se păstrează în cache DOAR la succes,
/// deci un eșec (ex. telefon blocat, migrare eșuată) poate fi reîncercat.
@MainActor
enum SharedModelContainer {
    private static var cached: ModelContainer?

    static func container() throws -> ModelContainer {
        if let cached { return cached }
        let opened = try PersistenceController.openStore()
        cached = opened
        WidgetSnapshotService.shared.startObserving(container: opened)
        WidgetSnapshotService.shared.refreshNow(context: opened.mainContext)
        return opened
    }
}
