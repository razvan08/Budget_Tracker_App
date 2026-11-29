import SwiftUI

/// Rădăcina aplicației: tab „Tranzacții” + ecranul de diagnostic M0.
struct RootView: View {
    /// Înregistrarea lansării (contor M0) se face o singură dată, aici; `RootView` e creat o dată de `BudgetApp`.
    @State private var probe = ProbeStore.loadRegisteringLaunch()

    var body: some View {
        TabView {
            Tab("Tranzacții", systemImage: "list.bullet.rectangle") {
                TransactionsView()
            }
            Tab("Diagnostic", systemImage: "stethoscope") {
                ContentView(probe: $probe)
            }
        }
    }
}
