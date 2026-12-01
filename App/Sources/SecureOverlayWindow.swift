import SwiftUI
import UIKit

/// Fereastră UIKit separată, deasupra a tot (inclusiv sheet-uri și fullScreenCover), pentru scutul de
/// confidențialitate și ecranul de blocare. Actualizarea e SINCRONĂ: la apariție nu există fade-in,
/// ca snapshot-ul din app switcher să nu prindă transparență; fade scurt doar la dispariție.
@MainActor
final class SecureOverlayController {
    private var window: UIWindow?
    private var host: UIHostingController<SecureOverlayContent>?

    func update(_ overlay: LockOverlay, appLock: AppLockController) {
        guard let window = ensureWindow(overlay: overlay, appLock: appLock), let host else { return }
        host.rootView = SecureOverlayContent(overlay: overlay, appLock: appLock)

        if overlay == .none {
            window.isUserInteractionEnabled = false
            setOtherWindowsAccessibilityHidden(false, except: window)
            host.view.accessibilityViewIsModal = false
            guard !window.isHidden else { return }
            UIView.animate(
                withDuration: 0.15,
                animations: { window.alpha = 0 },
                completion: { [weak window] _ in
                    // Dacă între timp a reapărut un overlay, alpha e deja 1 și fereastra rămâne vizibilă.
                    guard let window, window.alpha == 0 else { return }
                    window.isHidden = true
                })
        } else {
            window.layer.removeAllAnimations()
            window.alpha = 1
            window.isUserInteractionEnabled = true
            window.isHidden = false
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            // VoiceOver nu are voie să ajungă la ferestrele de dedesubt (sheet-uri cu sume).
            host.view.accessibilityViewIsModal = true
            setOtherWindowsAccessibilityHidden(true, except: window)
            if overlay == .lock {
                UIAccessibility.post(notification: .screenChanged, argument: host.view)
            }
            // Tastatura aplicației nu trebuie să rămână deschisă sub overlay.
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }

    private func setOtherWindowsAccessibilityHidden(_ hidden: Bool, except overlayWindow: UIWindow) {
        for other in overlayWindow.windowScene?.windows ?? [] where other !== overlayWindow {
            other.accessibilityElementsHidden = hidden
        }
    }

    private func ensureWindow(overlay: LockOverlay, appLock: AppLockController) -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard
            let scene = scenes.first(where: { $0.activationState == .foregroundActive })
                ?? scenes.first(where: { $0.activationState == .foregroundInactive })
                ?? scenes.first
        else { return window }
        if let window {
            // Lansare la rece din notificare: fereastra a putut fi legată de o scenă încă neactivă / înlocuită.
            if window.windowScene !== scene { window.windowScene = scene }
            return window
        }

        let host = UIHostingController(
            rootView: SecureOverlayContent(overlay: overlay, appLock: appLock))
        host.view.backgroundColor = .clear
        host.overrideUserInterfaceStyle = .dark
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = true
        window.isUserInteractionEnabled = false
        self.window = window
        self.host = host
        return window
    }
}

/// Conținutul ferestrei: transparent când nu e nimic de acoperit.
struct SecureOverlayContent: View {
    let overlay: LockOverlay
    let appLock: AppLockController

    var body: some View {
        switch overlay {
        case .none: Color.clear
        case .shield: PrivacyShield()
        case .lock: LockScreenView(appLock: appLock)
        }
    }
}
