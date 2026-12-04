import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Vision

/// Ein Foto in allen Fassungen, in denen eine Frage es bekommen kann, dazu was Apples Bilderkennung ohne Sprachmodell
/// misst (Text, auffälliger Bereich, freigestellte Gegenstände mit ihrem Anteil am Bild).
struct BatterieVorbereitung: @unchecked Sendable {
    struct Messung: Codable, Sendable {
        struct Objekt: Codable, Sendable {
            /// x, y, Breite, Höhe als Anteil am Bild, Ursprung oben links.
            var kasten: [Double]
            /// Anteil der Bildfläche, 0…1 (gemessen an der Maske, nicht geschätzt).
            var anteil: Double
        }

        var text: [String] = []
        var textSekunden: Double = 0
        var salienzKasten: [Double]?
        var salienzSekunden: Double?
        var objekte: [Objekt]?
        var objektSekunden: Double?
    }

    /// Wie die Kette es heute ans Modell gibt (längste Kante 1024).
    var ganz: CGImage?
    /// Längste Kante 512.
    var klein: CGImage?
    /// Längste Kante 2048 (so groß legt Scotty die Fotos ab).
    var gross: CGImage?
    /// Mittlere 60 % des Bilds.
    var mitte: CGImage?
    /// Zuschnitt auf den Bereich, den Apples Aufmerksamkeits-Erkennung markiert.
    var salienz: CGImage?
    /// Zuschnitt auf den größten freigestellten Gegenstand.
    var objekt: CGImage?
    var messung = Messung()

    func bild(_ art: String) -> CGImage? {
        switch art {
        case "ganz": ganz
        case "klein": klein
        case "gross": gross
        case "mitte": mitte
        case "salienz": salienz
        case "objekt": objekt
        default: nil
        }
    }
}

enum BatterieBild {
    static func verkleinert(_ jpeg: Data, kante: Int) -> CGImage? {
        guard let q = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                  kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceThumbnailMaxPixelSize: kante]
        return CGImageSourceCreateThumbnailAtIndex(q, 0, o as CFDictionary)
    }

    /// Ausschnitt (Kasten als Anteil am Bild, Ursprung oben links) mit etwas Rand, längste Kante höchstens `kante`.
    static func ausschnitt(_ bild: CGImage, kasten: CGRect, rand: Double = 0.08, kante: Int = 1024) -> CGImage? {
        let b = Double(bild.width), h = Double(bild.height)
        let mitRand = kasten.insetBy(dx: -rand * kasten.width, dy: -rand * kasten.height)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        let pixel = CGRect(x: mitRand.minX * b, y: mitRand.minY * h, width: mitRand.width * b, height: mitRand.height * h).integral
        guard pixel.width >= 32, pixel.height >= 32, let stueck = bild.cropping(to: pixel) else { return nil }
        let faktor = min(1, Double(kante) / Double(max(stueck.width, stueck.height)))
        guard faktor < 1 else { return stueck }
        let zb = Int(Double(stueck.width) * faktor), zh = Int(Double(stueck.height) * faktor)
        guard let k = CGContext(data: nil, width: zb, height: zh, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return stueck }
        k.interpolationQuality = .high
        k.draw(stueck, in: CGRect(x: 0, y: 0, width: zb, height: zh))
        return k.makeImage() ?? stueck
    }

    static func vorbereiten(_ jpeg: Data) async -> BatterieVorbereitung {
        var v = BatterieVorbereitung()
        v.ganz = verkleinert(jpeg, kante: 1024)
        v.klein = verkleinert(jpeg, kante: 512)
        v.gross = verkleinert(jpeg, kante: 2048)
        let quelle = v.gross ?? v.ganz
        if let q = quelle {
            v.mitte = ausschnitt(q, kasten: CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6), rand: 0)
        }
        var start = Date()
        v.messung.text = await VisionEssensBildLeser().text(jpeg)
        v.messung.textSekunden = runde(Date().timeIntervalSince(start))
        #if !targetEnvironment(simulator)
        guard let ganz = v.ganz, let q = quelle else { return v }
        start = Date()
        if let beob = try? await GenerateAttentionBasedSaliencyImageRequest().perform(on: ganz), !beob.salientObjects.isEmpty {
            // Vision misst von unten links; hier oben links.
            let alle = beob.salientObjects.map { o -> CGRect in
                let r = o.boundingBox.cgRect
                return CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height)
            }
            let kasten = alle.dropFirst().reduce(alle[0]) { $0.union($1) }
            v.messung.salienzKasten = [kasten.minX, kasten.minY, kasten.width, kasten.height].map { runde(Double($0), 3) }
            v.salienz = ausschnitt(q, kasten: kasten)
        }
        v.messung.salienzSekunden = runde(Date().timeIntervalSince(start))
        start = Date()
        if let maske = (try? await GenerateForegroundInstanceMaskRequest().perform(on: ganz)) ?? nil {
            var objekte: [(kasten: CGRect, anteil: Double)] = []
            for i in maske.allInstances {
                if let p = try? maske.generateMask(for: IndexSet(integer: i)), let k = kasten(p) { objekte.append(k) }
            }
            objekte.sort { $0.anteil > $1.anteil }
            v.messung.objekte = objekte.map {
                .init(kasten: [$0.kasten.minX, $0.kasten.minY, $0.kasten.width, $0.kasten.height].map { runde(Double($0), 3) },
                      anteil: runde($0.anteil, 3))
            }
            if let groesstes = objekte.first { v.objekt = ausschnitt(q, kasten: groesstes.kasten) }
        }
        v.messung.objektSekunden = runde(Date().timeIntervalSince(start))
        #endif
        return v
    }

    static func runde(_ x: Double, _ stellen: Int = 2) -> Double {
        let f = pow(10.0, Double(stellen))
        return (x * f).rounded() / f
    }

    /// Umriss-Kasten (Anteil am Bild, oben links) und Flächenanteil einer Maske.
    private static func kasten(_ p: CVPixelBuffer) -> (kasten: CGRect, anteil: Double)? {
        CVPixelBufferLockBaseAddress(p, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(p, .readOnly) }
        let b = CVPixelBufferGetWidth(p), h = CVPixelBufferGetHeight(p), zeile = CVPixelBufferGetBytesPerRow(p)
        guard b > 0, h > 0, let basis = CVPixelBufferGetBaseAddress(p) else { return nil }
        let gleitkomma = CVPixelBufferGetPixelFormatType(p) == kCVPixelFormatType_OneComponent32Float
        guard gleitkomma || CVPixelBufferGetPixelFormatType(p) == kCVPixelFormatType_OneComponent8 else { return nil }
        var minX = b, minY = h, maxX = -1, maxY = -1, n = 0
        for y in 0..<h {
            let z = basis + y * zeile
            for x in 0..<b {
                let an = gleitkomma ? z.load(fromByteOffset: x * 4, as: Float32.self) > 0.5
                    : z.load(fromByteOffset: x, as: UInt8.self) > 127
                if an {
                    n += 1
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard n > 0 else { return nil }
        let k = CGRect(x: Double(minX) / Double(b), y: Double(minY) / Double(h),
                       width: Double(maxX - minX + 1) / Double(b), height: Double(maxY - minY + 1) / Double(h))
        return (k, Double(n) / Double(b * h))
    }
}
