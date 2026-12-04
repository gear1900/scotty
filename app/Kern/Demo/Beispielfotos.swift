import CoreGraphics
import Foundation

/// Gezeichnete Beispielfotos (flache Darstellungen) als Kamera-Ersatz im Simulator und für den Demo-Modus.
/// Liefert JPEG-Daten, 1600 × 1200 px.
public enum Beispielfotos {
    public static let breite = 1600
    public static let hoehe = 1200

    /// Beispielfoto zu einer Art. `variante` verändert Farben leicht (z. B. verschiedene Geräte).
    public static func jpeg(_ art: Art, variante: Int = 0) -> Data {
        let farbraum = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let c = CGContext(data: nil, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: 0,
                                space: farbraum, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return Data() }
        switch art {
        case .essen: zeichneEssen(c, variante)
        case .getraenk: zeichneGetraenk(c, variante)
        case .training: zeichneTraining(c, variante)
        case .waage: zeichneWaage(c)
        case .supplement: zeichneSupplement(c)
        case .sonstiges: zeichneSonstiges(c)
        }
        guard let bild = c.makeImage(), let d = try? Bildverkleinerung.jpeg(aus: bild, qualitaet: 0.85) else { return Data() }
        return d
    }

    // MARK: Zeichnungen

    private static func farbe(_ r: Double, _ g: Double, _ b: Double) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    private static func flaeche(_ c: CGContext, _ f: CGColor) {
        c.setFillColor(f)
        c.fill(CGRect(x: 0, y: 0, width: breite, height: hoehe))
    }

    private static func ellipse(_ c: CGContext, _ f: CGColor, _ x: Double, _ y: Double, _ b: Double, _ h: Double) {
        c.setFillColor(f)
        c.fillEllipse(in: CGRect(x: x, y: y, width: b, height: h))
    }

    private static func rechteck(_ c: CGContext, _ f: CGColor, _ x: Double, _ y: Double, _ b: Double, _ h: Double, radius: Double = 0) {
        c.setFillColor(f)
        let r = CGRect(x: x, y: y, width: b, height: h)
        c.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
        c.fillPath()
    }

    private static func zeichneEssen(_ c: CGContext, _ v: Int) {
        flaeche(c, farbe(0.55, 0.40, 0.28))                                   // Holztisch
        for i in 0..<8 { rechteck(c, farbe(0.52, 0.37, 0.26), 0, Double(i) * 160 + 40, 1600, 6) }
        ellipse(c, farbe(0.93, 0.93, 0.91), 330, 130, 940, 940)              // Teller
        ellipse(c, farbe(0.98, 0.98, 0.97), 400, 200, 800, 800)
        ellipse(c, v % 2 == 0 ? farbe(0.62, 0.36, 0.22) : farbe(0.85, 0.62, 0.30), 520, 520, 380, 250) // Fleisch / Schnitzel
        for (x, y) in [(760.0, 330.0), (840.0, 400.0), (700.0, 380.0), (900.0, 300.0)] {
            ellipse(c, farbe(0.30, 0.58, 0.25), x, y, 150, 120)              // Salat
        }
        for (x, y) in [(560.0, 330.0), (610.0, 300.0), (520.0, 400.0)] {
            ellipse(c, farbe(0.95, 0.80, 0.35), x, y, 110, 90)               // Kartoffeln
        }
        rechteck(c, farbe(0.75, 0.75, 0.77), 1330, 200, 40, 800, radius: 20) // Besteck
        rechteck(c, farbe(0.75, 0.75, 0.77), 220, 200, 40, 800, radius: 20)
    }

    private static func zeichneGetraenk(_ c: CGContext, _ v: Int) {
        flaeche(c, farbe(0.86, 0.84, 0.80))
        rechteck(c, farbe(0.78, 0.76, 0.72), 0, 0, 1600, 360)
        let inhalt = v % 2 == 0 ? farbe(0.36, 0.22, 0.14) : farbe(0.55, 0.75, 0.90)
        rechteck(c, farbe(0.95, 0.95, 0.96), 560, 220, 480, 760, radius: 40) // Glas / Becher
        rechteck(c, inhalt, 590, 250, 420, 560, radius: 24)
        rechteck(c, farbe(1, 1, 1), 1040, 520, 120, 260, radius: 60)         // Henkel
        rechteck(c, farbe(0.86, 0.84, 0.80), 1040, 570, 70, 160, radius: 35)
    }

    private static func zeichneTraining(_ c: CGContext, _ v: Int) {
        flaeche(c, farbe(0.22, 0.23, 0.25))                                   // Studio-Wand
        rechteck(c, farbe(0.16, 0.16, 0.17), 0, 0, 1600, 380)                // Boden
        let gestell = v % 2 == 0 ? farbe(0.75, 0.12, 0.12) : farbe(0.15, 0.35, 0.65)
        rechteck(c, gestell, 300, 300, 60, 700)                              // Ständer
        rechteck(c, gestell, 1240, 300, 60, 700)
        rechteck(c, farbe(0.10, 0.10, 0.10), 420, 330, 760, 110, radius: 30) // Bank
        rechteck(c, farbe(0.30, 0.30, 0.30), 760, 200, 60, 140)
        rechteck(c, farbe(0.80, 0.80, 0.82), 120, 840, 1360, 34, radius: 17) // Stange
        for x in [180.0, 250.0, 1290.0, 1360.0] {
            rechteck(c, farbe(0.08, 0.08, 0.08), x, 680, 60, 360, radius: 14) // Scheiben
        }
    }

    private static func zeichneWaage(_ c: CGContext) {
        flaeche(c, farbe(0.90, 0.91, 0.92))                                   // Fliesen
        for i in 1..<8 {
            rechteck(c, farbe(0.84, 0.85, 0.86), Double(i) * 200, 0, 4, 1200)
            rechteck(c, farbe(0.84, 0.85, 0.86), 0, Double(i) * 160, 1600, 4)
        }
        rechteck(c, farbe(0.20, 0.21, 0.23), 400, 200, 800, 800, radius: 90)  // Waage
        rechteck(c, farbe(0.30, 0.31, 0.33), 430, 230, 740, 740, radius: 70)
        rechteck(c, farbe(0.55, 0.80, 0.70), 640, 820, 320, 110, radius: 16) // Anzeige
        rechteck(c, farbe(0.16, 0.30, 0.25), 680, 850, 240, 50, radius: 6)
    }

    private static func zeichneSupplement(_ c: CGContext) {
        flaeche(c, farbe(0.93, 0.92, 0.89))
        rechteck(c, farbe(0.98, 0.98, 0.98), 560, 180, 480, 640, radius: 50)  // Dose
        rechteck(c, farbe(0.12, 0.40, 0.70), 560, 380, 480, 220)             // Etikett
        rechteck(c, farbe(0.25, 0.25, 0.27), 590, 820, 420, 140, radius: 24) // Deckel
        rechteck(c, farbe(1, 1, 1), 620, 450, 360, 40, radius: 10)
        ellipse(c, farbe(0.98, 0.98, 0.98), 1150, 260, 160, 160)             // Messlöffel
        rechteck(c, farbe(0.98, 0.98, 0.98), 1290, 320, 200, 40, radius: 20)
    }

    private static func zeichneSonstiges(_ c: CGContext) {
        flaeche(c, farbe(0.62, 0.78, 0.92))                                   // Himmel
        ellipse(c, farbe(0.98, 0.88, 0.55), 1150, 800, 220, 220)             // Sonne
        rechteck(c, farbe(0.35, 0.55, 0.32), 0, 0, 1600, 420)                // Wiese
        c.setFillColor(farbe(0.45, 0.50, 0.55))
        c.move(to: CGPoint(x: 100, y: 420)); c.addLine(to: CGPoint(x: 600, y: 900)); c.addLine(to: CGPoint(x: 1100, y: 420))
        c.fillPath()
    }
}
