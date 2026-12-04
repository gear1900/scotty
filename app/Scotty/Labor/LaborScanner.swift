import SwiftUI
import UIKit
@preconcurrency import Vision
import VisionKit

/// Befund scannen mit dem Dokumentenscanner von iOS (erkennt die Blattkanten, mehrere Seiten möglich). Die Texterkennung
/// läuft auf dem iPhone; das Foto des Befunds wird nicht gespeichert, nur die erkannten Werte.
struct LaborScanner: UIViewControllerRepresentable {
    let fertig: ([UIImage]?) -> Void

    static var verfuegbar: Bool { VNDocumentCameraViewController.isSupported }

    func makeCoordinator() -> Helfer { Helfer(fertig: fertig) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let c = VNDocumentCameraViewController()
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ c: VNDocumentCameraViewController, context: Context) {}

    final class Helfer: NSObject, VNDocumentCameraViewControllerDelegate {
        let fertig: ([UIImage]?) -> Void
        init(fertig: @escaping ([UIImage]?) -> Void) { self.fertig = fertig }

        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            fertig((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }

        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { fertig(nil) }

        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { fertig(nil) }
    }
}

enum LaborErkennung {
    /// Liest den Text aller Seiten und setzt ihn zu Tabellenzeilen zusammen.
    static func zeilen(_ seiten: [UIImage]) async -> [String] {
        let bilder = seiten.compactMap(\.cgImage)
        return await Task.detached(priority: .userInitiated) { () -> [String] in
            var alle: [String] = []
            for bild in bilder {
                let anfrage = VNRecognizeTextRequest()
                anfrage.recognitionLevel = .accurate
                anfrage.recognitionLanguages = ["de-DE", "en-US"]
                anfrage.usesLanguageCorrection = false   // Kürzel wie „GPT“ oder „MCV“ nicht „verbessern“
                try? VNImageRequestHandler(cgImage: bild, options: [:]).perform([anfrage])
                let stuecke = (anfrage.results ?? []).compactMap { b -> LaborLeser.Stueck? in
                    guard let text = b.topCandidates(1).first?.string else { return nil }
                    let r = b.boundingBox   // Ursprung unten links
                    return LaborLeser.Stueck(text: text, x: r.minX, y: 1 - r.midY, hoehe: r.height)
                }
                alle += LaborLeser.zeilen(stuecke)
            }
            return alle
        }.value
    }

    /// Beispieltext eines Befunds für Simulator und Bildschirmfotos (dort gibt es keinen Scanner).
    static let beispiel: [String] = [
        "Labor Beispiel GmbH  Befund", "Abnahme: 20.11.2026  08:15",
        "Hämoglobin  15,1  g/dl  13,5 - 17,5", "Leukozyten  6,2  /nl  4,0 - 10,0", "Thrombozyten  241  /nl  150 - 400",
        "MCV  88  fl  80 - 98", "Ferritin  28  µg/l  30 - 300", "Vitamin B12  412  pg/ml  200 - 900",
        "25-OH-Vitamin D  17  ng/ml  20 - 60", "TSH basal  1,84  mU/l  0,40 - 4,00", "HbA1c  5,2  %  4,0 - 5,6",
        "Glukose  91  mg/dl  70 - 99", "Cholesterin gesamt  188  mg/dl  < 200", "LDL-Cholesterin  121  mg/dl  < 130",
        "HDL-Cholesterin  52  mg/dl  > 40", "Triglyzeride  96  mg/dl  < 150", "GOT (AST)  31  U/l  < 50",
        "GPT (ALT)  27  U/l  < 50", "Gamma-GT  22  U/l  < 60", "Kreatinin  1,24  mg/dl  0,70 - 1,20", "CRP  0,8  mg/l  < 5,0",
    ]
}
