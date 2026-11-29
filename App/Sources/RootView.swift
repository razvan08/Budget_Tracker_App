import SwiftUI

/// Rădăcina aplicației: tab „Tranzacții” + ecranul de diagnostic M0.
struct RootView: View {
    var body: some View {
        TabView {
            Tab("Tranzacții", systemImage: "list.bullet.rectangle") {
                TransactionsView()
            }
            Tab("Diagnostic", systemImage: "stethoscope") {
                ContentView()
            }
        }
    }
}
