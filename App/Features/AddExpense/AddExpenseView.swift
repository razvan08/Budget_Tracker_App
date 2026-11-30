import BudgetCore
import SwiftData
import SwiftUI

/// Creare / editare manuală a unei cheltuieli. Persistența trece exclusiv prin `ManualEntryStore`.
struct AddExpenseView: View {
    private let editing: BudgetTransaction?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 56

    @State private var entry: AmountEntry
    @State private var merchantName: String
    @State private var categoryID: UUID?
    @State private var categoryChosenManually: Bool
    /// `true` când `categoryID` curent provine dintr-o sugestie (nu dintr-o alegere manuală).
    @State private var categoryIsSuggested = false
    @State private var date: Date
    @State private var note: String

    @State private var categories: [BudgetCategory] = []
    @State private var candidates: [MerchantCandidate] = []
    @State private var rules: RulesEngine?
    @State private var errorMessage: String?
    @State private var showDeleteConfirm = false
    @State private var saveTick = 0
    /// Blochează apeluri repetate (dublu-tap) în fereastra dintre salvare/ștergere și închidere.
    @State private var isFinishing = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case merchant, note }

    init(editing: BudgetTransaction? = nil) {
        self.editing = editing
        if let tx = editing {
            // Convenție: cheltuielile au `amountMinor` pozitiv; `abs` doar protejează datele vechi/atipice.
            let money = Money(minorUnits: abs(tx.amountMinor), currency: Currency(rawValue: tx.currency))
            _entry = State(initialValue: AmountEntry(money: money))
            _merchantName = State(initialValue: tx.merchant?.canonicalName ?? tx.rawMerchant ?? "")
            _categoryID = State(initialValue: tx.category?.id)
            _categoryChosenManually = State(initialValue: tx.category != nil)
            _date = State(initialValue: tx.date)
            _note = State(initialValue: tx.note ?? "")
        } else {
            _entry = State(initialValue: AmountEntry())
            _merchantName = State(initialValue: "")
            _categoryID = State(initialValue: nil)
            _categoryChosenManually = State(initialValue: false)
            _date = State(initialValue: Date())
            _note = State(initialValue: "")
        }
    }

    private var store: ManualEntryStore { ManualEntryStore(context: modelContext) }

    private var suggestions: [MerchantCandidate] {
        MerchantSuggester.suggest(query: merchantName, candidates: candidates, now: Date(), limit: 6)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.l) {
                        amountHeader
                        merchantSection
                        categorySection
                        detailsSection
                    }
                    .padding(.horizontal, Spacing.l)
                    .padding(.top, Spacing.s)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .navigationTitle(editing == nil ? "Cheltuială nouă" : "Editează cheltuiala")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anulează") { dismiss() }
                }
                if editing != nil {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Șterge", role: .destructive) { showDeleteConfirm = true }
                            .disabled(isFinishing)
                    }
                }
            }
            .confirmationDialog("Ștergi această cheltuială?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Șterge", role: .destructive) { deleteExpense() }
                Button("Anulează", role: .cancel) {}
            }
            .alert("Nu s-a putut salva", isPresented: errorBinding) {
                Button("Închide", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .preferredColorScheme(.dark)
        .haptic(.success, trigger: saveTick)
        .task { loadReferenceData() }
        .onChange(of: focus) { old, new in
            if old == .merchant, new != .merchant { applyCategorySuggestion(candidate: nil) }
        }
    }

    // MARK: - Secțiuni

    private var amountHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Text(entry.displayText)
                .font(.system(size: amountSize, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : Motion.standard, value: entry.displayText)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(entry.currency == .ron ? "lei" : entry.currency.rawValue)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(.white.opacity(0.7))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, Spacing.m)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Suma: \(entry.displayText) \(entry.currency.rawValue)"))
    }

    private var merchantSection: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            TextField("Comerciant", text: $merchantName)
                .focused($focus, equals: .merchant)
                .submitLabel(.done)
                .onSubmit { focus = nil }
                .padding(Spacing.m)
                .glassEffect(.regular, in: .rect(cornerRadius: Radius.chip))
            if !suggestions.isEmpty {
                MerchantSuggestionRow(suggestions: suggestions, categories: categories) { candidate in
                    merchantName = candidate.name
                    focus = nil
                    applyCategorySuggestion(candidate: candidate)
                }
            }
        }
    }

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("Categorie").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
            CategoryPickerRow(categories: categories, selectedID: categoryID) { id in
                categoryID = id
                categoryChosenManually = true
                categoryIsSuggested = false
            }
        }
    }

    private var detailsSection: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                DatePicker("Data și ora", selection: $date, displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.compact)
                    .environment(\.locale, Locale(identifier: "ro_RO"))
                TextField("Notă (opțional)", text: $note, axis: .vertical)
                    .focused($focus, equals: .note)
                    .lineLimit(1...3)
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: Spacing.m) {
            Button {
                save()
            } label: {
                Text("Salvează")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.xs)
            }
            .buttonStyle(.glassProminent)
            .tint(Neon.cyan)
            .disabled(entry.money == nil || isFinishing)

            if focus == nil {
                AmountKeypad(entry: $entry)
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.bottom, Spacing.s)
        .padding(.top, Spacing.s)
    }

    // MARK: - Acțiuni

    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func loadReferenceData() {
        do {
            let s = store
            categories = try s.categoriesForPicker()
            candidates = try s.merchantCandidates()
            rules = try s.rulesEngine()
        } catch {
            errorMessage = String(localized: "Nu s-au putut încărca categoriile și comercianții.")
        }
    }

    /// Precompletează categoria, doar dacă utilizatorul n-a ales-o manual.
    private func applyCategorySuggestion(candidate: MerchantCandidate?) {
        guard !categoryChosenManually, let rules else { return }
        let name = merchantName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            clearStaleSuggestion()
            return
        }
        let match = candidate ?? candidates.first {
            MerchantNormalizer.normalize($0.name) == MerchantNormalizer.normalize(name)
        }
        if let id = MerchantSuggester.suggestCategory(
            merchantName: name, candidate: match, rules: rules, amount: entry.money) {
            categoryID = id
            categoryIsSuggested = true
        } else {
            clearStaleSuggestion()
        }
    }

    /// Resetează categoria doar dacă venea dintr-o sugestie care nu mai e valabilă.
    private func clearStaleSuggestion() {
        guard categoryIsSuggested else { return }
        categoryID = nil
        categoryIsSuggested = false
    }

    private func save() {
        guard !isFinishing, let money = entry.money else { return }
        isFinishing = true
        let draft = ManualExpenseDraft(
            amount: money, merchantName: merchantName, categoryID: categoryID, date: date, note: note)
        do {
            if let editing {
                try store.updateExpense(editing, with: draft)
            } else {
                try store.createExpense(draft)
            }
            finish()
        } catch {
            isFinishing = false
            errorMessage = String(localized: "Cheltuiala nu a putut fi salvată. Încearcă din nou.")
        }
    }

    private func deleteExpense() {
        guard !isFinishing, let editing else { return }
        isFinishing = true
        do {
            try store.delete(editing)
            finish()
        } catch {
            isFinishing = false
            errorMessage = String(localized: "Cheltuiala nu a putut fi ștearsă. Încearcă din nou.")
        }
    }

    /// Haptic de succes, apoi închidere (scurtă pauză ca feedback-ul să apuce să ruleze).
    private func finish() {
        saveTick += 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            dismiss()
        }
    }
}

#Preview("Cheltuială nouă") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        AddExpenseView()
            .modelContainer(container)
    }
}
