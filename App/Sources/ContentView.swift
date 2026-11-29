import BudgetCore
import SwiftUI
import WidgetKit

/// M0: ecran de verificare a pipeline-ului (contor persistent + diagnostic App Group).
/// Va fi înlocuit de Dashboard în M2/M4.
struct ContentView: View {
    @State private var probe = ProbeStore.loadRegisteringLaunch()
    @State private var showAddExpense = false

    var body: some View {
        ZStack {
            NeonBackground()
                .ignoresSafeArea()

            VStack(spacing: 28) {
                Text("Buget")
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .foregroundStyle(.white)

                VStack(spacing: 8) {
                    Text("\(probe.counter)")
                        .font(.system(size: 96, weight: .heavy, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(value: Double(probe.counter)))
                        .foregroundStyle(.white)
                    Text("Contor de test — trebuie să rămână după update")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.7))
                }
                .padding(32)
                .frame(maxWidth: .infinity)
                .glassEffect(.regular.tint(.cyan.opacity(0.15)), in: .rect(cornerRadius: 32))

                Button {
                    increment()
                } label: {
                    Label("Incrementează", systemImage: "plus")
                        .font(.headline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(.cyan)
                .sensoryFeedback(.increase, trigger: probe.counter)

                Button {
                    showAddExpense = true
                } label: {
                    Label("Adaugă cheltuială", systemImage: "plus")
                        .font(.headline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)

                diagnostics
            }
            .padding(24)
        }
        .sheet(isPresented: $showAddExpense) {
            AddExpenseView()
        }
    }

    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 6) {
            row("Build curent", probe.lastSeenBuild)
            row("Primul build", probe.firstSeenBuild)
            row("Update-uri detectate", "\(probe.updateCount)")
            row("App Group", AppGroup.isAvailable ? "OK" : "INDISPONIBIL ⚠️")
            row("Exemplu parser", AmountParser.parse("45,99 RON").map { "\($0.decimal) \($0.currency.rawValue)" } ?? "-")
        }
        .font(.caption.monospaced())
        .foregroundStyle(.white.opacity(0.85))
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).bold()
        }
    }

    private func increment() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
            probe.counter += 1
            probe.updatedAt = .now
        }
        try? ProbeStore.save(probe)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

#Preview {
    ContentView()
}
