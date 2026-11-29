import Foundation
import Observation

enum AppTab: Hashable {
    case transactions, manage, diagnostic
}

/// Navigare declanșată din exterior (tap pe notificare). `RootView` / `TransactionsView` o observă.
@MainActor @Observable
final class AppRouter {
    static let shared = AppRouter()

    var selectedTab: AppTab = .transactions
    /// Setat de notificare; consumat (readus pe `false`) de `TransactionsView` după ce deschide inbox-ul.
    var pendingInboxRequested = false
    var focusTransactionID: UUID?

    func openPendingInbox(focus id: UUID?) {
        selectedTab = .transactions
        focusTransactionID = id
        pendingInboxRequested = true
    }
}
