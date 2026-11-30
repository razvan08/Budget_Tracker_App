import BudgetCore
import SwiftData
import SwiftUI

private struct IconOption: Identifiable {
    let symbol: String
    let label: String
    var id: String { symbol }
}

/// Hex-urile paletei de categorii; Aceeași ordine ca `Neon.categoryPalette` din Tokens.swift (DesignSystem
/// nu expune hex-uri, doar `Color`). La schimbarea paletei se actualizează ambele liste.
private enum CategoryEditorPalette {
    static let hexes: [String] = [
        "#00E5FF", "#FF3DF5", "#B6FF3B", "#FFB020", "#FF3B5C",
        "#7C5CFF", "#2DFFA7", "#FF7A3D", "#3D8BFF", "#FF8AD8",
    ]
}

/// Creare / editare categorie: nume, icon, culoare, părinte.
struct CategoryEditorView: View {
    private let category: BudgetCategory?
    private let editingID: UUID?
    private let hasChildren: Bool
    private let originalIcon: String
    private let originalColorHex: String

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \BudgetCategory.sortOrder) private var categories: [BudgetCategory]

    @State private var name: String
    @State private var icon: String
    @State private var colorHex: String
    @State private var parentID: UUID?
    @State private var errorMessage: String?
    @State private var saveTick = 0
    @ScaledMetric(relativeTo: .title) private var previewIconSize: CGFloat = 26
    @ScaledMetric(relativeTo: .title) private var previewBadgeSize: CGFloat = 56
    @State private var selectionTick = 0
    /// Blochează apeluri repetate (dublu-tap) între salvare și închidere.
    @State private var isFinishing = false

    private static let icons: [IconOption] = [
        .init(symbol: "cart", label: String(localized: "Cumpărături")),
        .init(symbol: "fork.knife", label: String(localized: "Restaurant")),
        .init(symbol: "car", label: String(localized: "Mașină")),
        .init(symbol: "house", label: String(localized: "Casă")),
        .init(symbol: "bolt", label: String(localized: "Utilități")),
        .init(symbol: "heart", label: String(localized: "Inimă")),
        .init(symbol: "gift", label: String(localized: "Cadouri")),
        .init(symbol: "airplane", label: String(localized: "Călătorii")),
        .init(symbol: "tshirt", label: String(localized: "Haine")),
        .init(symbol: "gamecontroller", label: String(localized: "Jocuri")),
        .init(symbol: "book", label: String(localized: "Cărți")),
        .init(symbol: "pawprint", label: String(localized: "Animale")),
        .init(symbol: "cross.case", label: String(localized: "Sănătate")),
        .init(symbol: "bag", label: String(localized: "Pungă")),
        .init(symbol: "cup.and.saucer", label: String(localized: "Cafea")),
        .init(symbol: "fuelpump", label: String(localized: "Combustibil")),
        .init(symbol: "tram", label: String(localized: "Transport public")),
        .init(symbol: "phone", label: String(localized: "Telefon")),
        .init(symbol: "wifi", label: String(localized: "Internet")),
        .init(symbol: "film", label: String(localized: "Film")),
        .init(symbol: "dumbbell", label: String(localized: "Sport")),
        .init(symbol: "graduationcap", label: String(localized: "Educație")),
        .init(symbol: "creditcard", label: String(localized: "Card")),
        .init(symbol: "banknote", label: String(localized: "Numerar")),
    ]

    init(category: BudgetCategory? = nil) {
        self.category = category
        editingID = category?.id
        hasChildren = !(category?.children.isEmpty ?? true)
        let icon = category?.icon ?? "cart"
        let hex = category?.colorHex ?? CategoryEditorPalette.hexes[0]
        originalIcon = icon
        originalColorHex = hex
        _name = State(initialValue: category?.name ?? "")
        _icon = State(initialValue: icon)
        _colorHex = State(initialValue: hex)
        _parentID = State(initialValue: category?.parent?.id)
    }

    private var iconOptions: [IconOption] {
        var list = Self.icons
        if !list.contains(where: { $0.symbol == originalIcon }) {
            list.insert(IconOption(symbol: originalIcon, label: String(localized: "Icon curent")), at: 0)
        }
        return list
    }

    private var colorOptions: [String] {
        var list = CategoryEditorPalette.hexes
        if !list.contains(where: { $0.caseInsensitiveCompare(originalColorHex) == .orderedSame }) {
            list.insert(originalColorHex, at: 0)
        }
        return list
    }

    private var tint: Color { Color(hexString: colorHex) ?? Neon.cyan }

    private var rootChoices: [CategoryNode] {
        let nodes = categories.map {
            CategoryNode(id: $0.id, name: $0.name, parentID: $0.parent?.id, sortOrder: $0.sortOrder)
        }
        return CategoryHierarchy.ordered(nodes)
            .filter { $0.depth == 0 && $0.node.id != editingID }
            .map(\.node)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isFinishing
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                Form {
                    previewSection
                    nameSection
                    iconSection
                    colorSection
                    parentSection
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle(category == nil
                ? String(localized: "Categorie nouă")
                : String(localized: "Editează categoria"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anulează") { dismiss() }.disabled(isFinishing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvează") { save() }.disabled(!canSave)
                }
            }
            .alert("Nu s-a putut salva", isPresented: errorBinding) {
                Button("Închide", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .preferredColorScheme(.dark)
        .haptic(.success, trigger: saveTick)
        .haptic(.selection, trigger: selectionTick)
        .interactiveDismissDisabled(isFinishing)
    }

    // MARK: - Secțiuni

    private var previewSection: some View {
        Section {
            HStack(spacing: Spacing.m) {
                Image(systemName: icon)
                    .font(.system(size: previewIconSize, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: previewBadgeSize, height: previewBadgeSize)
                    .background(Circle().fill(tint.opacity(0.18)))
                    .overlay(Circle().strokeBorder(tint.opacity(0.6), lineWidth: 1.5))
                Text(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? String(localized: "Nume categorie")
                    : name)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Spacer()
            }
            .accessibilityElement(children: .combine)
            .listRowBackground(rowBackground)
        }
    }

    private var nameSection: some View {
        Section {
            TextField("Nume categorie", text: $name)
                .submitLabel(.done)
                .onChange(of: name) { _, new in
                    if new.count > CategoryHierarchy.maxNameLength {
                        name = String(new.prefix(CategoryHierarchy.maxNameLength))
                    }
                }
                .listRowBackground(rowBackground)
        } header: {
            Text("Nume")
        } footer: {
            Text("\(name.count) / \(CategoryHierarchy.maxNameLength)")
                .monospacedDigit()
        }
    }

    private var iconSection: some View {
        Section("Icon") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: Spacing.s)], spacing: Spacing.s) {
                ForEach(iconOptions) { option in
                    let selected = option.symbol == icon
                    Button {
                        icon = option.symbol
                        selectionTick += 1
                    } label: {
                        Image(systemName: option.symbol)
                            .font(.title3)
                            .foregroundStyle(selected ? tint : .white.opacity(0.85))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(
                                RoundedRectangle(cornerRadius: Radius.chip)
                                    .fill(selected ? tint.opacity(0.22) : Color.white.opacity(0.08)))
                            .overlay(
                                RoundedRectangle(cornerRadius: Radius.chip)
                                    .strokeBorder(selected ? tint : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .animation(reduceMotion ? nil : Motion.snappy, value: selected)
                    .accessibilityLabel(option.label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, Spacing.xs)
            .listRowBackground(rowBackground)
        }
    }

    private var colorSection: some View {
        Section("Culoare") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: Spacing.m)], spacing: Spacing.m) {
                ForEach(colorOptions, id: \.self) { hex in
                    let selected = hex.caseInsensitiveCompare(colorHex) == .orderedSame
                    let color = Color(hexString: hex) ?? Neon.cyan
                    Button {
                        colorHex = hex
                        selectionTick += 1
                    } label: {
                        Circle()
                            .fill(color)
                            .frame(width: 36, height: 36)
                            .overlay(Circle().strokeBorder(.white, lineWidth: selected ? 3 : 0))
                            .overlay {
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.heavy))
                                        .foregroundStyle(.black.opacity(0.7))
                                }
                            }
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .animation(reduceMotion ? nil : Motion.snappy, value: selected)
                    .accessibilityLabel(String(localized: "Culoare \(hex)"))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, Spacing.xs)
            .listRowBackground(rowBackground)
        }
    }

    private var parentSection: some View {
        Section {
            Picker("Părinte", selection: $parentID) {
                Text("Niciunul").tag(UUID?.none)
                ForEach(rootChoices) { node in
                    Text(node.name).tag(Optional(node.id))
                }
            }
            .disabled(hasChildren)
            .listRowBackground(rowBackground)
        } footer: {
            if hasChildren {
                Text("Categoria are subcategorii, deci rămâne la nivelul principal.")
            }
        }
    }

    private var rowBackground: Color { Color.white.opacity(0.08) }

    // MARK: - Acțiuni

    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func save() {
        guard canSave else { return }
        isFinishing = true
        let store = CategoryStore(context: context)
        do {
            if let category {
                try store.update(category, name: name, icon: icon, colorHex: colorHex, parentID: parentID)
            } else {
                try store.create(name: name, icon: icon, colorHex: colorHex, parentID: parentID)
            }
            finish()
        } catch {
            isFinishing = false
            errorMessage = ManageErrorText.message(for: error)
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

#Preview("Categorie nouă") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let _ = ManagePreviewData.seed(container)
        CategoryEditorView().modelContainer(container)
    }
}

#Preview("Editează categoria") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let seeded = ManagePreviewData.seed(container)
        CategoryEditorView(category: seeded.groceries).modelContainer(container)
    }
}
