import SwiftUI

/// Rădăcina aplicației: tab „Tranzacții” + ecranul de diagnostic M0.
struct RootView: View {
    /// Înregistrarea lansării (contor M0) se face o singură dată, aici; `RootView` e creat o dată de `BudgetApp`.
    @State private var probe = ProbeStore.loadRegisteringLaunch()

    @State private var router = AppRouter.shared

    var body: some View {
        TabView(selection: $router.selectedTab) {
            Tab("Tranzacții", systemImage: "list.bullet.rectangle", value: AppTab.transactions) {
                TransactionsView()
            }
            Tab("Gestionare", systemImage: "square.grid.2x2", value: AppTab.manage) {
                ManageView()
            }
            Tab("Diagnostic", systemImage: "stethoscope", value: AppTab.diagnostic) {
                ContentView(probe: $probe)
            }
        }
    }
}
