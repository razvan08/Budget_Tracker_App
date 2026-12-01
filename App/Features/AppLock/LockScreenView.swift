import SwiftUI

/// Ce acoperă conținutul aplicației. Blocarea are prioritate, apoi scutul de confidențialitate.
enum LockOverlay: Equatable {
    case none, shield, lock

    static func resolve(scenePhase: ScenePhase, isLocked: Bool) -> LockOverlay {
        if isLocked { return .lock }
        return scenePhase == .active ? .none : .shield
    }
}

/// Ecran de blocare opac, afișat peste tot conținutul cât timp `appLock.isLocked`.
struct LockScreenView: View {
    let appLock: AppLockController

    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 56

    var body: some View {
        ZStack {
            Color.black
            NeonBackground()
            VStack(spacing: Spacing.l) {
                Image(systemName: "lock.fill")
                    .font(.system(size: iconSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
                Text("Buget e blocat")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                    .foregroundStyle(.white)
                Button {
                    Task { await appLock.unlock(userInitiated: true) }
                } label: {
                    Text("Deblochează")
                        .font(.headline)
                        .padding(.horizontal, Spacing.l)
                        .padding(.vertical, Spacing.xs)
                }
                .buttonStyle(.glassProminent)
            }
            .padding(Spacing.l)
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
    }
}

#Preview("Blocat") {
    LockScreenView(appLock: AppLockController())
}
