import BudgetCore
import SwiftData
import SwiftUI

/// Snapshot fără model: sheet-ul rezolvă categoria din `@Query` după id.
private struct CategoryEditorTarget: Identifiable {
    let id = UUID()
    let categoryID: UUID?
}

/// Snapshot pentru ștergere: id + nume afișat, fără referință la model.
private struct CategoryDeleteTarget: Identifiable {
    let id: UUID
    let name: String
}

private struct CategoryRowItem: Identifiable {
    let node: CategoryNode
    let depth: Int
    var id: UUID { node.id }
}

/// Lista categoriilor (ierarhică, max. 2 niveluri): editare, ștergere și reordonare între frați.
struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \BudgetCategory.sortOrder) private var categories: [BudgetCategory]

    @State private var editor: CategoryEditorTarget?
    @State private var deleting: CategoryDeleteTarget?
    @State private var editMode: EditMode = .inactive
    @State private var errorMessage: String?
    @State private var moveTick = 0
    @State private var deleteTick = 0

    private var items: [CategoryRowItem] {
        let nodes = categories.map {
            CategoryNode(id: $0.id, name: $0.name, parentID: $0.parent?.id, sortOrder: $0.sortOrder)
        }
        return CategoryHierarchy.ordered(nodes).map { CategoryRowItem(node: $0.node, depth: $0.depth) }
    }

    private var byID: [UUID: BudgetCategory] {
        Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        ZStack {
            NeonBackground().ignoresSafeArea()
            if categories.isEmpty {
                EmptyState(
                    symbol: "square.grid.2x2",
                    title: String(localized: "Nicio categorie"),
                    message: String(localized: "Apasă + ca să adaugi prima categorie."))
            } else {
                list
            }
        }
        .navigationTitle("Categorii")
        .toolbar {
            if !categories.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        withAnimation(reduceMotion ? nil : Motion.standard) {
                            editMode = editMode.isEditing ? .inactive : .active
                        }
                    } label: {
                        Text(editMode.isEditing ? String(localized: "Gata") : String(localized: "Editează"))
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { editor = CategoryEditorTarget(categoryID: nil) } label: { Image(systemName: "plus") }
                    .accessibilityLabel(String(localized: "Adaugă categorie"))
            }
        }
        .sheet(item: $editor) { target in
            CategoryEditorView(category: target.categoryID.flatMap { byID[$0] })
        }
        .sheet(item: $deleting) { target in
            CategoryDeleteSheet(categoryID: target.id, name: target.name) {
                // Imediat după succes: nu mai păstrăm nimic despre categoria ștearsă.
                deleting = nil
                deleteTick += 1
            }
            .presentationDetents([.medium, .large])
        }
        .alert("Nu s-a putut muta categoria", isPresented: errorBinding) {
            Button("Închide", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .haptic(.selection, trigger: moveTick)
        .haptic(.success, trigger: deleteTick)
    }

    private var list: some View {
        let rows = items
        let lookup = byID
        return List {
            ForEach(rows) { item in
                if let category = lookup[item.id] {
                    Button { editor = CategoryEditorTarget(categoryID: category.id) } label: {
                        CategoryRow(category: category, depth: item.depth)
                    }
                    .buttonStyle(.plain)
                    // În modul de editare tap-ul nu deschide editorul; handle-urile de mutare rămân active.
                    .disabled(editMode.isEditing)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(
                        top: Spacing.xs, leading: Spacing.l, bottom: Spacing.xs, trailing: Spacing.l))
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) { deleting = CategoryDeleteTarget(id: category.id, name: category.name) } label: {
                            Label("Șterge", systemImage: "trash")
                        }
                    }
                    .accessibilityAction(named: Text("Șterge")) {
                        deleting = CategoryDeleteTarget(id: category.id, name: category.name)
                    }
                }
            }
            .onMove { source, destination in
                move(rows, from: source, to: destination)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, $editMode)
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    /// Reordonare doar între frați: mutările care traversează grupuri sunt ignorate.
    private func move(_ rows: [CategoryRowItem], from source: IndexSet, to destination: Int) {
        guard let from = source.first, rows.indices.contains(from),
              let moved = byID[rows[from].id] else { return }
        let item = rows[from]
        var reordered = rows
        reordered.move(fromOffsets: source, toOffset: destination)
        guard let newIndex = reordered.firstIndex(where: { $0.id == item.id }) else { return }

        if item.depth > 0 {
            // Copilul trebuie să rămână sub același părinte.
            guard let parentIndex = reordered[..<newIndex].lastIndex(where: { $0.depth == 0 }),
                  reordered[parentIndex].id == item.node.parentID else { return }
        } else if newIndex + 1 < reordered.count, reordered[newIndex + 1].depth > 0 {
            // Rădăcina nu poate intra în mijlocul copiilor altei rădăcini.
            return
        }

        let siblingIndex = reordered[..<newIndex]
            .filter { $0.depth == item.depth && $0.node.parentID == item.node.parentID }
            .count
        do {
            try CategoryStore(context: context).move(moved, toIndex: siblingIndex)
            moveTick += 1
        } catch {
            errorMessage = ManageErrorText.message(for: error)
        }
    }
}

private struct CategoryRow: View {
    let category: BudgetCategory
    let depth: Int

    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 18
    @ScaledMetric(relativeTo: .body) private var badgeSize: CGFloat = 40

    var body: some View {
        let color = Neon.color(forCategory: category.id, hex: category.colorHex)
        HStack(spacing: Spacing.m) {
            Image(systemName: category.icon)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: badgeSize, height: badgeSize)
                .background(Circle().fill(color.opacity(0.18)))
                .overlay(Circle().strokeBorder(color.opacity(0.5), lineWidth: 1))
            Text(category.name)
                .font(.body.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(2)
            Spacer(minLength: Spacing.s)
            if category.isSystem {
                Text("Sistem")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, Spacing.s)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.white.opacity(0.12)))
            }
        }
        .padding(.leading, CGFloat(depth) * Spacing.xl)
        .padding(.vertical, Spacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#Preview("Categorii") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        let _ = ManagePreviewData.seed(container)
        NavigationStack { CategoriesView() }
            .modelContainer(container)
            .preferredColorScheme(.dark)
    }
}
