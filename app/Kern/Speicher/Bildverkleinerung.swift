import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Verkleinert Fotos nach Vertrag: längste Kante höchstens 2048 px, JPEG mit Qualität 0,92 (Entscheid 2026-11-23: sichtbar näher an der System-Kamera).
/// Die Ausrichtung (EXIF) wird in die Pixel übernommen. Von den Metadaten bleiben nur die Aufnahmewerte
/// (Belichtungszeit, ISO, Blende, Brennweite, Objektiv, Blitz, Helligkeit) – zur Fehlersuche bei dunklen oder
/// verwackelten Fotos. Kein GPS, keine Gerätekennung, keine Uhrzeit: Koordinaten verlassen das Gerät nie.
public enum Bildverkleinerung {
    public static let laengsteKante = 2048
    public static let qualitaet = 0.92

    public enum Fehler: Error, LocalizedError {
        case unlesbar
        case nichtGeschrieben

        public var errorDescription: String? {
            switch self {
            case .unlesbar: "Das Foto konnte nicht gelesen werden."
            case .nichtGeschrieben: "Das Foto konnte nicht gespeichert werden."
            }
        }
    }

    /// Liefert JPEG-Daten (beliebiges Eingabeformat, das ImageIO lesen kann: JPEG, HEIC, PNG …).
    public static func jpeg(aus daten: Data, laengsteKante: Int = laengsteKante, qualitaet: Double = qualitaet) throws -> Data {
        guard let quelle = CGImageSourceCreateWithData(daten as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(quelle) > 0 else { throw Fehler.unlesbar }
        let optionen: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: laengsteKante,
        ]
        guard let bild = CGImageSourceCreateThumbnailAtIndex(quelle, 0, optionen as CFDictionary) else {
            throw Fehler.unlesbar
        }
        let eigenschaften = CGImageSourceCopyPropertiesAtIndex(quelle, 0, nil) as? [CFString: Any]
        return try jpeg(aus: bild, qualitaet: qualitaet, exif: aufnahmewerte(eigenschaften))
    }

    /// Erlaubte EXIF-Aufnahmewerte (ohne GPS, Seriennummern, Zeit).
    nonisolated(unsafe) static let erlaubteExif: [CFString] = [
        kCGImagePropertyExifExposureTime, kCGImagePropertyExifFNumber, kCGImagePropertyExifISOSpeedRatings,
        kCGImagePropertyExifFocalLength, kCGImagePropertyExifFocalLenIn35mmFilm, kCGImagePropertyExifLensModel,
        kCGImagePropertyExifFlash, kCGImagePropertyExifBrightnessValue, kCGImagePropertyExifExposureBiasValue,
        kCGImagePropertyExifShutterSpeedValue, kCGImagePropertyExifApertureValue,
    ]

    static func aufnahmewerte(_ eigenschaften: [CFString: Any]?) -> [CFString: Any]? {
        guard let exif = eigenschaften?[kCGImagePropertyExifDictionary] as? [CFString: Any] else { return nil }
        let gefiltert = exif.filter { erlaubteExif.contains($0.key) }
        return gefiltert.isEmpty ? nil : gefiltert
    }

    /// JPEG aus einem fertigen `CGImage` (wird verkleinert, falls nötig).
    public static func jpeg(aus bild: CGImage, laengsteKante: Int = laengsteKante, qualitaet: Double = qualitaet,
                            exif: [CFString: Any]? = nil) throws -> Data {
        let zielBild: CGImage
        let kante = max(bild.width, bild.height)
        if kante > laengsteKante {
            let faktor = Double(laengsteKante) / Double(kante)
            let b = max(1, Int((Double(bild.width) * faktor).rounded()))
            let h = max(1, Int((Double(bild.height) * faktor).rounded()))
            guard let ctx = CGContext(data: nil, width: b, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Fehler.nichtGeschrieben }
            ctx.interpolationQuality = .high
            ctx.draw(bild, in: CGRect(x: 0, y: 0, width: b, height: h))
            guard let neu = ctx.makeImage() else { throw Fehler.nichtGeschrieben }
            zielBild = neu
        } else {
            zielBild = bild
        }
        let ausgabe = NSMutableData()
        guard let ziel = CGImageDestinationCreateWithData(ausgabe, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Fehler.nichtGeschrieben
        }
        var eigenschaften: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: qualitaet]
        if let exif { eigenschaften[kCGImagePropertyExifDictionary] = exif }
        CGImageDestinationAddImage(ziel, zielBild, eigenschaften as CFDictionary)
        guard CGImageDestinationFinalize(ziel) else { throw Fehler.nichtGeschrieben }
        return ausgabe as Data
    }

    /// Dreht ein (bereits aufrechtes) JPEG um 90° im Uhrzeigersinn × `vierteldrehungen` und schreibt es neu
    /// (Pixel gedreht, keine EXIF-Ausrichtung, keine Metadaten).
    public static func drehe(_ daten: Data, vierteldrehungen: Int, qualitaet: Double = qualitaet) throws -> Data {
        let n = ((vierteldrehungen % 4) + 4) % 4
        guard let quelle = CGImageSourceCreateWithData(daten as CFData, nil),
              let bild = CGImageSourceCreateImageAtIndex(quelle, 0, nil) else { throw Fehler.unlesbar }
        guard n != 0 else { return try jpeg(aus: bild, qualitaet: qualitaet) }
        let quer = n % 2 == 1
        let b = quer ? bild.height : bild.width
        let h = quer ? bild.width : bild.height
        guard let ctx = CGContext(data: nil, width: b, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Fehler.nichtGeschrieben }
        ctx.interpolationQuality = .high
        // CoreGraphics: y nach oben, positive Winkel gegen den Uhrzeigersinn → Uhrzeigersinn = negativ.
        ctx.translateBy(x: CGFloat(b) / 2, y: CGFloat(h) / 2)
        ctx.rotate(by: -CGFloat(n) * .pi / 2)
        ctx.draw(bild, in: CGRect(x: -CGFloat(bild.width) / 2, y: -CGFloat(bild.height) / 2,
                                  width: CGFloat(bild.width), height: CGFloat(bild.height)))
        guard let neu = ctx.makeImage() else { throw Fehler.nichtGeschrieben }
        return try jpeg(aus: neu, qualitaet: qualitaet)
    }

    /// Asynchron außerhalb des Hauptthreads.
    public static func jpegImHintergrund(aus daten: Data) async throws -> Data {
        try await Task.detached(priority: .userInitiated) { try jpeg(aus: daten) }.value
    }

    /// Pixelmaße eines Bildes (für Tests und Anzeige).
    public static func groesse(von daten: Data) -> (breite: Int, hoehe: Int)? {
        guard let q = CGImageSourceCreateWithData(daten as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(q, 0, nil) as? [CFString: Any],
              let b = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (b, h)
    }

    /// Kleines Vorschaubild (z. B. für Listen), längste Kante `kante` px.
    public static func vorschau(von url: URL, kante: Int) -> CGImage? {
        guard let q = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let o: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: kante,
        ]
        return CGImageSourceCreateThumbnailAtIndex(q, 0, o as CFDictionary)
    }
}
