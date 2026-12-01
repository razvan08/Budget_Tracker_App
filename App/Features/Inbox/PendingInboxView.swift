import BudgetCore
import SwiftData
import SwiftUI

/// Inbox „De verificat”: tranzacțiile `pending` create automat (Apple Pay) care așteaptă categorie / sumă.
struct PendingInboxView: View {
    @Environment(\.modelContext) private var context
    @Query(PendingInboxStore.pendingDescriptor) private var pending: [BudgetTransaction]

    @State private var categorizing: BudgetTransaction?
    @State private var editAfterSheet: BudgetTransaction?
    @State private var editing: BudgetTransaction?
    @State private var pendingDelete: BudgetTransaction?
    @State private var errorMessage: String?
    @State private var toast: String?
    @State private var successTick = 0
    @State private var deleteTick = 0

    private var store: PendingInboxStore { PendingInboxStore(context: context) }
    private var readyCount: Int { pending.filter { store.canConfirm($0) }.count }

    var body: some View {
        ZStack {
            NeonBackground().ignoresSafeArea()
            if pending.isEmpty {
                EmptyState(
                    symbol: "checkmark.seal",
                    title: String(localized: "Nimic de verificat"),
                    message: String(localized: "Plățile înregistrate automat care au nevoie de o verificare apar aici."))
            } else {
                list
            }
        }
        .navigationTitle("De verificat")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if readyCount > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Confirmă tot (\(readyCount))") { confirmAll() }
                }
            }
        }
        .overlay(alignment: .bottom) { toastView }
        .sheet(item: $categorizing, onDismiss: {
            if let tx = editAfterSheet { editing = tx; editAfterSheet = nil }
        }) { tx in
            PendingCategorySheet(transaction: tx) { editAfterSheet = tx }
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $editing) { tx in AddExpenseView(editing: tx) }
        .alert(
            "Ceva nu a mers",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
        ) {
            Button("Închide", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .confirmationDialog(
            "Ștergi această cheltuială?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Șterge", role: .destructive) {
                if let tx = pendingDelete { perform({ try store.delete(tx) }, onSuccess: { deleteTick += 1 }) }
                pendingDelete = nil
            }
            Button("Anulează", role: .cancel) { pendingDelete = nil }
        }
        .task(id: toast) {
            guard toast != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            toast = nil
        }
        .haptic(.success, trigger: successTick)
        .haptic(.warning, trigger: deleteTick)
    }

    private var list: some View {
        List {
            ForEach(pending, id: \.id) { tx in
                let ready = store.canConfirm(tx)
                Button { categorizing = tx } label: { PendingRow(transaction: tx) }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(
                        top: Spacing.xs, leading: Spacing.l, bottom: Spacing.xs, trailing: Spacing.l))
                    .swipeActions(edge: .leading, allowsFullSwipe: ready) {
                        if ready {
                            Button { confirm(tx) } label: { Label("Confirmă", systemImage: "checkmark") }
                                .tint(Neon.lime)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) { pendingDelete = tx } label: {
                            Label("Șterge", systemImage: "trash")
                        }
                    }
                    .accessibilityAction(named: Text("Alege categoria")) { categorizing = tx }
                    .accessibilityAction(named: Text("Șterge")) { pendingDelete = tx }
                    .accessibilityActions {
                        if ready { Button("Confirmă") { confirm(tx) } }
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder private var toastView: some View {
        if let toast {
            Text(toast)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.m)
                .glassEffect(.regular, in: .capsule)
                .padding(.bottom, Spacing.xl)
                .transition(.opacity)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private func confirm(_ tx: BudgetTransaction) {
        perform({ try store.confirm(tx) }, onSuccess: { successTick += 1 })
    }

    private func confirmAll() {
        do {
            let n = try store.confirmAllReady()
            toast = String(localized: "\(n) confirmate")
            successTick += 1
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    private func perform(_ action: () throws -> Void, onSuccess: () -> Void) {
        do {
            try action()
            onSuccess()
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    static func message(for error: Error) -> String {
        guard let e = error as? PendingInboxError else { return ManageErrorText.message(for: error) }
        switch e {
        case .missingAmount: return String(localized: "Suma nu a fost citită. Editează cheltuiala și introdu suma.")
        case .missingCategory: return String(localized: "Alege mai întâi o categorie.")
        case .categoryNotFound: return String(localized: "Categoria aleasă nu mai există.")
        }
    }
}

/// Un rând din inbox: avatar, comerciant, sumă / „Sumă necitită”, dată, card și motivul verificării.
private struct PendingRow: View {
    let transaction: BudgetTransaction

    var body: some View {
        let name = displayName
        let amount = amountText
        let reason = reasonText
        let date = transaction.date.formatted(
            .dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "ro_RO")))
        let isSubscription = PendingRowInfo.isSubscription(transaction)
        let note = PendingRowInfo.note(transaction)
        let meta = [date, transaction.cardLabel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")

        HStack(spacing: Spacing.m) {
            MerchantAvatar(name: name, color: Neon.amber)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack(spacing: Spacing.s) {
                    Text(name).font(.headline).foregroundStyle(.white).lineLimit(2)
                    if isSubscription {
                        Text("Abonament")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Neon.cyan)
                            .padding(.horizontal, Spacing.s)
                            .padding(.vertical, Spacing.xs)
                            .glassEffect(.regular.tint(Neon.cyan.opacity(0.25)), in: .capsule)
                    }
                }
                Text(amount)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(meta).font(.caption).foregroundStyle(.white.opacity(0.75))
                Text(reason)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Neon.amber)
                if let note {
                    Text(note).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(3)
                }
            }
            Spacer(minLength: Spacing.s)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityHidden(true)
        }
        .padding(Spacing.m)
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.chip + 6))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [isSubscription ? String(localized: "Abonament") : nil, name, amount, meta, reason, note]
                .compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(String(localized: "Atinge pentru a alege categoria"))
    }

    private var displayName: String {
        if let n = transaction.merchant?.canonicalName, !n.isEmpty { return n }
        if let n = transaction.rawMerchant, !n.isEmpty { return n }
        return String(localized: "Comerciant necunoscut")
    }

    private var amountText: String {
        if transaction.amountMinor == 0 {
            if let note = transaction.note, !note.isEmpty {
                return String(localized: "Sumă necitită: \(note)")
            }
            return String(localized: "Sumă necitită")
        }
        return MoneyFormatter.format(
            Money(minorUnits: abs(transaction.amountMinor), currency: Currency(rawValue: transaction.currency)))
    }

    private var reasonText: String {
        if transaction.amountMinor <= 0 { return String(localized: "Sumă necitită") }
        // Un rând pending cu categorie înseamnă sugestie (AICategorizer sau intent).
        if let name = transaction.category?.name { return String(localized: "Sugestie: \(name)") }
        return String(localized: "Fără categorie")
    }
}

/// Logică pură pentru rândul din inbox (testabilă).
enum PendingRowInfo {
    static func isSubscription(_ tx: BudgetTransaction) -> Bool { tx.source == .recurring }

    /// Nota se afișează separat doar când suma e citită; la sumă necitită nota e deja în linia sumei.
    static func note(_ tx: BudgetTransaction) -> String? {
        guard tx.amountMinor != 0, let note = tx.note?.trimmingCharacters(in: .whitespacesAndNewlines),
              !note.isEmpty else { return nil }
        return note
    }
}

/// Banner pentru lista de tranzacții: „De verificat · N”, vizibil doar când există tranzacții pending.
struct PendingInboxBanner: View {
    @Query(PendingInboxStore.pendingDescriptor) private var pending: [BudgetTransaction]

    var body: some View {
        if !pending.isEmpty {
            NavigationLink {
                PendingInboxView()
            } label: {
                GlassCard(tint: Neon.amber) {
                    HStack(spacing: Spacing.m) {
                        Image(systemName: "tray.full").foregroundStyle(Neon.amber)
                            .accessibilityHidden(true)
                        Text("De verificat · \(pending.count)")
                            .font(.headline).foregroundStyle(.white)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                            .accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.s)
            .accessibilityLabel(String(localized: "De verificat, \(pending.count) tranzacții"))
            .accessibilityHint(String(localized: "Deschide lista de verificat"))
        }
    }
}

#Preview("De verificat") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let _ = PendingInboxPreviewData.seed(container)
        NavigationStack { PendingInboxView() }.modelContainer(container)
    }
}

@MainActor
enum PendingInboxPreviewData {
    static func seed(_ container: ModelContainer) {
        let context = container.mainContext
        let food = BudgetCategory(name: "Mâncare", icon: "fork.knife", colorHex: "#B6FF3B")
        let transport = BudgetCategory(name: "Transport", icon: "car.fill", colorHex: "#00E5FF")
        context.insert(food)
        context.insert(transport)
        let now = Date()
        let samples: [(Int64, String, String?, BudgetCategory?)] = [
            (4_599, "Magazin Demo", "•••• 1234", nil),
            (0, "Cafenea Test", "•••• 5678", nil),
            (1_250, "Taxi Exemplu", nil, transport),
        ]
        for (index, sample) in samples.enumerated() {
            let tx = BudgetTransaction(
                amountMinor: sample.0, date: now.addingTimeInterval(Double(-index) * 3_600),
                note: sample.0 == 0 ? "12,50 EUR" : nil, rawMerchant: sample.1, cardLabel: sample.2)
            context.insert(tx)
            tx.category = sample.3
            tx.status = .pending
        }
        try? context.save()
    }
}
