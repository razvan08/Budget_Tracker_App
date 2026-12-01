import BudgetCore
import SwiftData
import SwiftUI

/// Ecranul „Acasă”: inelul bugetului lunii curente + indicatori + editorul limitei.
struct DashboardView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = DashboardModel()
    @State private var showEditor = false
    @State private var savedTick = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 240

    /// Începutul lunii curente; schimbat la revenirea în prim-plan, ca semnalul să urmărească luna nouă.
    @State private var monthStart = DashboardView.currentMonthStart()
    /// Semnal de reîncărcare citit din `DashboardSignatureProbe` (doar tranzacțiile lunii curente).
    @State private var signature = DashboardSignature()

    static func currentMonthStart(now: Date = .now) -> Date {
        MonthPeriod(containing: now, calendar: .current).start
    }

    var body: some View {
        withLifecycle(navigationContent)
            .background { DashboardSignatureProbe(monthStart: monthStart, signature: $signature).id(monthStart) }
            .haptic(.success, trigger: savedTick)
            .haptic(.warning, trigger: isOverBudget, condition: Self.becameOverBudget)
            .sheet(isPresented: $showEditor) { editorSheet }
    }

    private var navigationContent: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                ScrollView {
                    content.padding(Spacing.l)
                }
            }
            .navigationTitle("Acasă")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Buget", systemImage: "slider.horizontal.3") { showEditor = true }
                        .disabled(model.summary == nil)
                }
            }
        }
    }

    private var content: some View {
        VStack(spacing: Spacing.l) {
            if let error = model.loadError {
                Text(error).foregroundStyle(Neon.red)
            }
            if let summary = model.summary {
                if summary.limit != nil {
                    heroCard(summary)
                } else {
                    emptyCard
                }
                statsCard(summary)
                CategoryBudgetsEntryCard(refresh: signature)
                SpendingEntryCard(refresh: signature)
                TrendsEntryCard()
            }
        }
    }

    private func withLifecycle<V: View>(_ view: V) -> some View {
        view
            .onAppear { reload() }
            .onChange(of: signature) { reload() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    monthStart = Self.currentMonthStart()
                    reload()
                }
            }
    }

    private var editorSheet: some View {
        BudgetEditorSheet(
            monthKey: model.summary?.monthKey ?? "",
            recurring: model.recurringLimit,
            monthOverride: model.monthOverrideLimit
        ) {
            reload()
            savedTick += 1
        }
    }

    private func reload() {
        model.reload(context: context)
    }

    /// Haptic doar la trecerea din „în buget” în „depășit” (nu la prima încărcare, când `old == nil`).
    private static func becameOverBudget(_ old: Bool?, _ new: Bool?) -> Bool {
        old == false && new == true
    }

    /// `nil` până la prima încărcare, ca haptic-ul să nu se declanșeze la reload-ul inițial.
    private var isOverBudget: Bool? {
        model.summary.map { ($0.remaining?.minorUnits ?? 0) < 0 }
    }

    // MARK: - Carduri

    @ViewBuilder
    private func heroCard(_ summary: MonthlyBudgetSummary) -> some View {
        if let limit = summary.limit, let remaining = summary.remaining {
            GlassCard {
                BudgetRing(
                    progress: Self.displayProgress(summary.progress), lineWidth: 18,
                    accessibilityValueText: BudgetAccessibility.value(
                        progress: Self.displayProgress(summary.progress), remaining: remaining)
                ) {
                    ringCenter(remaining: remaining, limit: limit)
                }
                .frame(width: ringSize, height: ringSize)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func ringCenter(remaining: Money, limit: Money) -> some View {
        VStack(spacing: Spacing.xs) {
            if remaining.minorUnits < 0 {
                Label("Depășit cu \(MoneyFormatter.format(Money(minorUnits: -remaining.minorUnits, currency: remaining.currency)))", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                    .foregroundStyle(Neon.red)
                    .multilineTextAlignment(.center)
            } else {
                AmountText(money: remaining, size: 30).foregroundStyle(.white)
            }
            Text("din \(MoneyFormatter.format(limit))")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
        }
        .padding(.horizontal, Spacing.xl)
    }

    private var emptyCard: some View {
        GlassCard {
            VStack(spacing: Spacing.m) {
                EmptyState(
                    symbol: "target",
                    title: String(localized: "Setează un buget lunar"),
                    message: String(localized: "Stabilește o limită ca să vezi cât mai poți cheltui."))
                Button("Setează buget") { showEditor = true }
                    .buttonStyle(.glassProminent)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func statsCard(_ summary: MonthlyBudgetSummary) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                if let safe = summary.safeToSpendToday {
                    statRow("Poți cheltui azi", safe)
                }
                projectionRow(summary.projectedMonthEnd)
                if let overrun = summary.projectedOverrun {
                    Label("Vei depăși cu \(MoneyFormatter.format(overrun))", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Neon.amber)
                }
                statRow("Cheltuit luna asta", summary.spent)
                Text(Self.daysText(summary.daysRemaining))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
    }

    /// Proiecția de final de lună: sumă după `BudgetMath.projectionMinimumDays` zile, altfel „Din ziua N”.
    private func projectionRow(_ projected: Money?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if let projected {
                statRow("Proiecție final de lună", projected)
            } else {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
                    : AnyLayout(HStackLayout(spacing: Spacing.m))
                layout {
                    Text("Proiecție final de lună").foregroundStyle(.white.opacity(0.85))
                    if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: Spacing.m) }
                    Text("Din ziua \(BudgetMath.projectionMinimumDays)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .accessibilityElement(children: .combine)
            }
            Text("Cât vei cheltui până la final de lună dacă păstrezi ritmul de până acum (abonamentele se adună o singură dată).")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    private func statRow(_ title: LocalizedStringKey, _ money: Money) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(spacing: Spacing.m))
        return layout {
            Text(title).foregroundStyle(.white.opacity(0.85))
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: Spacing.m) }
            AmountText(money: money, size: 20).foregroundStyle(.white)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Afișare

    /// Decimal → Double doar pentru inel (raport, nu bani); minim 0.
    private static func displayProgress(_ progress: Decimal?) -> Double {
        guard let progress else { return 0 }
        return max(0, NSDecimalNumber(decimal: progress).doubleValue)
    }

    private static func daysText(_ days: Int) -> String {
        days == 1 ? String(localized: "1 zi rămasă") : String(localized: "\(days) zile rămase")
    }
}

/// Amprenta tranzacțiilor lunii curente: se schimbă la adăugare/ștergere/editare (sumă, dată, status, categorie).
struct DashboardSignature: Equatable {
    var count = 0
    var sum: Int64 = 0
    var confirmed = 0
    var dates: Int64 = 0
    /// Recategorizarea schimbă defalcarea pe categorii (cardul „Pe categorii”).
    var categories = 0
}

/// Ține `@Query` doar pe luna curentă (nu pe toate tranzacțiile) și publică amprenta lor.
/// Cardurile din „Acasă” depind exclusiv de luna curentă, deci rezultatul vizibil e neschimbat.
private struct DashboardSignatureProbe: View {
    @Query private var transactions: [BudgetTransaction]
    @Binding var signature: DashboardSignature

    init(monthStart: Date, signature: Binding<DashboardSignature>) {
        let start = monthStart
        let end = Calendar.current.date(byAdding: .month, value: 1, to: start) ?? .distantFuture
        _transactions = Query(filter: #Predicate<BudgetTransaction> { $0.date >= start && $0.date < end })
        _signature = signature
    }

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onAppear { publish() }
            .onChange(of: current) { publish() }
    }

    private var current: DashboardSignature {
        let confirmedRaw = TransactionStatus.confirmed.rawValue
        var result = DashboardSignature()
        for tx in transactions {
            result.count += 1
            result.dates &+= Int64(tx.date.timeIntervalSince1970)
            result.categories = result.categories &+ (tx.category?.id.hashValue ?? 0)
            if tx.statusRaw == confirmedRaw {
                result.confirmed += 1
                result.sum &+= tx.amountBaseMinor
            }
        }
        return result
    }

    private func publish() {
        let value = current
        if value != signature { signature = value }
    }
}

/// Date sintetice pentru preview-uri.
@MainActor
enum DashboardPreviewData {
    static func container(limitMinor: Int64?, spentMinor: [Int64]) -> ModelContainer? {
        guard let container = try? PersistenceController.makeContainer(inMemory: true) else { return nil }
        let context = container.mainContext
        if let limitMinor {
            try? BudgetStore(context: context).setRecurringTotal(Money(minorUnits: limitMinor))
        }
        for minor in spentMinor { context.insert(BudgetTransaction(amountMinor: minor, date: .now)) }
        try? context.save()
        return container
    }
}

#Preview("Acasă — în buget") {
    if let container = DashboardPreviewData.container(limitMinor: 300_000, spentMinor: [45_000, 82_550]) {
        DashboardView().modelContainer(container)
    }
}

#Preview("Acasă — depășit") {
    if let container = DashboardPreviewData.container(limitMinor: 100_000, spentMinor: [90_000, 45_000]) {
        DashboardView().modelContainer(container)
    }
}

#Preview("Acasă — fără buget") {
    if let container = DashboardPreviewData.container(limitMinor: nil, spentMinor: [45_000]) {
        DashboardView().modelContainer(container)
    }
}
