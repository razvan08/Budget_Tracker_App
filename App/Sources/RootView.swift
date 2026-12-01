import SwiftData
import SwiftUI

/// Rădăcina aplicației: taburile „Acasă”, „Tranzacții” + ecranul de diagnostic M0.
struct RootView: View {
    /// Înregistrarea lansării (contor M0) se face o singură dată, aici; `RootView` e creat o dată de `BudgetApp`.
    @State private var probe = ProbeStore.loadRegisteringLaunch()

    @State private var router = AppRouter.shared
    /// Instanță unică a blocării; ManageView o primește prin `.environment`.
    @State private var appLock = AppLockController()
    /// Adevărat după `.background`, ca doar o revenire reală să pornească Face ID automat
    /// (nu și revenirea din prompt sau din centrul de notificări).
    /// Inițial `true`: la pornirea la rece, prima trecere la `.active` cere automat autentificarea.
    @State private var returningFromBackground = true
    /// Fereastra UIKit care ține scutul și ecranul de blocare deasupra sheet-urilor.
    @State private var secureOverlay = SecureOverlayController()
    /// Face ID automat în curs (cu întârzierea lui); anulat la `.inactive`/`.background` și înainte de unul nou.
    @State private var autoUnlockTask: Task<Void, Never>?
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
        .environment(appLock)
        .accessibilityHidden(overlay != .none)
        .haptic(.success, trigger: appLock.isLocked) { old, new in old && !new }
        .onChange(of: appLock.isLocked) { _, _ in updateOverlay(scenePhase) }
        .onAppear { updateOverlay(scenePhase) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .inactive:
                autoUnlockTask?.cancel()
                autoUnlockTask = nil
            case .background:
                autoUnlockTask?.cancel()
                autoUnlockTask = nil
                appLock.didEnterBackground()
                returningFromBackground = true
                WidgetSnapshotService.shared.refreshNow(context: modelContext)
            case .active:
                appLock.didBecomeActive()
                if appLock.isLocked, returningFromBackground {
                    autoUnlockTask?.cancel()
                    let lock = appLock
                    autoUnlockTask = Task { await lock.autoUnlock() }
                }
                returningFromBackground = false
            default:
                break
            }
            // Sincron, după actualizarea stării: scutul trebuie să existe înainte de snapshot.
            updateOverlay(phase)
        }
        // Sugestii de categorie on-device pentru „De verificat”; la deschidere și la revenirea în foreground.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            // Luna/ziua s-au putut schimba de la ultima scriere a snapshot-ului (ADR-0003).
            // Abonamente auto-înregistrate (ADR-0005): best-effort, idempotent; înaintea snapshot-ului widget.
            let now = Date.now
            let applied = RecurringAutoLogRunner.applyData(context: modelContext, now: now)
            WidgetSnapshotService.shared.refreshNow(context: modelContext)
            await PendingAutoCategorizer.run(container: modelContext.container)
            await BudgetAlertService.evaluate(container: modelContext.container)
            // Backup săptămânal: tăcut; rezultatul se înregistrează în settings (vizibil în „Backup și restaurare”).
            _ = await AutoBackupService().runIfDue(context: modelContext)
            // Ultimul: așteptările din UNUserNotificationCenter nu întârzie widget-ul / categorizarea.
            await RecurringAutoLogRunner.syncNotifications(created: applied.created, context: modelContext, now: now)
        }
        // Imagini de bonuri rămase orfane (anulări, crash-uri): se șterg o dată la pornire.
        .task { sweepReceiptImages() }
    }

    private func updateOverlay(_ phase: ScenePhase) {
        secureOverlay.update(
            LockOverlay.resolve(scenePhase: phase, isLocked: appLock.isLocked), appLock: appLock)
    }

    private var overlay: LockOverlay {
        LockOverlay.resolve(scenePhase: scenePhase, isLocked: appLock.isLocked)
    }

    /// Dacă citirea eșuează nu ștergem nimic (un set gol ar șterge toate imaginile).
    private func sweepReceiptImages() {
        guard let receipts = try? modelContext.fetch(FetchDescriptor<BudgetReceipt>()) else { return }
        let names = Set(receipts.compactMap(\.imageFileName))
        ReceiptImageStore().sweepOrphans(keeping: names)
    }
}
