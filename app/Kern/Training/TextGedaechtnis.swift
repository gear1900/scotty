import Foundation
import Observation

/// Gelernter Text der Trainingsfotos (A9, nur auf dem iPhone): je Foto die erkannten Zeilen, und welche markanten
/// Textstücke zu welcher Übung gehören. Datei `texte.json` neben `geraete.json`.
@MainActor
@Observable
public final class TextGedaechtnis {
    struct Inhalt: Codable {
        var zeilen: [String: [String]] = [:]
        var gelernt: [String: [String: Int]] = [:]
        /// Fotos, deren Text schon einer Übung zugeordnet wurde (nicht doppelt zählen).
        var gelernteFotos: [String: String] = [:]
    }

    public let datei: URL
    private var inhalt: Inhalt
    /// Höchstzahl gemerkter Fotos.
    public var hoechstzahl = 600

    public init(datei: URL) {
        self.datei = datei
        inhalt = (try? Data(contentsOf: datei)).flatMap { try? JSONFormat.dekodierer(.knapp).decode(Inhalt.self, from: $0) } ?? Inhalt()
    }

    public var gelernt: [String: [String: Int]] { inhalt.gelernt }

    public func zeilen(_ id: String) -> [String] { inhalt.zeilen[id.lowercased()] ?? [] }

    public func merke(_ zeilen: [String], fuer id: String) {
        inhalt.zeilen[id.lowercased()] = zeilen
        if inhalt.zeilen.count > hoechstzahl, let alt = inhalt.zeilen.keys.sorted().first { inhalt.zeilen[alt] = nil }
        speichern()
    }

    /// Ordnet die markanten Stücke der Fotos einer Übung zu. Wechselt die Übung eines Fotos, wird umgebucht.
    public func lerne(uebung: String, fotos: [String]) {
        var geaendert = false
        for id in fotos.map({ $0.lowercased() }) {
            let stuecke = Textabgleich.markanteStuecke(zeilen(id))
            guard !stuecke.isEmpty, inhalt.gelernteFotos[id] != uebung else { continue }
            if let alt = inhalt.gelernteFotos[id] {
                for s in stuecke {
                    inhalt.gelernt[s]?[alt, default: 0] -= 1
                    if (inhalt.gelernt[s]?[alt] ?? 0) <= 0 { inhalt.gelernt[s]?[alt] = nil }
                }
            }
            for s in stuecke { inhalt.gelernt[s, default: [:]][uebung, default: 0] += 1 }
            inhalt.gelernteFotos[id] = uebung
            geaendert = true
        }
        if geaendert { speichern() }
    }

    private func speichern() {
        if let d = try? JSONFormat.kodierer(.knapp).encode(inhalt) { try? Dateien.schreibeAtomar(d, nach: datei) }
    }
}
