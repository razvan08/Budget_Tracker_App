import BudgetCore
import SwiftData
import SwiftUI

/// Lista tranzacțiilor: căutare, filtre, grupare pe zile, editare și ștergere.
struct TransactionsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \BudgetTransaction.date, order: .reverse) private var transactions: [BudgetTransaction]

    @State private var filter = TransactionFilter()
    @State private var showFilters = false
    @State private var showAdd = false
    @State private var editing: BudgetTransaction?
    @State private var deleteError: String?
    @State private var deleteFailed = false
    @State private var deleteTick = 0

    private var calendar: Calendar {
        var c = Calendar.current
        c.locale = Locale(identifier: "ro_RO")
        return c
    }

    var body: some View {
        let byID = Dictionary(transactions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = transactions.map(\.row).filter { filter.matches($0, now: Date(), calendar: calendar) }
        let sections = TransactionGrouping.byDay(rows, calendar: calendar)

        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                if transactions.isEmpty {
                    EmptyState(
                        symbol: "tray",
                        title: String(localized: "Nicio tranzacție încă"),
                        message: String(localized: "Apasă + ca să adaugi prima cheltuială"))
                } else if sections.isEmpty {
                    EmptyState(
                        symbol: "magnifyingglass",
                        title: String(localized: "Niciun rezultat"),
                        message: String(localized: "Schimbă căutarea sau filtrele"))
                } else {
                    list(sections, byID: byID)
                }
            }
            .navigationTitle("Tranzacții")
            .searchable(
                text: $filter.query,
                prompt: Text("Caută comerciant, categorie, sumă"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showFilters = true } label: {
                        Image(systemName: filter.isActive
                            ? "line.3.horizontal.decrease.circle.fill"
                            : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel(String(localized: "Filtre"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(String(localized: "Adaugă cheltuială"))
                }
            }
            .sheet(isPresented: $showAdd) { AddExpenseView() }
            .sheet(item: $editing) { tx in AddExpenseView(editing: tx) }
            .sheet(isPresented: $showFilters) {
                TransactionFilterSheet(filter: $filter)
                    .presentationDetents([.medium, .large])
            }
            .alert("Nu am putut șterge tranzacția", isPresented: $deleteFailed) {
                Button("Închide", role: .cancel) {}
            } message: {
                Text(deleteError ?? "")
            }
            .haptic(.warning, trigger: deleteTick)
        }
    }

    private func list(_ sections: [TransactionDaySection], byID: [UUID: BudgetTransaction]) -> some View {
        List {
            ForEach(sections, id: \.id) { section in
                Section {
                    ForEach(section.rows, id: \.id) { row in
                        if let tx = byID[row.id] {
                            Button { editing = tx } label: { TransactionRowView(transaction: tx) }
                                .buttonStyle(.plain)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(
                                    top: Spacing.xs, leading: Spacing.l, bottom: Spacing.xs, trailing: Spacing.l))
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) { delete(tx) } label: {
                                        Label("Șterge", systemImage: "trash")
                                    }
                                }
                        }
                    }
                } header: {
                    header(for: section)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func header(for section: TransactionDaySection) -> some View {
        let total = MoneyFormatter.format(section.total)
        let title = dayTitle(section.id)
        return HStack {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            Text(total).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .foregroundStyle(.white.opacity(0.85))
        .textCase(nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), total \(total)")
    }

    private func dayTitle(_ day: Date) -> String {
        if calendar.isDateInToday(day) { return String(localized: "Azi") }
        if calendar.isDateInYesterday(day) { return String(localized: "Ieri") }
        return day.formatted(
            .dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ro_RO")))
    }

    private func delete(_ tx: BudgetTransaction) {
        do {
            try ManualEntryStore(context: context).delete(tx)
            deleteTick += 1
        } catch {
            deleteError = error.localizedDescription
            deleteFailed = true
        }
    }
}

#Preview("Tranzacții") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let _ = TransactionsPreviewData.seed(container)
        TransactionsView().modelContainer(container)
    }
}

@MainActor
enum TransactionsPreviewData {
    static func seed(_ container: ModelContainer) {
        let context = container.mainContext
        let food = BudgetCategory(name: "Mâncare", icon: "fork.knife", colorHex: "#B6FF3B")
        let transport = BudgetCategory(name: "Transport", icon: "car.fill", colorHex: "#00E5FF")
        context.insert(food)
        context.insert(transport)
        let now = Date()
        let samples: [(Int64, String, BudgetCategory?, TimeInterval)] = [
            (4_599, "Mega Image", food, 0),
            (1_250, "Bolt", transport, -3_600),
            (8_900, "Cofetărie", nil, -86_400),
            (32_000, "Benzinărie", transport, -3 * 86_400),
        ]
        for (minor, name, category, offset) in samples {
            let tx = BudgetTransaction(
                amountMinor: minor, date: now.addingTimeInterval(offset), rawMerchant: name)
            context.insert(tx)
            tx.category = category
        }
        try? context.save()
    }
}
