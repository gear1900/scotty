@preconcurrency import AVFoundation
import SwiftUI
import UIKit

/// Live-Bild der Kamera im echten Seitenverhältnis des Fotos (4:3), mittig, schwarze Ränder.
/// Tipp = Fokus/Belichtung auf den Punkt (`beiTipp` bekommt den Punkt in Ansichtskoordinaten für die Anzeige),
/// Pinch = Zoom (`beiPinch` mit Faktor relativ zum Beginn; `nil` = Ende).
struct SucherVorschau: UIViewRepresentable {
    let sitzung: KameraSitzung
    var beiTipp: (@MainActor (CGPoint) -> Void)?
    var beiPinch: (@MainActor (Double?) -> Void)?

    func makeUIView(context: Context) -> SucherFlaeche {
        let v = SucherFlaeche()
        v.backgroundColor = .black
        v.vorschau.session = sitzung.session
        // Was man sieht, ist das Foto (4:3, wie die iPhone-Kamera): nichts abschneiden, schwarze Ränder oben/unten.
        v.vorschau.videoGravity = .resizeAspect
        v.sitzung = sitzung
        v.addGestureRecognizer(UITapGestureRecognizer(target: v, action: #selector(SucherFlaeche.getippt(_:))))
        v.addGestureRecognizer(UIPinchGestureRecognizer(target: v, action: #selector(SucherFlaeche.gekniffen(_:))))
        return v
    }

    func updateUIView(_ uiView: SucherFlaeche, context: Context) {
        uiView.beiTipp = beiTipp
        uiView.beiPinch = beiPinch
    }

    final class SucherFlaeche: UIView {
        weak var sitzung: KameraSitzung?
        var beiTipp: (@MainActor (CGPoint) -> Void)?
        var beiPinch: (@MainActor (Double?) -> Void)?

        @objc func getippt(_ g: UITapGestureRecognizer) {
            let p = g.location(in: self)
            sitzung?.fokussieren(auf: vorschau.captureDevicePointConverted(fromLayerPoint: p))
            beiTipp?(p)
        }

        @objc func gekniffen(_ g: UIPinchGestureRecognizer) {
            switch g.state {
            case .began, .changed: beiPinch?(Double(g.scale))
            default: beiPinch?(nil)
            }
        }

        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var vorschau: AVCaptureVideoPreviewLayer {
            // layerClass ist oben festgelegt.
            layer as! AVCaptureVideoPreviewLayer // swiftlint:disable:this force_cast
        }

        private var beobachter: NSObjectProtocol?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil, beobachter == nil {
                // Die Verbindung der Vorschau entsteht erst, wenn die Sitzung eingerichtet ist.
                beobachter = NotificationCenter.default.addObserver(
                    forName: AVCaptureSession.didStartRunningNotification, object: nil, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.ausrichten() }
                }
            }
            ausrichten()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            ausrichten()
        }

        /// App läuft nur im Hochformat: Bild der Rückkamera um 90° drehen.
        private func ausrichten() {
            if let v = vorschau.connection, v.isVideoRotationAngleSupported(90), v.videoRotationAngle != 90 {
                v.videoRotationAngle = 90
            }
        }

        deinit {
            if let beobachter { NotificationCenter.default.removeObserver(beobachter) }
        }
    }
}
