import SwiftData
import SwiftUI

@main
struct BudgetApp: App {
    @State private var store = StoreState.open()

    var body: some Scene {
        WindowGroup {
            Group {
                switch store {
                case .ready(let container):
                    ContentView()
                        .modelContainer(container)
                case .failed(let message):
                    StoreErrorView(message: message) { store = StoreState.open() }
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}

/// Starea store-ului la pornire. La eroare NU se creează un store gol și nu se șterge nimic:
/// utilizatorul vede un ecran blocant; dacă a început o migrare, există un snapshot în `Snapshots/`.
enum StoreState {
    case ready(ModelContainer)
    case failed(String)

    @MainActor
    static func open() -> StoreState {
        do {
            return .ready(try PersistenceController.openStore())
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
