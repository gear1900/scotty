@preconcurrency import AVFoundation
import ImageIO
import SwiftUI
import UIKit

/// Kleine eigene Kamera für das Statusbild: Front- oder Rückkamera, ein Foto, sonst nichts. Bewusst getrennt von der
/// Schnellkamera (`KameraSitzung`), damit deren Zoom, Kamerataste und Sofortauslösung unberührt bleiben.
final class StatusKamera: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let ausgabe = AVCapturePhotoOutput()
    private let schlange = DispatchQueue(label: "de.jopfattheicher.scotty.statusbild", qos: .userInitiated)
    private var eingang: AVCaptureDeviceInput?
    private var fertig: (@Sendable (Data?) -> Void)?

    func starten(vorn: Bool) {
        schlange.async { [self] in
            einrichten(vorn: vorn)
            if !session.isRunning { session.startRunning() }
        }
    }

    func anhalten() {
        schlange.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }

    private func einrichten(vorn: Bool) {
        let lage: AVCaptureDevice.Position = vorn ? .front : .back
        if eingang?.device.position == lage { return }
        session.beginConfiguration()
        session.sessionPreset = .photo
        if let alt = eingang { session.removeInput(alt) }
        eingang = nil
        if let geraet = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: lage),
           let neu = try? AVCaptureDeviceInput(device: geraet), session.canAddInput(neu) {
            session.addInput(neu)
            eingang = neu
        }
        if !session.outputs.contains(ausgabe), session.canAddOutput(ausgabe) { session.addOutput(ausgabe) }
        // Hochformat: Sucher und Foto zeigen denselben Ausschnitt.
        if let v = ausgabe.connection(with: .video), v.isVideoRotationAngleSupported(90) { v.videoRotationAngle = 90 }
        session.commitConfiguration()
    }

    /// Nimmt ein Foto auf. Der Rückruf kommt auf einer Hintergrund-Warteschlange; `nil`, wenn es nicht geklappt hat.
    func aufnehmen(_ fertig: @escaping @Sendable (Data?) -> Void) {
        schlange.async { [self] in
            guard eingang != nil, session.isRunning else { fertig(nil); return }
            self.fertig = fertig
            ausgabe.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let daten = error == nil ? photo.fileDataRepresentation() : nil
        schlange.async { [self] in
            let rueckruf = fertig
            fertig = nil
            rueckruf?(daten)
        }
    }
}

/// Sucherbild der Statusbild-Kamera (füllt die Fläche, Frontkamera gespiegelt wie ein Spiegel).
struct StatusSucher: UIViewRepresentable {
    let session: AVCaptureSession

    final class Flaeche: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var vorschau: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> Flaeche {
        let v = Flaeche()
        v.vorschau.session = session
        v.vorschau.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ v: Flaeche, context: Context) {
        if let c = v.vorschau.connection, c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
    }
}

/// Umriss einer stehenden Person von vorn, als Hilfe für immer denselben Abstand und Ausschnitt. Im Einheitsrechteck
/// gezeichnet: Kopf oben bei 6 %, Füße unten bei 94 %.
struct KoerperUmriss: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        var pfad = Path()
        pfad.addEllipse(in: CGRect(x: r.minX + 0.425 * r.width, y: r.minY + 0.06 * r.height,
                                   width: 0.15 * r.width, height: 0.115 * r.height))
        // Linke Körperhälfte von der Schulter abwärts, dann gespiegelt zurück.
        let links: [(CGFloat, CGFloat)] = [
            (0.47, 0.178), (0.455, 0.20), (0.33, 0.225), (0.285, 0.26), (0.26, 0.40), (0.225, 0.52), (0.245, 0.545),
            (0.275, 0.53), (0.315, 0.41), (0.345, 0.30), (0.365, 0.40), (0.375, 0.47), (0.355, 0.55), (0.36, 0.72),
            (0.375, 0.90), (0.355, 0.935), (0.445, 0.94), (0.455, 0.90), (0.47, 0.74), (0.495, 0.585),
        ]
        pfad.move(to: p(links[0].0, links[0].1))
        for q in links.dropFirst() { pfad.addLine(to: p(q.0, q.1)) }
        for q in links.reversed() { pfad.addLine(to: p(1 - q.0, q.1)) }
        pfad.closeSubpath()
        return pfad
    }
}

/// Fertiges Foto in die Form bringen, in der es gespeichert wird: aufrecht, Frontkamera gespiegelt (so wie der Sucher
/// es zeigt, damit das eingeblendete letzte Bild deckungsgleich liegt), längste Kante höchstens 1.800 Pixel.
enum StatusbildForm {
    @MainActor
    static func jpeg(_ daten: Data, spiegeln: Bool) -> Data? {
        guard let roh = UIImage(data: daten) else { return nil }
        let faktor = min(1, 1800 / max(roh.size.width, roh.size.height))
        let groesse = CGSize(width: (roh.size.width * faktor).rounded(), height: (roh.size.height * faktor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let bild = UIGraphicsImageRenderer(size: groesse, format: format).image { k in
            if spiegeln {
                k.cgContext.translateBy(x: groesse.width, y: 0)
                k.cgContext.scaleBy(x: -1, y: 1)
            }
            roh.draw(in: CGRect(origin: .zero, size: groesse))
        }
        return bild.jpegData(compressionQuality: 0.85)
    }

    /// Gezeichnetes Beispielbild für Simulator und Bildschirmfotos (dort gibt es keine Kamera).
    @MainActor
    static func beispiel(nummer: Int) -> Data {
        let groesse = CGSize(width: 900, height: 1200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let bild = UIGraphicsImageRenderer(size: groesse, format: format).image { k in
            UIColor(white: 0.80 - 0.01 * CGFloat(nummer % 4), alpha: 1).setFill()
            k.fill(CGRect(origin: .zero, size: groesse))
            UIColor(white: 0.66, alpha: 1).setFill()
            k.fill(CGRect(x: 0, y: groesse.height * 0.9, width: groesse.width, height: groesse.height * 0.1))
            // Die Figur wird über die Bilder etwas breiter – so sieht man im Zeitraffer eine Veränderung.
            let breite = 0.86 + 0.012 * CGFloat(nummer)
            let rahmen = CGRect(x: groesse.width * (1 - breite) / 2, y: 0, width: groesse.width * breite, height: groesse.height)
            UIColor(red: 0.36, green: 0.40, blue: 0.46, alpha: 1).setFill()
            UIBezierPath(cgPath: KoerperUmriss().path(in: rahmen).cgPath).fill()
        }
        return bild.jpegData(compressionQuality: 0.85) ?? Data()
    }
}

/// Lädt Statusbilder verkleinert (für Raster und Zeitraffer), mit kleinem Zwischenspeicher.
@MainActor
enum StatusbildLader {
    private static let speicher = NSCache<NSString, UIImage>()

    static func bild(_ url: URL, kante: CGFloat) -> UIImage? {
        let schluessel = "\(url.path)|\(Int(kante))" as NSString
        if let b = speicher.object(forKey: schluessel) { return b }
        let optionen: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: kante,
        ]
        guard let quelle = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(quelle, 0, optionen as CFDictionary) else { return nil }
        let b = UIImage(cgImage: cg)
        speicher.setObject(b, forKey: schluessel)
        return b
    }

    static func vergessen() { speicher.removeAllObjects() }
}
