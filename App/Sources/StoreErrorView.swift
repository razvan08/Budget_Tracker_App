import SwiftUI

/// Ecran blocant când datele nu pot fi deschise. Datele de pe disc rămân neatinse.
struct StoreErrorView: View {
    let message: String
    let retry: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 56

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(.orange)
            Text("Datele nu au putut fi deschise")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            #if DEBUG
            // Detaliul tehnic (poate conține căi de fișier) doar în build-urile de dezvoltare.
            Text(message)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            #endif
            Text("Datele tale nu au fost șterse. Încearcă din nou sau repornește aplicația.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Reîncearcă", action: retry)
                .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}
