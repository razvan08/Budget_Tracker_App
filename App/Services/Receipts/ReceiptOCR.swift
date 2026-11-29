import CoreGraphics
import Foundation
import Vision

/// `CGImage` e imutabil după creare, dar SDK-ul nu garantează `Sendable`; wrapper-ul permite trecerea între
/// task-uri și actori (OCR în fundal, livrare din UI). Nu expune nicio mutație.
struct SendableImage: @unchecked Sendable {
    let image: CGImage
}

/// OCR on-device cu Vision. Fără rețea, fără logare: textul recunoscut nu iese din apelant.
enum ReceiptOCR {
    /// Limbile dorite, în ordinea priorității; se păstrează doar cele suportate de runtime.
    static let preferredLanguages: [String] = ["ro-RO", "en-US"]

    private struct Fragment {
        let text: String
        let midY: Double
        let minX: Double
        let height: Double
    }

    /// Text pe linii, de sus în jos. Rulează în afara actorului apelant. Gol dacă OCR-ul eșuează.
    static func recognizeText(in image: CGImage) async -> String {
        let box = SendableImage(image: image)
        return await Task.detached(priority: .userInitiated) {
            recognizeSync(box.image)
        }.value
    }

    /// Variantă sincronă (apelată doar din fundal).
    static func recognizeSync(_ image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let languages = supportedLanguages(for: request)
        if !languages.isEmpty { request.recognitionLanguages = languages }

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return ""
        }
        let observations: [VNRecognizedTextObservation] = request.results ?? []
        var fragments: [Fragment] = []
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let box = observation.boundingBox
            let fragment = Fragment(
                text: candidate.string, midY: Double(box.midY), minX: Double(box.minX), height: Double(box.height))
            fragments.append(fragment)
        }
        return join(fragments)
    }

    private static func supportedLanguages(for request: VNRecognizeTextRequest) -> [String] {
        guard let supported = try? request.supportedRecognitionLanguages() else { return [] }
        let lowered = supported.map { $0.lowercased() }
        return preferredLanguages.filter { lowered.contains($0.lowercased()) }
    }

    /// Vision are originea jos-stânga: sortăm descrescător după Y, apoi grupăm fragmentele de pe același rând.
    private static func join(_ fragments: [Fragment]) -> String {
        let sorted = fragments.sorted { $0.midY > $1.midY }
        var rows: [[Fragment]] = []
        for fragment in sorted {
            if let first = rows.last?.first, abs(first.midY - fragment.midY) < max(first.height, fragment.height) * 0.5 {
                rows[rows.count - 1].append(fragment)
            } else {
                rows.append([fragment])
            }
        }
        let lines: [String] = rows.map { row in
            row.sorted { $0.minX < $1.minX }.map(\.text).joined(separator: " ")
        }
        return lines.joined(separator: "\n")
    }
}
