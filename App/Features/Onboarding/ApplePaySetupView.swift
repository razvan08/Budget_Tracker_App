import AppIntents
import BudgetCore
import SwiftData
import SwiftUI
import UserNotifications

/// Ghid pas cu pas pentru automatizarea Apple Pay din Scurtături (acțiunea „Înregistrează plată”).
struct ApplePaySetupView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Query(ApplePayQuery.latest) private var latest: [BudgetTransaction]
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined

    private static let steps: [LocalizedStringKey] = [
        "Deschide aplicația **Scurtături** → tab-ul **Automatizare** → **+** (sau „Automatizare nouă”).",
        "Alege **Tranzacție** (Wallet), selectează cardurile tale și lasă bifat „Când ating”.",
        "Alege **Rulează imediat** (și, opțional, dezactivează „Notifică la rulare”), apoi **Înainte**.",
        "**Automatizare nouă goală** → **Adaugă acțiune** → caută „Buget” → **Înregistrează plată**.",
        "Atinge **Sumă** → **Intrare scurtătură** → **Sumă**. La fel: **Comerciant** → **Comerciant**, **Card** → **Nume** (sau **Card**).",
        "Gata: la următoarea plată cu Apple Pay, tranzacția apare în Buget.",
    ]

    var body: some View {
        ZStack {
            NeonBackground().ignoresSafeArea()
            ScrollView {
                GlassEffectContainer(spacing: Spacing.l) {
                    VStack(spacing: Spacing.l) {
                        Text("Înregistrează automat plățile Apple Pay cu o automatizare din Scurtături. Durează un minut.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.8))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, text in
                            stepCard(number: index + 1, text: text)
                        }
                        ShortcutsLink()
                            .shortcutsLinkStyle(.automaticOutline)
                            .frame(maxWidth: .infinity, alignment: .center)
                        verificationCard
                        notificationsCard
                        Text("Totul rămâne pe telefon. Aplicația nu se conectează la internet.")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                    .padding(Spacing.l)
                }
            }
        }
        .navigationTitle("Automatizare Apple Pay")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) {
            if scenePhase == .active { notificationStatus = await TransactionNotifier.authorizationStatus() }
        }
    }

    private var notificationsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Notificări").font(.headline).foregroundStyle(.white)
                Text("Primești o confirmare după fiecare plată și poți alege categoria direct din notificare.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                switch notificationStatus {
                case .notDetermined:
                    Button("Activează notificările") {
                        Task {
                            await TransactionNotifier.requestAuthorization()
                            notificationStatus = await TransactionNotifier.authorizationStatus()
                        }
                    }
                    .buttonStyle(.glassProminent)
                case .denied:
                    Text("Le poți activa din Configurări → Buget → Notificări")
                        .font(.footnote).foregroundStyle(Neon.amber)
                        .fixedSize(horizontal: false, vertical: true)
                default:
                    Label("Notificări active", systemImage: "checkmark.circle.fill")
                        .font(.subheadline).foregroundStyle(Neon.lime)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func stepCard(number: Int, text: LocalizedStringKey) -> some View {
        GlassCard {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                Text("\(number)")
                    .font(.title3.weight(.heavy).monospacedDigit())
                    .foregroundStyle(Neon.cyan)
                    .accessibilityLabel(Text("Pasul \(number)"))
                Text(text)
                    .font(.body)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var verificationCard: some View {
        let detected = latest.first
        return GlassCard(tint: detected == nil ? Neon.amber : Neon.lime) {
            HStack(spacing: Spacing.m) {
                Circle()
                    .fill(detected == nil ? Neon.amber : Neon.lime)
                    .frame(width: 10, height: 10)
                    .shadow(color: (detected == nil ? Neon.amber : Neon.lime).opacity(0.9), radius: 6)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Verificare").font(.headline).foregroundStyle(.white)
                    Text(statusText(detected))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .animation(reduceMotion ? nil : Motion.standard, value: detected?.id)
    }

    private func statusText(_ tx: BudgetTransaction?) -> String {
        guard let tx else { return String(localized: "Încă nicio plată detectată") }
        let when = tx.date.formatted(
            Date.RelativeFormatStyle(
                presentation: .named, unitsStyle: .wide))
        let amount = MoneyFormatter.format(
            Money(minorUnits: tx.amountMinor, currency: Currency(rawValue: tx.currency)))
        return String(localized: "Ultima plată detectată: \(when) · \(amount)")
    }
}

/// Descriptor comun pentru „ultima tranzacție Apple Pay” (valoarea raw = `TransactionSource.applePay.rawValue`).
enum ApplePayQuery {
    static var latest: FetchDescriptor<BudgetTransaction> {
        let raw = TransactionSource.applePay.rawValue
        var descriptor = FetchDescriptor<BudgetTransaction>(
            predicate: #Predicate { $0.sourceRaw == raw },
            sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 1
        return descriptor
    }
}

/// Card închidere-abil din lista de tranzacții: apare doar fără nicio plată Apple Pay și dacă nu a fost închis.
struct ApplePayPromptCard: View {
    @AppStorage("onboarding.applePayCardDismissed") private var dismissed = false
    @Query(ApplePayQuery.latest) private var latest: [BudgetTransaction]

    var body: some View {
        if !dismissed && latest.isEmpty {
            GlassCard(tint: Neon.cyan) {
                HStack(alignment: .top, spacing: Spacing.m) {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        Text("Înregistrează automat plățile Apple Pay")
                            .font(.headline).foregroundStyle(.white)
                        NavigationLink {
                            ApplePaySetupView()
                        } label: {
                            Text("Configurează")
                        }
                        .buttonStyle(.glassProminent)
                    }
                    Spacer(minLength: 0)
                    Button { dismissed = true } label: {
                        Image(systemName: "xmark").font(.body.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.8))
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(String(localized: "Închide"))
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.s)
        }
    }
}

#Preview("Ghid Apple Pay") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let _ = ManagePreviewData.seed(container)
        NavigationStack { ApplePaySetupView() }.modelContainer(container)
    }
}
