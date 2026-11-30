import SwiftData
import SwiftUI

/// Punct de intrare pentru gestionarea categoriilor și a comercianților.
struct ManageView: View {
    @Environment(AppLockController.self) private var appLock
    /// Valoarea afișată; resincronizată explicit cu `appLock.isEnabled` după fiecare încercare.
    @State private var lockOn = false

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                List {
                    NavigationLink {
                        ApplePaySetupView()
                    } label: {
                        Label("Automatizare Apple Pay", systemImage: "wave.3.right.circle")
                            .foregroundStyle(.white)
                    }
                    .listRowBackground(Color.white.opacity(0.08))

                    NavigationLink {
                        CategoriesView()
                    } label: {
                        Label("Categorii", systemImage: "square.grid.2x2")
                            .foregroundStyle(.white)
                    }
                    .listRowBackground(Color.white.opacity(0.08))

                    NavigationLink {
                        CategoryBudgetsView()
                    } label: {
                        Label("Bugete pe categorii", systemImage: "chart.bar.doc.horizontal")
                            .foregroundStyle(.white)
                    }
                    .listRowBackground(Color.white.opacity(0.08))

                    NavigationLink {
                        SubscriptionsView()
                    } label: {
                        Label("Abonamente", systemImage: "repeat.circle")
                            .foregroundStyle(.white)
                    }
                    .listRowBackground(Color.white.opacity(0.08))

                    NavigationLink {
                        BackupSettingsView()
                    } label: {
                        Label("Backup și restaurare", systemImage: "externaldrive.badge.timemachine")
                            .foregroundStyle(.white)
                    }
                    .listRowBackground(Color.white.opacity(0.08))

                    NavigationLink {
                        MerchantsView()
                    } label: {
                        Label("Comercianți", systemImage: "storefront")
                            .foregroundStyle(.white)
                    }
                    .listRowBackground(Color.white.opacity(0.08))

                    NavigationLink {
                        ProductsView()
                    } label: {
                        Label("Produse și prețuri", systemImage: "cart")
                            .foregroundStyle(.white)
                    }
                    .listRowBackground(Color.white.opacity(0.08))

                    Section {
                        Toggle(isOn: $lockOn) {
                            Label("Blocare cu Face ID", systemImage: "faceid")
                                .foregroundStyle(.white)
                        }
                        .disabled(!appLock.isAvailable && !appLock.isEnabled)
                        .listRowBackground(Color.white.opacity(0.08))
                        .onAppear { lockOn = appLock.isEnabled }
                        .onChange(of: appLock.isEnabled) { _, value in lockOn = value }
                        .onChange(of: lockOn) { _, value in
                            guard value != appLock.isEnabled else { return }
                            Task {
                                await appLock.setEnabled(value)
                                lockOn = appLock.isEnabled
                            }
                        }
                    } footer: {
                        if !appLock.isAvailable && !appLock.isEnabled {
                            Text("Setează un cod pe telefon ca să folosești blocarea")
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Gestionare")
        }
    }
}

#Preview("Gestionare") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let _ = ManagePreviewData.seed(container)
        ManageView().modelContainer(container).environment(AppLockController())
    }
}

/// Date sintetice pentru preview-urile din `Features/Manage`.
@MainActor
enum ManagePreviewData {
    struct Seeded {
        let food: BudgetCategory
        let groceries: BudgetCategory
        let merchant: BudgetMerchant
    }

    @discardableResult
    static func seed(_ container: ModelContainer) -> Seeded {
        let context = container.mainContext
        let food = BudgetCategory(
            name: "Mâncare", icon: "fork.knife", colorHex: "#B6FF3B", sortOrder: 0, isSystem: true)
        let groceries = BudgetCategory(
            name: "Alimente", icon: "cart", colorHex: "#2DFFA7", sortOrder: 0)
        let transport = BudgetCategory(
            name: "Transport", icon: "car", colorHex: "#00E5FF", sortOrder: 1, isSystem: true)
        let fun = BudgetCategory(
            name: "Distracție", icon: "gamecontroller", colorHex: "#FF3DF5", sortOrder: 2)
        for category in [food, groceries, transport, fun] { context.insert(category) }
        groceries.parent = food

        let mega = BudgetMerchant(canonicalName: "Magazin Test", aliases: ["MAGAZIN TEST SRL"])
        let bolt = BudgetMerchant(canonicalName: "Transport Demo")
        let cinema = BudgetMerchant(canonicalName: "Cinema City")
        for merchant in [mega, bolt, cinema] { context.insert(merchant) }
        mega.defaultCategory = groceries
        bolt.defaultCategory = transport

        for (minor, merchant, category) in [
            (4_599, mega, groceries), (2_150, mega, groceries), (1_250, bolt, transport),
        ] as [(Int64, BudgetMerchant, BudgetCategory)] {
            let tx = BudgetTransaction(amountMinor: minor, date: Date(), rawMerchant: merchant.canonicalName)
            context.insert(tx)
            tx.merchant = merchant
            tx.category = category
        }
        try? context.save()
        return Seeded(food: food, groceries: groceries, merchant: mega)
    }
}
