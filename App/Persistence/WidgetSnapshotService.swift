import Foundation
import SwiftData
import WidgetKit

/// Scrie snapshot-ul pentru widget-uri (ADR-0003) și cere reîncărcarea timeline-urilor.
/// Erorile se înghit: widget-ul rămâne cu ultimul snapshot valid sau afișează „Deschide aplicația”.
/// Nu loghează date financiare.
@MainActor
final class WidgetSnapshotService {
    static let shared = WidgetSnapshotService()

    private let fileURL: URL
    private let reload: @MainActor () -> Void
    private let debounce: Duration
    private var refreshTask: Task<Void, Never>?
    private var observerTask: Task<Void, Never>?

    init(fileURL: URL = WidgetSnapshotFile.defaultURL,
         debounce: Duration = .seconds(1),
         reload: @escaping @MainActor () -> Void = { WidgetCenter.shared.reloadAllTimelines() }) {
        self.fileURL = fileURL
        self.debounce = debounce
        self.reload = reload
    }

    /// Construiește și scrie imediat (fără debounce). Reload doar dacă fișierul s-a schimbat.
    func refreshNow(context: ModelContext, now: Date = Date(), calendar: Calendar = .current) {
        do {
            let snapshot = try WidgetSnapshotBuilder.make(context: context, now: now, calendar: calendar)
            try? FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if try WidgetSnapshotFile.save(snapshot, to: fileURL) {
                reload()
            }
        } catch {
            // Intenționat tăcut: snapshot-ul e regenerabil, iar eroarea nu trebuie să afecteze aplicația.
        }
    }

    /// Debounce: ultimul apel dintr-o fereastră de ~1 s declanșează un singur `refreshNow`.
    func scheduleRefresh(container: ModelContainer) {
        refreshTask?.cancel()
        let delay = debounce
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.refreshNow(context: container.mainContext)
        }
    }

    /// Observă `ModelContext.didSave` din proces. Idempotent.
    func startObserving(container: ModelContainer) {
        guard observerTask == nil else { return }
        observerTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: ModelContext.didSave) {
                self?.scheduleRefresh(container: container)
            }
        }
    }

    func stopObserving() {
        observerTask?.cancel()
        observerTask = nil
        refreshTask?.cancel()
        refreshTask = nil
    }

    /// Doar reîncarcă timeline-urile (ex. la comutarea blocării aplicației).
    func reloadWidgetsOnly() {
        reload()
    }
}
