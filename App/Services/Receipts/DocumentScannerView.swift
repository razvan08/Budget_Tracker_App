import SwiftUI
import UIKit
import VisionKit

/// Componentă minimală peste `VNDocumentCameraViewController`. UI-ul de review vine separat.
struct DocumentScannerView: UIViewControllerRepresentable {
    let onFinish: @MainActor ([CGImage]) -> Void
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

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish, onCancel: onCancel, onError: onError)
    }

    @MainActor
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: @MainActor ([CGImage]) -> Void
        let onCancel: @MainActor () -> Void
        let onError: @MainActor (Error) -> Void

        init(
            onFinish: @escaping @MainActor ([CGImage]) -> Void,
            onCancel: @escaping @MainActor () -> Void,
            onError: @escaping @MainActor (Error) -> Void
        ) {
            self.onFinish = onFinish
            self.onCancel = onCancel
            self.onError = onError
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan
        ) {
            var images: [CGImage] = []
            for index in 0..<scan.pageCount {
                if let cgImage = scan.imageOfPage(at: index).cgImage { images.append(cgImage) }
            }
            onFinish(images)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onCancel()
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFailWithError error: Error
        ) {
            onError(error)
        }
    }
}
