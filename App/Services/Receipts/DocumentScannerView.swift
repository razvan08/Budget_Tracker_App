import SwiftUI
import UIKit
import VisionKit

/// Componentă minimală peste `VNDocumentCameraViewController`. UI-ul de review vine separat.
struct DocumentScannerView: UIViewControllerRepresentable {
    let onFinish: @MainActor ([SendableImage]) -> Void
    let onCancel: @MainActor () -> Void
    let onError: @MainActor (Error) -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        guard VNDocumentCameraViewController.isSupported else {
            let title = String(localized: "Scanner indisponibil")
            let detail = String(localized: "Acest dispozitiv nu poate scana documente.")
            let unavailable = ContentUnavailableView(title, systemImage: "camera.fill", description: Text(detail))
            return UIHostingController(rootView: unavailable)
        }
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.onFinish = onFinish
        coordinator.onCancel = onCancel
        coordinator.onError = onError
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish, onCancel: onCancel, onError: onError)
    }

    @MainActor
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        var onFinish: @MainActor ([SendableImage]) -> Void
        var onCancel: @MainActor () -> Void
        var onError: @MainActor (Error) -> Void

        // Protocolul delegate VisionKit nu e MainActor-isolated în SDK, dar VisionKit îl apelează pe main thread:
        // metodele delegate sunt `nonisolated` și intră în izolarea MainActor cu `MainActor.assumeIsolated`.
        init(
            onFinish: @escaping @MainActor ([SendableImage]) -> Void,
            onCancel: @escaping @MainActor () -> Void,
            onError: @escaping @MainActor (Error) -> Void
        ) {
            self.onFinish = onFinish
            self.onCancel = onCancel
            self.onError = onError
        }

        nonisolated func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan
        ) {
            // `scan` nu e Sendable: extragem paginile aici (VisionKit apelează pe main thread)
            // și trimitem în izolarea MainActor doar `[SendableImage]`.
            let images = Self.pages(of: scan)
            MainActor.assumeIsolated { onFinish(images) }
        }

        nonisolated private static func pages(of scan: VNDocumentCameraScan) -> [SendableImage] {
            var images: [SendableImage] = []
            for index in 0..<scan.pageCount {
                let upright = normalized(scan.imageOfPage(at: index))
                if let cgImage = upright.cgImage { images.append(SendableImage(image: cgImage)) }
            }
            return images
        }

        /// `cgImage` ignoră `imageOrientation`: redesenăm imaginea ca să fie `.up`.
        nonisolated private static func normalized(_ image: UIImage) -> UIImage {
            guard image.imageOrientation != .up else { return image }
            let format = UIGraphicsImageRendererFormat()
            format.scale = image.scale
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
            return renderer.image { _ in image.draw(at: .zero) }
        }

        nonisolated func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            MainActor.assumeIsolated { onCancel() }
        }

        nonisolated func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFailWithError error: Error
        ) {
            MainActor.assumeIsolated { onError(error) }
        }
    }
}
