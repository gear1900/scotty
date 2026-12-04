import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Dünne Hülle um Vision (neue Swift-API). Läuft vollständig auf dem Gerät.
/// Fehler führen zu leeren Ergebnissen, nie zu einem Absturz.
///
/// Simulator: Vision-Modelle laufen dort nicht („Failed to create espresso context“); auch der Umweg über die
/// alte VN-API auf der CPU liefert nur unsinnige, für alle Bilder gleiche Werte (geprüft am 2026-11-18).
/// Deshalb liefert die Hülle im Simulator bewusst nichts (`[]` bzw. `nil`); die Erkennung stützt sich dann
/// nur auf den Kontext bzw. auf `artErsatz` (Beispielfoto). Auf dem Mac (gleiche Modelle) geprüft, siehe Übergabe A1.
public enum BildAnalyse {
    /// Kantenlänge, auf die vor der Analyse verkleinert wird (spart Zeit, genügt für Vision).
    static let analyseKante = 768

    /// Klassifikations-Etiketten mit Sicherheit ≥ `mindestSicherheit`, absteigend.
    public static func etiketten(fuer daten: Data, mindestSicherheit: Double = 0.05) async -> [Etikett] {
        guard let bild = vorbereiten(daten) else { return [] }
        #if targetEnvironment(simulator)
        _ = bild
        return []
        #else
        do {
            // Revision fest (A8): Etiketten und Schwellen sind an Revision 2 geeicht.
            let beobachtungen = try await ClassifyImageRequest(.revision2).perform(on: bild)
            return beobachtungen
                .filter { Double($0.confidence) >= mindestSicherheit }
                .sorted { $0.confidence > $1.confidence }
                .map { Etikett($0.identifier, Double($0.confidence)) }
        } catch {
            return []
        }
        #endif
    }

    /// Merkmalsvektor (Feature-Print) für die Geräte-Wiedererkennung.
    public static func merkmal(fuer daten: Data) async -> Merkmal? {
        guard let bild = vorbereiten(daten) else { return nil }
        #if targetEnvironment(simulator)
        _ = bild
        return nil
        #else
        do {
            // Revision fest (A8): Startdaten (`geraete-start.json`) und Schwellen stammen aus Revision 2 – Abdrücke
            // verschiedener Revisionen sind nicht vergleichbar.
            let print = try await GenerateImageFeaturePrintRequest(.revision2).perform(on: bild)
            return Merkmal(featurePrint: print)
        } catch {
            return nil
        }
        #endif
    }


    /// Text auf dem Foto (A9: Geräteschilder, Hantel-Aufdruck). Revision 3 fest, deutsch + englisch, genau,
    /// ohne Sprachkorrektur (Modellnummern sollen bleiben, wie sie sind). Höchstens `maxZeilen` Zeilen, je ≤ 60 Zeichen,
    /// sicherste zuerst. Läuft bei Trainingsfotos im Hintergrund.
    public static func text(fuer daten: Data, maxZeilen: Int = 15) async -> [String] {
        guard let bild = vorbereiten(daten, kante: 1600) else { return [] }
        #if targetEnvironment(simulator)
        _ = bild
        return []
        #else
        do {
            var anfrage = RecognizeTextRequest(.revision3)
            anfrage.recognitionLevel = .accurate
            anfrage.usesLanguageCorrection = false
            anfrage.recognitionLanguages = [Locale.Language(identifier: "de-DE"), Locale.Language(identifier: "en-US")]
            let beobachtungen = try await anfrage.perform(on: bild)
            var kandidaten: [(text: String, sicherheit: Float)] = []
            for b in beobachtungen {
                guard let k = b.topCandidates(1).first, k.confidence >= 0.3 else { continue }
                let t = String(k.string.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
                if !t.isEmpty { kandidaten.append((t, k.confidence)) }
            }
            kandidaten.sort { $0.sicherheit > $1.sicherheit }
            return Array(kandidaten.prefix(maxZeilen).map(\.text))
        } catch {
            return []
        }
        #endif
    }

    /// Erkennt Etiketten und Merkmal parallel.
    public static func analysiere(_ daten: Data) async -> (etiketten: [Etikett], merkmal: Merkmal?) {
        async let e = etiketten(fuer: daten)
        async let m = merkmal(fuer: daten)
        return await (e, m)
    }

    static func vorbereiten(_ daten: Data, kante: Int = analyseKante) -> CGImage? {
        guard let q = CGImageSourceCreateWithData(daten as CFData, nil) else { return nil }
        let o: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: kante,
        ]
        return CGImageSourceCreateThumbnailAtIndex(q, 0, o as CFDictionary)
    }
}

/// Merkmalsvektor eines Fotos (Feature-Print, Vision Revision 2: 768 Werte, Länge ≈ 1).
public struct Merkmal: Codable, Sendable, Hashable {
    public var werte: [Float]

    public init(werte: [Float]) {
        self.werte = werte
    }

    init?(featurePrint: FeaturePrintObservation) {
        guard featurePrint.elementType == .float else { return nil }
        let werte = featurePrint.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        guard !werte.isEmpty else { return nil }
        self.werte = werte
    }

    /// Euklidischer Abstand (unterschiedliche Längen → unendlich).
    public func abstand(zu anderem: Merkmal) -> Double {
        guard werte.count == anderem.werte.count, !werte.isEmpty else { return .infinity }
        var summe: Float = 0
        for i in werte.indices {
            let d = werte[i] - anderem.werte[i]
            summe += d * d
        }
        return Double(summe.squareRoot())
    }
}
