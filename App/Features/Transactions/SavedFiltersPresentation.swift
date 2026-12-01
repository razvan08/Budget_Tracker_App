import BudgetCore
import SwiftUI
import UniformTypeIdentifiers

/// Alertele, dialogurile și exportul de fișier pentru filtrele salvate și exportul CSV din Tranzacții.
/// Separat de `TransactionsView.body` ca să nu depășească limita compilatorului la lanțuri lungi de modificatori.
struct SavedFiltersPresentation: ViewModifier {
    var namePromptTitle: LocalizedStringKey
    @Binding var isNamePromptShown: Bool
    @Binding var nameDraft: String
    var onCommitName: () -> Void
    @Binding var nameError: SavedFiltersStoreError?
    @Binding var deleteError: SavedFiltersStoreError?
    @Binding var pendingDelete: SavedFilter?
    var onConfirmDelete: (SavedFilter) -> Void
    @Binding var confirmExport: Bool
    var onExport: () -> Void
    @Binding var showExporter: Bool
    var exportDocument: CSVFileDocument
    var exportFileName: String
    @Binding var exportFailed: Bool

    private var isNameErrorShown: Binding<Bool> {
        Binding<Bool>(get: { nameError != nil }, set: { if !$0 { nameError = nil } })
    }
    private var isDeleteErrorShown: Binding<Bool> {
        Binding<Bool>(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })
    }
    private var isDeleteConfirmShown: Binding<Bool> {
        Binding<Bool>(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    func body(content: Content) -> some View {
        let step1 = content.modifier(NamePromptStep(
            title: namePromptTitle, isShown: $isNamePromptShown, draft: $nameDraft, onCommit: onCommitName))
        let step2 = step1.modifier(ErrorStep(
            title: "Nu am putut salva filtrul", isShown: isNameErrorShown, message: nameError?.userMessage ?? ""))
        let step3 = step2.modifier(ErrorStep(
            title: "Nu am putut șterge filtrul", isShown: isDeleteErrorShown, message: deleteError?.userMessage ?? ""))
        let step4 = step3.modifier(DeleteConfirmStep(
            isShown: isDeleteConfirmShown, pending: pendingDelete, onConfirm: onConfirmDelete, onClear: { pendingDelete = nil }))
        let step5 = step4.modifier(ExportStep(
            confirm: $confirmExport, onExport: onExport, showExporter: $showExporter,
            document: exportDocument, fileName: exportFileName, failed: $exportFailed))
        return step5
    }
}

private struct NamePromptStep: ViewModifier {
    var title: LocalizedStringKey
    @Binding var isShown: Bool
    @Binding var draft: String
    var onCommit: () -> Void

    func body(content: Content) -> some View {
        content.alert(title, isPresented: $isShown) {
            TextField("Nume filtru", text: $draft)
            Button("Salvează") { onCommit() }
            Button("Anulează", role: .cancel) {}
        }
    }
}

private struct ErrorStep: ViewModifier {
    var title: LocalizedStringKey
    var isShown: Binding<Bool>
    var message: String

    func body(content: Content) -> some View {
        content.alert(title, isPresented: isShown) {
            Button("Închide", role: .cancel) {}
        } message: {
            Text(message)
        }
    }
}

private struct DeleteConfirmStep: ViewModifier {
    var isShown: Binding<Bool>
    var pending: SavedFilter?
    var onConfirm: (SavedFilter) -> Void
    var onClear: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog("Ștergi filtrul salvat?", isPresented: isShown, titleVisibility: .visible) {
            Button("Șterge", role: .destructive) {
                if let pending { onConfirm(pending) }
                onClear()
            }
            Button("Anulează", role: .cancel) { onClear() }
        }
    }
}

private struct ExportStep: ViewModifier {
    @Binding var confirm: Bool
    var onExport: () -> Void
    @Binding var showExporter: Bool
    var document: CSVFileDocument
    var fileName: String
    @Binding var failed: Bool

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Exportă CSV", isPresented: $confirm, titleVisibility: .visible) {
                Button("Exportă") { onExport() }
                Button("Anulează", role: .cancel) {}
            } message: {
                Text("Fișierul CSV nu este criptat: conține tranzacțiile filtrate în text simplu. Păstrează-l într-un loc sigur.")
            }
            .fileExporter(
                isPresented: $showExporter, document: document,
                contentType: .commaSeparatedText, defaultFilename: fileName
            ) { _ in }
            .alert("Nu am putut exporta CSV", isPresented: $failed) {
                Button("Închide", role: .cancel) {}
            } message: {
                Text("Exportul nu a reușit. Încearcă din nou.")
            }
    }
}
