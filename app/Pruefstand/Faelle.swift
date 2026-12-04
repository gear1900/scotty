import Foundation
import ImageIO
import UIKit

/// Maßstab (Feld `claude`, z. B. gewogen oder von einer starken KI) bzw. das bisherige Ergebnis der App (Feld `app`).
struct Referenz: Codable, Hashable, Sendable {
    var text: String
    var kcal: Double?
    var fassung: String?
}

/// Ein Testfoto mit Uhrzeit, Notiz und Maßstab (aus `werkzeuge/pruefstand-faelle.py`).
struct Fall: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var zeit: Date
    var art: String
    var notiz: String
    var claude: Referenz?
    var app: Referenz?

    var essensArt: Art { Art(rawValue: art) ?? .essen }
    var kurzId: String { String(id.prefix(8)) }
}

/// Fotos, die höchstens 20 min auseinander liegen (wie in Scotty).
struct FallMahlzeit: Identifiable, Hashable, Sendable {
    var faelle: [Fall]
    var id: String { faelle.first?.id ?? "leer" }
    var beginn: Date { faelle.first?.zeit ?? .distantPast }
    var claudeKcal: Double? {
        let k = faelle.compactMap { $0.claude?.kcal }
        return k.isEmpty ? nil : k.reduce(0, +)
    }
}

enum FallLager {
    /// Eingepackte Fälle (`app/Pruefstand/Faelle`), oder Fälle, die der Mac nach `Documents/Faelle/` gespielt hat:
    /// Die gehen vor und brauchen keinen neuen Build (private Fotos bleiben so ganz außerhalb des Arbeitsbaums).
    static var ordner: URL? {
        let gespielt = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Faelle", isDirectory: true)
        if FileManager.default.fileExists(atPath: gespielt.appendingPathComponent("faelle.json").path) { return gespielt }
        return Bundle.main.url(forResource: "Faelle", withExtension: nil)
    }

    private struct Datei: Codable {
        var faelle: [Fall]
    }

    static func laden() -> [Fall] {
        guard let url = ordner?.appendingPathComponent("faelle.json"), let d = try? Data(contentsOf: url) else { return [] }
        return ((try? JSONFormat.dekodierer(.geraet).decode(Datei.self, from: d))?.faelle ?? []).sorted { $0.zeit < $1.zeit }
    }

    static func jpeg(_ id: String) -> Data? {
        guard let url = ordner?.appendingPathComponent("\(id).jpg") else { return nil }
        return try? Data(contentsOf: url)
    }

    /// Verkleinertes Bild (richtig herum gedreht).
    static func bild(_ id: String, kante: Int) -> UIImage? {
        guard let url = ordner?.appendingPathComponent("\(id).jpg"),
              let q = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                  kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceThumbnailMaxPixelSize: kante]
        return CGImageSourceCreateThumbnailAtIndex(q, 0, o as CFDictionary).map { UIImage(cgImage: $0) }
    }

    /// Neueste Mahlzeit zuerst, darin die Fotos in Aufnahme-Reihenfolge.
    static func mahlzeiten(_ faelle: [Fall]) -> [FallMahlzeit] {
        var aus: [FallMahlzeit] = []
        for f in faelle.sorted(by: { $0.zeit < $1.zeit }) {
            if var letzte = aus.last, let l = letzte.faelle.last, f.zeit.timeIntervalSince(l.zeit) <= MahlzeitGruppen.abstand {
                letzte.faelle.append(f)
                aus[aus.count - 1] = letzte
            } else {
                aus.append(FallMahlzeit(faelle: [f]))
            }
        }
        return aus.reversed()
    }
}

enum Zahl {
    static func kcal(_ x: Double?) -> String { x.map { "\(Int($0.rounded()))" } ?? "–" }

    static func uhrzeit(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    static func tag(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.abbreviated).day().month(.twoDigits).locale(Locale(identifier: "de_DE")))
    }

    /// Wie beim Prüfen am Mac: gleich, wenn höchstens 10 % oder 25 kcal daneben.
    static func passt(_ iphone: Double?, _ claude: Double?) -> Bool? {
        guard let i = iphone, let c = claude else { return nil }
        return abs(i - c) <= max(25, c * 0.1)
    }
}
