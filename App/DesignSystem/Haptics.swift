import SwiftUI

/// Tipuri de feedback haptic folosite în aplicație.
enum HapticKind {
    case success   // la salvare
    case warning   // la depășire de buget
    case selection // la scrub în chart / selecții
    case increase  // valoare care crește (ex. pas la stepper)
    case keyTap    // tastă de la tastatura numerică

    var feedback: SensoryFeedback {
        switch self {
        case .success: .success
        case .warning: .warning
        case .selection: .selection
        case .increase: .increase
        case .keyTap: .impact(weight: .light)
        }
    }
}

extension View {
    /// Declanșează haptic când `trigger` se schimbă (peste `.sensoryFeedback`).
    func haptic<T: Equatable>(_ kind: HapticKind, trigger: T) -> some View {
        sensoryFeedback(kind.feedback, trigger: trigger)
    }

    /// Ca mai sus, dar se declanșează doar când `condition(old, new)` e adevărată.
    func haptic<T: Equatable>(
        _ kind: HapticKind, trigger: T, condition: @escaping (_ old: T, _ new: T) -> Bool
    ) -> some View {
        sensoryFeedback(kind.feedback, trigger: trigger, condition: condition)
    }
}

#Preview("Haptics") {
    struct Demo: View {
        @State private var n = 0
        var body: some View {
            ZStack {
                NeonBackground().ignoresSafeArea()
                Button("Succes") { n += 1 }
                    .buttonStyle(.glassProminent)
                    .haptic(.success, trigger: n)
            }
        }
    }
    return Demo()
}
