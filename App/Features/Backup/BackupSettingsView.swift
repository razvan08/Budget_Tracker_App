import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// „Backup și restaurare”: backup automat săptămânal într-un folder ales + restaurare dintr-un fișier `.budgetbackup`.
struct BackupSettingsView: View {
    @Environment(\.modelContext) private var context
    @State private var model = BackupSettingsModel()
    @State private var importer: ImporterKind?
    @State private var confirmRestore = false

    private enum ImporterKind { case folder, restore }

    var body: some View {
        ZStack {
            NeonBackground().ignoresSafeArea()
            ScrollView { content.padding(Spacing.l) }
        }
        .navigationTitle("Backup și restaurare")
        .onAppear { model.refresh() }
        .fileImporter(isPresented: importerBinding, allowedContentTypes: importerTypes) { result in
            switch importer {
            case .folder: model.chooseFolder(result)
            case .restore: model.chooseRestoreFile(result)
            case nil: break
            }
        }
        .confirmationDialog("Restaurare", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Restaurează", role: .destructive) { Task { await model.restore(context: context) } }
        } message: {
            Text("Restaurarea înlocuiește toate datele actuale. Se face automat un snapshot înainte.")
        }
        .haptic(.success, trigger: model.passwordSavedTick)
    }

    private var importerBinding: Binding<Bool> {
        Binding(get: { importer != nil }, set: { if !$0 { importer = nil } })
    }

    private var importerTypes: [UTType] {
        switch importer {
        case .folder: [.folder]
        default: [UTType(filenameExtension: BackupService.fileExtension), .data].compactMap { $0 }
        }
    }

    private var content: some View {
        GlassEffectContainer(spacing: Spacing.l) {
            VStack(spacing: Spacing.l) {
                automaticCard
                passwordCard
                folderCard
                restoreCard
                if let error = model.actionError {
                    Text(error).font(.footnote).foregroundStyle(Neon.red).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var automaticCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Toggle("Backup automat săptămânal", isOn: Binding(get: { model.isEnabled }, set: { model.setEnabled($0) }))
                    .tint(Neon.cyan)
                if let status = model.statusText { Text(status).foregroundStyle(Neon.amber) }
                if let error = model.lastError { Text(error).foregroundStyle(Neon.red) }
                labeled("Ultimul backup", model.lastBackupAt.map(format) ?? String(localized: "niciunul încă"))
                if let next = model.nextDue { labeled("Următorul backup", format(next)) }
                Button("Fă backup acum") { Task { await model.runNow(context: context) } }
                    .buttonStyle(.glassProminent)
                    .disabled(model.isWorking)
                if model.isWorking { ProgressView().tint(Neon.cyan) }
            }
            .font(.subheadline).foregroundStyle(.white)
        }
    }

    private var passwordCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Parolă").font(.headline)
                Text(model.hasPassword ? "Parola este salvată în Keychain. Introdu una nouă ca s-o schimbi." : "Nicio parolă salvată.")
                    .foregroundStyle(model.hasPassword ? Neon.lime : Neon.amber)
                SecureField("Parolă (minim 8 caractere)", text: $model.password).textContentType(.newPassword)
                SecureField("Confirmă parola", text: $model.confirmation).textContentType(.newPassword)
                Text("Fără parolă, backup-ul nu poate fi restaurat. Aplicația nu o poate recupera; păstreaz-o într-un loc sigur.")
                    .font(.footnote).foregroundStyle(.white.opacity(0.7))
                Button("Salvează parola") { model.setPassword() }
                    .buttonStyle(.glass)
                    .disabled(model.password.isEmpty)
            }
            .font(.subheadline).foregroundStyle(.white)
        }
    }

    private var folderCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Folder").font(.headline)
                Text(folderLabel)
                Text("Dacă alegi un folder din iCloud Drive, copia criptată se sincronizează în iCloud.")
                    .font(.footnote).foregroundStyle(Neon.amber)
                Button("Alege folderul") { importer = .folder }.buttonStyle(.glass)
            }
            .font(.subheadline).foregroundStyle(.white)
        }
    }

    private var restoreCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Restaurare").font(.headline)
                Button("Alege fișierul de backup") { importer = .restore }.buttonStyle(.glass)
                if let name = model.restoreFileName { Text(name).foregroundStyle(Neon.cyan) }
                SecureField("Parola backup-ului", text: $model.restorePassword)
                Button("Restaurează…", role: .destructive) { confirmRestore = true }
                    .buttonStyle(.glass)
                    .disabled(!model.canRestore)
                if let summary = model.restoreSummary {
                    Text("Restaurat: \(summary.total) înregistrări.").foregroundStyle(Neon.lime)
                }
            }
            .font(.subheadline).foregroundStyle(.white)
        }
    }

    private var folderLabel: String {
        if !model.hasFolder { return String(localized: "Niciun folder ales.") }
        return model.folderName ?? String(localized: "Folderul ales nu mai este disponibil.")
    }

    private func labeled(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack { Text(title).foregroundStyle(.white.opacity(0.7)); Spacer(); Text(value) }
    }

    private func format(_ date: Date) -> String {
        date.formatted(.dateTime.day().month().year().hour().minute().locale(Locale(identifier: "ro_RO")))
    }
}

#Preview("Backup și restaurare") {
    if let container = try? PersistenceController.makeContainer(inMemory: true) {
        NavigationStack { BackupSettingsView() }.modelContainer(container)
    }
}
