import Foundation
import Observation

/// Ein Statusbild: ein Foto von sich selbst, immer gleich aufgenommen, damit über Wochen ein Zeitraffer entsteht.
public struct Statusbild: Hashable, Identifiable, Sendable {
    /// Dateiname ohne Endung, z. B. `2026-11-24_071502`.
    public var id: String
    public var zeit: Date
    public var datei: URL

    /// Tag der Aufnahme, `JJJJ-MM-TT`.
    public var datum: String { String(id.prefix(10)) }
}

/// Statusbilder liegen getrennt von den Einträgen: Sie sind keine Fotos, die ausgewertet werden. Lokal im
/// App-Ordner (für die Anzeige) und als Kopie in `Statusbilder/` im Ablageort (Vertrag 1.25), damit der Tresor sie
/// sichert und später ein zweites Gerät oder die Waage dieselbe Reihe füllen kann.
@MainActor
@Observable
public final class StatusbildSpeicher {
    @ObservationIgnored public let ordner: URL
    /// Neueste zuerst.
    public private(set) var bilder: [Statusbild] = []

    public init(ordner: URL) {
        self.ordner = ordner
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        laden()
    }

    public func laden() {
        let dateien = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
        bilder = dateien
            .filter { $0.pathExtension.lowercased() == "jpg" }
            .compactMap { url -> Statusbild? in
                let name = url.deletingPathExtension().lastPathComponent
                guard let zeit = Self.zeit(aus: name) else { return nil }
                return Statusbild(id: name, zeit: zeit, datei: url)
            }
            .sorted { $0.zeit > $1.zeit }
    }

    /// Speichert ein fertiges JPEG. Gibt das neue Bild zurück.
    @discardableResult
    public func speichern(_ jpeg: Data, zeit: Date = Zeitgeber.jetzt) throws -> Statusbild {
        let name = Self.name(fuer: zeit)
        let url = ordner.appendingPathComponent(name + ".jpg")
        try Dateien.schreibeAtomar(jpeg, nach: url)
        laden()
        return Statusbild(id: name, zeit: zeit, datei: url)
    }

    public func loeschen(_ bild: Statusbild) {
        try? FileManager.default.removeItem(at: bild.datei)
        laden()
    }

    /// Ein Bild je Tag für Zeitraffer und Vergleich: das jeweils letzte des Tages, ältestes zuerst.
    public var jeTag: [Statusbild] {
        var gesehen: Set<String> = []
        return bilder.filter { gesehen.insert($0.datum).inserted }.reversed()
    }

    public func heuteAufgenommen(jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> Bool {
        bilder.first.map { kalender.isDate($0.zeit, inSameDayAs: jetzt) } ?? false
    }

    /// Kopiert, was im Ablageort noch fehlt, und entfernt dort, was lokal gelöscht wurde.
    public func spiegeln(nach ziel: URL) {
        let lokal = bilder
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            try? fm.createDirectory(at: ziel, withIntermediateDirectories: true)
            let dort = Set(((try? fm.contentsOfDirectory(atPath: ziel.path)) ?? []).filter { $0.hasSuffix(".jpg") })
            let hier = Set(lokal.map { $0.datei.lastPathComponent })
            for b in lokal where !dort.contains(b.datei.lastPathComponent) {
                try? fm.copyItem(at: b.datei, to: ziel.appendingPathComponent(b.datei.lastPathComponent))
            }
            for name in dort.subtracting(hier) {
                try? fm.removeItem(at: ziel.appendingPathComponent(name))
            }
        }
    }

    // MARK: Namen

    private static let format: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        return f
    }()

    public static func name(fuer zeit: Date) -> String { format.string(from: zeit) }
    public static func zeit(aus name: String) -> Date? { format.date(from: name) }
}
