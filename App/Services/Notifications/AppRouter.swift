import Foundation
import Observation

enum AppTab: Hashable {
    case dashboard, transactions, manage, diagnostic
}

/// Navigare declanșată din exterior (tap pe notificare). `RootView` / `TransactionsView` o observă.
@MainActor @Observable
final class AppRouter {
    static let shared = AppRouter()

    var selectedTab: AppTab = .dashboard
    /// Setat de notificare; consumat (readus pe `false`) de `TransactionsView` după ce deschide inbox-ul.
    var pendingInboxRequested = false
    /// Tranzacția de deschis în editor (tap pe o plată deja confirmată); consumat de `TransactionsView`.
    var editTransactionID: UUID?

    func openPendingInbox(focus id: UUID?) {
        selectedTab = .transactions
        pendingInboxRequested = true
    }

    func openTransaction(_ id: UUID) {
        selectedTab = .transactions
        editTransactionID = id
    }
}
