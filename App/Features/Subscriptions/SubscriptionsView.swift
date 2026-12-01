import BudgetCore
import SwiftData
import SwiftUI

/// Abonamentele: cost lunar, calendar 30 de zile, confirmate și sugestii detectate.
struct SubscriptionsView: View {
    @Environment(\.modelContext) private var context
    @State private var model = SubscriptionsModel()
    @State private var pendingDelete: RecurringRuleItem?
    @State private var autoLog = RecurringAutoLogger.isEnabled()

    /// Culoare stabilă când cheia comerciantului nu e un UUID valid.
    private static let fallbackColorID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    var body: some View {
        ZStack {
            NeonBackground().ignoresSafeArea()
            content
        }
        .navigationTitle("Abonamente")
        .onAppear { model.reload(context: context) }
        .haptic(.success, trigger: model.confirmTick)
        .confirmationDialog(
            "Ștergi abonamentul?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Șterge", role: .destructive) {
                if let rule = pendingDelete { model.delete(rule, context: context) }
                pendingDelete = nil
            }
            Button("Anulează", role: .cancel) { pendingDelete = nil }
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.confirmed.isEmpty && model.suggestions.isEmpty && model.errorMessage == nil {
            EmptyState(
                symbol: "repeat.circle",
                title: String(localized: "Niciun abonament"),
                message: String(localized: "Nu am detectat plăți recurente încă. Pe măsură ce adaugi tranzacții, apar aici."))
        } else {
            list
        }
    }

    private var list: some View {
        List {
            if let error = model.errorMessage {
                Text(error).foregroundStyle(Neon.red).listRowBackground(Color.clear)
            }
            costSection
            autoLogSection
            calendarSection
            confirmedSection
            suggestionsSection
        }
        .scrollContentBackground(.hidden)
    }

    private var costSection: some View {
        Section {
            GlassCard(tint: Neon.cyan) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Cost lunar estimat").font(.subheadline).foregroundStyle(.white.opacity(0.75))
                    AmountText(money: model.monthlyCost).foregroundStyle(.white)
                }
            }
            .accessibilityElement(children: .combine)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    private var autoLogSection: some View {
        Section {
            Toggle(isOn: $autoLog) {
                Label("Înregistrează automat abonamentele", systemImage: "bell.badge")
                    .foregroundStyle(.white)
            }
            .listRowBackground(rowBackground)
            .onChange(of: autoLog) { _, value in
                guard value != RecurringAutoLogger.isEnabled() else { return }
                RecurringAutoLogger.setEnabled(value)
                RecurringAutoLogRunner.run(context: context, now: .now)
                model.reload(context: context)
            }
        } footer: {
            Text("În ziua plății primești o notificare și cheltuiala apare în așteptare. Pentru abonamentele trase direct de pe card.")
        }
    }

    private var calendarSection: some View {
        Section("Următoarele 30 de zile") {
            if model.calendarDays.isEmpty {
                Text("Nicio plată în următoarele 30 de zile")
                    .foregroundStyle(.white.opacity(0.75))
                    .listRowBackground(rowBackground)
            }
            ForEach(model.calendarDays) { day in
                VStack(alignment: .leading, spacing: Spacing.s) {
                    HStack {
                        Text(Self.dayText(day.day)).font(.subheadline.weight(.bold)).foregroundStyle(Neon.cyan)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text(MoneyFormatter.format(day.total))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    ForEach(day.payments) { payment in
                        HStack {
                            Text(payment.merchantName ?? Self.unknownName).foregroundStyle(.white.opacity(0.85))
                            Spacer()
                            Text(MoneyFormatter.format(payment.amount))
                                .monospacedDigit().foregroundStyle(.white.opacity(0.85))
                        }
                        .font(.footnote)
                    }
                }
                .accessibilityElement(children: .combine)
                .listRowBackground(rowBackground)
            }
        }
    }

    @ViewBuilder
    private var confirmedSection: some View {
        if !model.confirmed.isEmpty {
            Section("Confirmate") {
                ForEach(model.confirmed) { rule in
                    SubscriptionRow(
                        name: rule.merchantName ?? Self.unknownName,
                        color: Neon.color(forCategory: rule.merchantID ?? rule.id, hex: nil),
                        subtitle: Self.subtitle(cadence: rule.cadence, date: rule.nextDate),
                        amount: rule.expectedAmount)
                    .listRowBackground(rowBackground)
                    .accessibilityAction(named: Text("Șterge")) { pendingDelete = rule }
                    .swipeActions(edge: .trailing) {
                        Button("Șterge", systemImage: "trash", role: .destructive) {
                            pendingDelete = rule
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var suggestionsSection: some View {
        if !model.suggestions.isEmpty {
            Section("Sugestii") {
                ForEach(model.suggestions) { candidate in
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        SubscriptionRow(
                            name: candidate.merchantName ?? Self.unknownName,
                            color: Neon.color(forCategory: UUID(uuidString: candidate.merchantKey) ?? Self.fallbackColorID, hex: nil),
                            subtitle: Self.subtitle(cadence: RecurrenceCadence(rawValue: candidate.cadence.rawValue) ?? .monthly, date: candidate.nextDate),
                            amount: candidate.typicalAmount)
                        HStack(spacing: Spacing.s) {
                            let who = candidate.merchantName ?? Self.unknownName
                            Button("Confirmă") { model.confirm(candidate, context: context) }
                                .buttonStyle(.glassProminent)
                                .accessibilityLabel(String(localized: "Confirmă abonamentul \(who)"))
                            Button("Nu e abonament") { model.dismiss(candidate, context: context) }
                                .buttonStyle(.glass)
                                .accessibilityLabel(String(localized: "\(who) nu e abonament"))
                        }
                        .controlSize(.small)
                    }
                    .listRowBackground(rowBackground)
                }
            }
        }
    }

    private var rowBackground: Color { Color.white.opacity(0.08) }

    private static var unknownName: String { String(localized: "Necunoscut") }

    private static func dayText(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: "ro_RO")))
    }

    private static func subtitle(cadence: RecurrenceCadence, date: Date) -> String {
        let label: String
        switch cadence {
        case .weekly: label = String(localized: "Săptămânal")
        case .biweekly: label = String(localized: "La 2 săptămâni")
        case .monthly: label = String(localized: "Lunar")
        case .quarterly: label = String(localized: "Trimestrial")
        case .yearly: label = String(localized: "Anual")
        }
        let next = dayText(date)
        return String(localized: "\(label) · următoarea: \(next)")
    }
}

/// Un rând de abonament: avatar, nume, cadență + dată, sumă.
private struct SubscriptionRow: View {
    var name: String
    var color: Color
    var subtitle: String
    var amount: Money

    var body: some View {
        HStack(spacing: Spacing.m) {
            MerchantAvatar(name: name, color: color, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline).foregroundStyle(.white)
                Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.75))
            }
            Spacer(minLength: Spacing.s)
            Text(MoneyFormatter.format(amount))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Abonamente") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let _ = SubscriptionsPreviewData.seed(container)
        NavigationStack { SubscriptionsView() }.modelContainer(container)
    }
}

/// Date sintetice (comercianți inventați): unul confirmat, unul doar detectat.
@MainActor
enum SubscriptionsPreviewData {
    static func seed(_ container: ModelContainer) {
        let context = container.mainContext
        let calendar = Calendar.current
        let streaming = BudgetMerchant(canonicalName: "StreamFlix")
        let gym = BudgetMerchant(canonicalName: "Sala Atlas")
        context.insert(streaming)
        context.insert(gym)
        for (merchant, minor) in [(streaming, Int64(4_999)), (gym, Int64(15_000))] {
            for i in 1...5 {
                let when = calendar.date(byAdding: .month, value: -i, to: .now) ?? .now
                let tx = BudgetTransaction(amountMinor: minor, date: when)
                context.insert(tx)
                tx.merchant = merchant
            }
        }
        try? context.save()
        let store = RecurringStore(context: context)
        let observations = (try? store.observations(asOf: .now, calendar: calendar)) ?? []
        let found = RecurrenceDetector.detect(observations, asOf: .now, calendar: calendar)
        if let first = found.first(where: { $0.merchantKey == streaming.id.uuidString }) {
            try? store.confirm(first)
        }
    }
}
