import Combine
import BudgetCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Lista tranzacțiilor: căutare, filtre, grupare pe zile, editare și ștergere.
struct TransactionsView: View {
    @Environment(\.modelContext) private var context
    /// Paginare: fără filtre se încarcă doar primele `limit` tranzacții (cele mai noi), crescut la fiecare final de listă.
    /// Cu căutare/filtre active se încarcă TOATE, fiindcă filtrarea (comerciant, categorie, sumă…) rulează în
    /// BudgetCore peste proiecții și nu se poate exprima sigur ca `#Predicate`; astfel rezultatele rămân corecte.
    /// Limitare: ultima zi din pagină poate avea total parțial până la încărcarea paginii următoare.
    static let pageSize = 200
    @State private var transactions: [BudgetTransaction] = []
    @State private var limit = TransactionsView.pageSize
    @State private var hasMore = false

    @State private var filter = TransactionFilter()
    @State private var showFilters = false
    @State private var showAdd = false
    @State private var showScan = false
    @State private var editing: BudgetTransaction?
    @State private var deleteFailed = false
    @State private var pendingDelete: BudgetTransaction?
    @State private var sections: [TransactionDaySection] = []
    @State private var byID: [UUID: BudgetTransaction] = [:]
    @State private var deleteTick = 0
    @State private var router = AppRouter.shared
    @State private var showInbox = false
    @State private var savedStore = SavedFiltersStore()
    @State private var namePrompt: NamePrompt?
    @State private var nameDraft = ""
    @State private var nameError: SavedFiltersStoreError?
    @State private var filterDeleteError: SavedFiltersStoreError?
    @State private var pendingDeleteFilter: SavedFilter?
    @State private var savedTick = 0
    @State private var confirmExport = false
    @State private var exportDocument = CSVFileDocument()
    @State private var exportFileName = ""
    @State private var showExporter = false
    @State private var exportFailed = false
    @Namespace private var zoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Ce face alerta cu câmp de nume: salvare filtru nou sau redenumire.
    private enum NamePrompt: Equatable {
        case save
        case rename(UUID)
    }

    private var activeSavedFilter: SavedFilter? { savedStore.match(for: filter) }

    private var calendar: Calendar {
        var c = Calendar.current
        c.locale = Locale(identifier: "ro_RO")
        return c
    }

    var body: some View {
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
                    list
                }
            }
            .safeAreaInset(edge: .top) {
                VStack(spacing: 0) {
                    ApplePayPromptCard()
                    PendingInboxBanner()
                    SavedFilterChipsRow(
                        items: savedStore.items,
                        activeID: activeSavedFilter?.id,
                        isReadOnly: savedStore.isReadOnly,
                        onApply: { applySaved($0) },
                        onRename: { startRename($0) },
                        onDelete: { pendingDeleteFilter = $0 })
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
                    Menu {
                        if filter.isActive && activeSavedFilter == nil {
                            Button { startSave() } label: {
                                Label("Salvează filtrul", systemImage: "bookmark")
                            }
                            .disabled(savedStore.isReadOnly)
                        }
                        Button { confirmExport = true } label: {
                            Label("Exportă CSV", systemImage: "square.and.arrow.up")
                        }
                        .disabled(sections.isEmpty)
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel(String(localized: "Mai multe acțiuni"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showScan = true } label: { Image(systemName: "doc.viewfinder") }
                        .accessibilityLabel(String(localized: "Scanează bon"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(String(localized: "Adaugă cheltuială"))
                }
            }
            .sheet(isPresented: $showAdd) { AddExpenseView() }
            .fullScreenCover(isPresented: $showScan) { ReceiptScanFlow() }
            .sheet(item: $editing) { tx in
                AddExpenseView(editing: tx)
                    .zoomDestination(sourceID: tx.id, in: zoomNamespace, reduceMotion: reduceMotion)
            }
            .sheet(isPresented: $showFilters) {
                TransactionFilterSheet(filter: $filter)
                    .presentationDetents([.medium, .large])
            }
            .alert(namePromptTitle, isPresented: Binding(
                get: { namePrompt != nil },
                set: { if !$0 { namePrompt = nil } })
            ) {
                TextField("Nume filtru", text: $nameDraft)
                Button("Salvează") { commitName() }
                Button("Anulează", role: .cancel) { namePrompt = nil }
            }
            .alert(
                "Nu am putut salva filtrul",
                isPresented: Binding(get: { nameError != nil }, set: { if !$0 { nameError = nil } })
            ) {
                Button("Închide", role: .cancel) {}
            } message: {
                Text(nameError?.userMessage ?? "")
            }
            .alert(
                "Nu am putut șterge filtrul",
                isPresented: Binding(get: { filterDeleteError != nil }, set: { if !$0 { filterDeleteError = nil } })
            ) {
                Button("Închide", role: .cancel) {}
            } message: {
                Text(filterDeleteError?.userMessage ?? "")
            }
            .confirmationDialog(
                "Ștergi filtrul salvat?",
                isPresented: Binding(
                    get: { pendingDeleteFilter != nil },
                    set: { if !$0 { pendingDeleteFilter = nil } }),
                titleVisibility: .visible
            ) {
                Button("Șterge", role: .destructive) {
                    if let item = pendingDeleteFilter { deleteSaved(item) }
                    pendingDeleteFilter = nil
                }
                Button("Anulează", role: .cancel) { pendingDeleteFilter = nil }
            }
            .confirmationDialog("Exportă CSV", isPresented: $confirmExport, titleVisibility: .visible) {
                Button("Exportă") { exportCSV() }
                Button("Anulează", role: .cancel) {}
            } message: {
                Text("Fișierul CSV nu este criptat: conține tranzacțiile filtrate în text simplu. Păstrează-l într-un loc sigur.")
            }
            .fileExporter(
                isPresented: $showExporter, document: exportDocument,
                contentType: .commaSeparatedText, defaultFilename: exportFileName
            ) { _ in }
            .alert("Nu am putut exporta CSV", isPresented: $exportFailed) {
                Button("Închide", role: .cancel) {}
            } message: {
                Text("Exportul nu a reușit. Încearcă din nou.")
            }
            .alert("Nu am putut șterge tranzacția", isPresented: $deleteFailed) {
                Button("Închide", role: .cancel) {}
            } message: {
                Text("Cheltuiala nu a putut fi ștearsă. Încearcă din nou.")
            }
            .confirmationDialog(
                "Ștergi această cheltuială?",
                isPresented: Binding(
                    get: { pendingDelete != nil },
                    set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("Șterge", role: .destructive) {
                    if let tx = pendingDelete { delete(tx) }
                    pendingDelete = nil
                }
                Button("Anulează", role: .cancel) { pendingDelete = nil }
            }
            .navigationDestination(isPresented: $showInbox) { PendingInboxView() }
            .onChange(of: router.pendingInboxRequested, initial: true) { _, requested in
                if requested {
                    showInbox = true
                    router.pendingInboxRequested = false
                }
            }
            .onChange(of: router.editTransactionID, initial: true) { _, id in
                guard let id else { return }
                router.editTransactionID = nil
                let descriptor = FetchDescriptor<BudgetTransaction>(predicate: #Predicate { $0.id == id })
                if let tx = (try? context.fetch(descriptor))?.first { editing = tx }
            }
            .onAppear { reload() }
            // `didSave` poate veni din orice context/thread (intent, notificări): livrare pe main.
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: DispatchQueue.main)) { _ in reload() }
            .task(id: filter) {
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                reload()
            }
            .haptic(.warning, trigger: deleteTick)
            .haptic(.success, trigger: savedTick)
        }
    }

    private var list: some View {
        List {
            ForEach(sections, id: \.id) { section in
                Section {
                    ForEach(section.rows, id: \.id) { row in
                        if let tx = byID[row.id] {
                            Button { editing = tx } label: { TransactionRowView(transaction: tx) }
                                .buttonStyle(.plain)
                                .zoomSource(id: tx.id, in: zoomNamespace)
                                .accessibilityHint(String(localized: "Atinge de două ori pentru a edita. Acțiuni: Șterge"))
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(
                                    top: Spacing.xs, leading: Spacing.l, bottom: Spacing.xs, trailing: Spacing.l))
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) { pendingDelete = tx } label: {
                                        Label("Șterge", systemImage: "trash")
                                    }
                                }
                                .accessibilityAction(named: Text("Șterge")) { pendingDelete = tx }
                                .onAppear {
                                    if row.id == sections.last?.rows.last?.id { loadMore() }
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
            if section.hasMixedCurrencies {
                Text("+ alte monede").font(.caption).foregroundStyle(.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white.opacity(0.85))
        .textCase(nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            section.hasMixedCurrencies
                ? "\(title), total \(total) și alte monede"
                : "\(title), total \(total)")
        .accessibilityAddTraits(.isHeader)
    }

    /// Reface lista din baza de date (paginat dacă nu sunt filtre), apoi recalculează secțiunile.
    private func reload() {
        var descriptor = FetchDescriptor<BudgetTransaction>(
            sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.relationshipKeyPathsForPrefetching = [\.category, \.merchant]
        let paginated = !filter.isActive
        if paginated { descriptor.fetchLimit = limit + 1 }
        let fetched = (try? context.fetch(descriptor)) ?? []
        hasMore = paginated && fetched.count > limit
        transactions = paginated ? Array(fetched.prefix(limit)) : fetched
        recompute()
    }

    private func loadMore() {
        guard hasMore else { return }
        limit += Self.pageSize
        reload()
    }

    /// Recalculează filtrarea și gruparea; o singură dată `Calendar`/`Date` per apel.
    private func recompute() {
        let cal = calendar
        let now = Date()
        byID = Dictionary(transactions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = filter.apply(to: transactions.map(\.row), now: now, calendar: cal)
        sections = TransactionGrouping.byDay(rows, calendar: cal)
    }

    private func dayTitle(_ day: Date) -> String {
        if calendar.isDateInToday(day) { return String(localized: "Azi") }
        if calendar.isDateInYesterday(day) { return String(localized: "Ieri") }
        return day.formatted(
            .dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ro_RO")))
    }

    private var namePromptTitle: LocalizedStringKey {
        if case .rename = namePrompt { return "Redenumește filtrul" }
        return "Salvează filtrul"
    }

    private func applySaved(_ item: SavedFilter) {
        withAnimation(reduceMotion ? nil : Motion.snappy) { filter = item.filter }
    }

    private func startSave() {
        nameDraft = ""
        namePrompt = .save
    }

    private func startRename(_ item: SavedFilter) {
        nameDraft = item.name
        namePrompt = .rename(item.id)
    }

    private func commitName() {
        guard let prompt = namePrompt else { return }
        namePrompt = nil
        do {
            switch prompt {
            case .save: try savedStore.save(name: nameDraft, filter: filter)
            case .rename(let id): try savedStore.rename(id: id, to: nameDraft)
            }
            savedTick += 1
        } catch let error as SavedFiltersStoreError {
            nameError = error
        } catch {
            nameError = .readOnly
        }
    }

    private func deleteSaved(_ item: SavedFilter) {
        do {
            try savedStore.delete(id: item.id)
        } catch let error as SavedFiltersStoreError {
            filterDeleteError = error
        } catch {
            filterDeleteError = .writeFailed
        }
    }

    /// Exportă exact tranzacțiile care corespund filtrului curent; numele fișierului poartă numele filtrului salvat activ.
    private func exportCSV() {
        let now = Date()
        let cal = calendar
        do {
            let data = try CSVExportService.export(context: context, matching: filter, now: now, calendar: cal)
            let fileName = CSVExportName.make(filterName: activeSavedFilter?.name, now: now, calendar: cal)
            exportFileName = fileName.hasSuffix(".csv") ? String(fileName.dropLast(4)) : fileName
            exportDocument = CSVFileDocument(data: data)
            showExporter = true
        } catch {
            exportFailed = true
        }
    }

    private func delete(_ tx: BudgetTransaction) {
        do {
            try ManualEntryStore(context: context).delete(tx)
            deleteTick += 1
        } catch {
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
            (4_599, "Magazin Test", food, 0),
            (1_250, "Transport Demo", transport, -3_600),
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
