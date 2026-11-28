import BudgetCore
import SwiftUI
import WidgetKit

/// M0: ecran de verificare a pipeline-ului (contor persistent + diagnostic App Group).
/// Va fi înlocuit de Dashboard în M2/M4.
struct ContentView: View {
    @State private var probe = ProbeStore.loadRegisteringLaunch()
    @State private var animate = false

    var body: some View {
        ZStack {
            NeonBackground(animate: animate)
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

                diagnostics
            }
            .padding(24)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 6).repeatForever(autoreverses: true)) { animate = true }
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

/// Fundal mesh-gradient neon animat.
struct NeonBackground: View {
    var animate: Bool

    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [animate ? 0.7 : 0.3, animate ? 0.4 : 0.6], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ],
            colors: [
                .black, .indigo, .black,
                .purple, .cyan.opacity(0.8), .pink.opacity(0.7),
                .black, .blue, .black,
            ]
        )
    }
}

#Preview {
    ContentView()
}
