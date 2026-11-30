import SwiftData
import SwiftUI

/// Rădăcina aplicației: taburile „Acasă”, „Tranzacții” + ecranul de diagnostic M0.
struct RootView: View {
    /// Înregistrarea lansării (contor M0) se face o singură dată, aici; `RootView` e creat o dată de `BudgetApp`.
    @State private var probe = ProbeStore.loadRegisteringLaunch()

    @State private var router = AppRouter.shared
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $router.selectedTab) {
            Tab("Acasă", systemImage: "house", value: AppTab.dashboard) {
                DashboardView()
            }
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
        // Sugestii de categorie on-device pentru „De verificat”; la deschidere și la revenirea în foreground.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await PendingAutoCategorizer.run(container: modelContext.container)
            await BudgetAlertService.evaluate(container: modelContext.container)
            // Backup săptămânal: tăcut; rezultatul se înregistrează în settings (vizibil în „Backup și restaurare”).
            _ = await AutoBackupService().runIfDue(context: modelContext)
        }
        // Imagini de bonuri rămase orfane (anulări, crash-uri): se șterg o dată la pornire.
        .task { sweepReceiptImages() }
    }

    /// Dacă citirea eșuează nu ștergem nimic (un set gol ar șterge toate imaginile).
    private func sweepReceiptImages() {
        guard let receipts = try? modelContext.fetch(FetchDescriptor<BudgetReceipt>()) else { return }
        let names = Set(receipts.compactMap(\.imageFileName))
        ReceiptImageStore().sweepOrphans(keeping: names)
    }
}
