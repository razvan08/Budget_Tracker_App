import SwiftData
import SwiftUI
import VisionKit

/// Scanner → procesare („Citesc bonul…”) → review. Nu scrie nimic pe disc înainte de „Salvează”.
struct ReceiptScanFlow: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var phase: Phase = .scanning
    @State private var processingTask: Task<Void, Never>?

    enum Phase {
        case scanning
        case processing
        case review(ReceiptReviewModel)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground().ignoresSafeArea()
                content
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .onDisappear { processingTask?.cancel() }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .scanning: scanner
        case .processing: processing
        case .review(let model): ReceiptReviewView(model: model, onClose: { dismiss() })
        case .failed(let message): failure(message)
        }
    }

    @ViewBuilder
    private var scanner: some View {
        if VNDocumentCameraViewController.isSupported {
            DocumentScannerView(
                onFinish: { images in process(images) },
                onCancel: { dismiss() },
                onError: { _ in phase = .failed(Self.cameraErrorText) }
            )
            .ignoresSafeArea()
        } else {
            failure(String(localized: "Acest dispozitiv nu poate scana documente."))
        }
    }

    private var processing: some View {
        VStack(spacing: Spacing.l) {
            ProgressView().controlSize(.large).tint(Neon.cyan)
            Text("Citesc bonul…").font(.headline).foregroundStyle(.white)
            Button("Anulează") { cancelProcessing() }.buttonStyle(.glass)
        }
        .accessibilityElement(children: .combine)
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: Spacing.l) {
            EmptyState(
                symbol: "camera.fill",
                title: String(localized: "Scanner indisponibil"),
                message: message)
            Button("Închide") { dismiss() }.buttonStyle(.glass)
        }
        .padding(Spacing.l)
    }

    private static var cameraErrorText: String {
        String(localized: "Nu am putut folosi camera. Verifică permisiunea din Setări și încearcă din nou.")
    }

    private func process(_ images: [SendableImage]) {
        guard !images.isEmpty else {
            phase = .failed(String(localized: "Nu am primit nicio pagină de la scanner."))
            return
        }
        phase = .processing
        let calendar = Calendar.current
        processingTask = Task {
            let result = await ReceiptScanner().process(images: images, calendar: calendar)
            guard !Task.isCancelled else { return }
            let model = ReceiptReviewModel(result: result, context: context, calendar: calendar)
            phase = .review(model)
        }
    }

    private func cancelProcessing() {
        processingTask?.cancel()
        processingTask = nil
        dismiss()
    }
}
