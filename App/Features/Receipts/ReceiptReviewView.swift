import BudgetCore
import SwiftData
import SwiftUI

/// Review editabil al unui bon scanat: antet, potrivire cu o plată, linii, validare, salvare.
struct ReceiptReviewView: View {
    @Bindable var model: ReceiptReviewModel
    let onClose: () -> Void

    @Environment(\.modelContext) private var context
    @State private var categories: [BudgetCategory] = []
    @State private var confirmCancel = false
    @State private var confirmMismatch = false
    @State private var saveTick = 0

    var body: some View {
        List {
            headerSection
            matchSection
            linesSection
            validationSection
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Verifică bonul")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { cancelItem }
        .safeAreaInset(edge: .bottom) { saveBar }
        .interactiveDismissDisabled(model.hasEdits)
        .task { loadCategories() }
        .onChange(of: model.totalText) { model.refreshMatch() }
        .onChange(of: model.date) { model.refreshMatch() }
        .onChange(of: model.merchant) { model.refreshMatch() }
        .haptic(.success, trigger: saveTick)
        .modifier(ReceiptReviewDialogs(
            model: model, confirmCancel: $confirmCancel, confirmMismatch: $confirmMismatch,
            onClose: onClose, onSave: performSave))
    }

    // MARK: - Secțiuni

    private var headerSection: some View {
        Section {
            TextField("Comerciant", text: $model.merchant)
                .onSubmit { model.refreshMatch() }
                .accessibilityLabel(Text("Comerciant"))
            DatePicker("Data", selection: $model.date, displayedComponents: .date)
                .environment(\.locale, Locale(identifier: "ro_RO"))
            HStack {
                Text("Total")
                TextField("0,00", text: $model.totalText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .accessibilityLabel(Text("Total bon"))
            }
            categoryRow
            sourceLabel
        }
        .foregroundStyle(.white)
        .listRowBackground(Color.white.opacity(0.08))
    }

    private var categoryRow: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("Categorie (opțional)").font(.caption).foregroundStyle(.white.opacity(0.7))
            CategoryPickerRow(categories: categories, selectedID: model.categoryID) { id in
                model.categoryID = model.categoryID == id ? nil : id
            }
        }
    }

    private var sourceLabel: some View {
        let text = model.source == .model
            ? String(localized: "Citit cu Apple Intelligence")
            : String(localized: "Citit automat")
        return Label(text, systemImage: "sparkles")
            .font(.caption)
            .foregroundStyle(.white.opacity(0.7))
    }

    private var matchSection: some View {
        Section {
            ReceiptMatchCard(match: model.match, isLinked: $model.linkEnabled)
        }
        .listRowBackground(Color.white.opacity(0.08))
    }

    private var linesSection: some View {
        Section {
            ForEach($model.lines) { $line in
                ReceiptLineEditor(line: $line, currency: model.currency)
            }
            .onDelete { offsets in model.removeLines(at: offsets) }
            Button { model.addLine() } label: { Label("Adaugă linie", systemImage: "plus.circle") }
                .tint(Neon.cyan)
        } header: {
            Text("Produse").foregroundStyle(.white.opacity(0.8))
        }
        .listRowBackground(Color.white.opacity(0.08))
    }

    private var validationSection: some View {
        Section {
            ReceiptValidationBanner(validation: model.validation)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }

    // MARK: - Bară de jos și acțiuni

    @ToolbarContentBuilder
    private var cancelItem: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Anulează") {
                if model.hasEdits { confirmCancel = true } else { onClose() }
            }
        }
    }

    private var saveBar: some View {
        Button { trySave() } label: { Text("Salvează").frame(maxWidth: .infinity) }
            .buttonStyle(.glassProminent)
            .disabled(!model.canSave || model.isSaved)
            .padding(Spacing.l)
    }

    private func trySave() {
        if model.isMismatch { confirmMismatch = true } else { performSave() }
    }

    private func performSave() {
        guard model.save() else { return }
        saveTick += 1
        onClose()
    }

    private func loadCategories() {
        categories = (try? ManualEntryStore(context: context).categoriesForPicker()) ?? []
    }
}

/// Dialogurile ecranului de review: renunțare, confirmare la nepotrivire, eroare de salvare.
private struct ReceiptReviewDialogs: ViewModifier {
    let model: ReceiptReviewModel
    @Binding var confirmCancel: Bool
    @Binding var confirmMismatch: Bool
    let onClose: () -> Void
    let onSave: () -> Void

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Renunți la modificări?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Renunță", role: .destructive) { onClose() }
                Button("Continuă editarea", role: .cancel) {}
            }
            .confirmationDialog(
                "Suma liniilor nu se potrivește cu totalul", isPresented: $confirmMismatch,
                titleVisibility: .visible
            ) {
                Button("Salvează oricum") { onSave() }
                    .disabled(model.isSaved)
                Button("Revino la editare", role: .cancel) {}
            }
            .alert("Nu am putut salva bonul", isPresented: errorBinding) {
                Button("Închide", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } })
    }
}

/// Banner de validare live: verde la potrivire, amber altfel.
struct ReceiptValidationBanner: View {
    let validation: ReceiptValidation

    var body: some View {
        Label(message, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.28), in: .rect(cornerRadius: Radius.chip))
            .accessibilityElement(children: .combine)
    }

    private var color: Color {
        if case .ok = validation { return Neon.lime }
        return Neon.amber
    }

    private var symbol: String {
        if case .ok = validation { return "checkmark.circle.fill" }
        return "exclamationmark.triangle.fill"
    }

    private var message: String {
        switch validation {
        case .ok:
            return String(localized: "Totalul se potrivește")
        case .mismatch(let sum, let total):
            let sumText = MoneyFormatter.format(sum)
            let totalText = MoneyFormatter.format(total)
            return String(localized: "Suma liniilor (\(sumText)) diferă de total (\(totalText))")
        case .missingTotal:
            return String(localized: "Introdu totalul bonului ca să verific liniile")
        case .noLines:
            return String(localized: "Nu există linii pe bon")
        }
    }
}

/// Cardul „Leg de plata de …” cu comutator; fără potrivire arată doar că se creează o cheltuială.
struct ReceiptMatchCard: View {
    let match: ReceiptMatch?
    @Binding var isLinked: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            if let match {
                Toggle(isOn: $isLinked) { Text(sentence(for: match)).foregroundStyle(.white) }
                    .tint(Neon.cyan)
                if match.confidence != .high { uncertainNote }
                if !isLinked { newExpenseNote }
            } else {
                newExpenseNote
            }
        }
    }

    private var uncertainNote: some View {
        Text("Potrivire nesigură: verifică înainte să legi.")
            .font(.caption).foregroundStyle(Neon.amber)
    }

    private var newExpenseNote: some View {
        Label("Se va crea o cheltuială nouă", systemImage: "plus.circle")
            .font(.subheadline).foregroundStyle(.white.opacity(0.85))
    }

    private func sentence(for match: ReceiptMatch) -> String {
        let amount = MoneyFormatter.format(match.candidate.amount)
        let day = match.candidate.date.formatted(
            .dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "ro_RO")))
        guard let name = match.candidate.merchantName, !name.isEmpty else {
            return String(localized: "Leg de plata de \(amount) din \(day)")
        }
        return String(localized: "Leg de plata de \(amount) de la \(name) din \(day)")
    }
}

// MARK: - Preview

private struct ReceiptReviewPreviewHost: View {
    let container: ModelContainer
    @State private var model: ReceiptReviewModel

    init(container: ModelContainer) {
        self.container = container
        let draft = ParsedReceiptDraft(
            merchantName: "Magazin Test",
            date: Date(),
            total: Money(minorUnits: 4_590),
            lines: [
                ReceiptLine(rawName: "Lapte 1L", lineTotal: Money(minorUnits: 899)),
                ReceiptLine(rawName: "Pâine", quantity: 2, lineTotal: Money(minorUnits: 1_200)),
            ],
            validation: .mismatch(linesSum: Money(minorUnits: 2_099), total: Money(minorUnits: 4_590)))
        let result = ReceiptScanResult(draft: draft, ocrText: "", firstPage: nil, source: .heuristic)
        _model = State(initialValue: ReceiptReviewModel(result: result, context: container.mainContext))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                ReceiptReviewView(model: model, onClose: {})
            }
        }
        .modelContainer(container)
    }
}

#Preview("Review bon") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let _ = seedPreview(container)
        ReceiptReviewPreviewHost(container: container)
    }
}

@MainActor
private func seedPreview(_ container: ModelContainer) {
    let context = container.mainContext
    context.insert(BudgetCategory(name: "Mâncare", icon: "fork.knife", colorHex: "#B6FF3B"))
    context.insert(BudgetTransaction(amountMinor: 4_590, date: Date(), rawMerchant: "Magazin Test"))
    try? context.save()
}
