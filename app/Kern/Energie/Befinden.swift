import Foundation
import Observation

/// Die Rückmeldung des Nutzers „sehr müde“ oder „viel Energie“ mit Uhrzeit. Die einzigen echten Messpunkte zur Energiekurve:
/// Sie erscheinen in der Kurve und gehen als `Gesundheit/befinden.json` an die Zentrale (Vertrag 1.8).
public struct BefindenMarke: Codable, Hashable, Sendable, Identifiable {
    public enum Stufe: String, Codable, Sendable, CaseIterable {
        case muede, energie

        public var name: String { self == .muede ? "Sehr müde" : "Viel Energie" }
        public var symbol: String { self == .muede ? "battery.25percent" : "bolt.fill" }
    }

    public var zeit: Date
    public var stufe: Stufe

    public var id: Date { zeit }

    public init(zeit: Date, stufe: Stufe) {
        self.zeit = zeit; self.stufe = stufe
    }
}

@MainActor
@Observable
public final class Befinden {
    /// Die eine Instanz der echten App (Kurzbefehle laufen auch ohne geöffnete Oberfläche).
    public static let shared = Befinden()

    public private(set) var marken: [BefindenMarke] = []
    /// Wohin `befinden.json` geschrieben wird; setzt der Kern, sobald der Ablageort feststeht.
    @ObservationIgnored public var ort: Ablageort?
    @ObservationIgnored private let speicher: UserDefaults

    private static let schluessel = "befindenMarken"
    /// Mehr hebt die App nicht auf; die Zentrale führt die ganze Liste in `befinden.csv`.
    static let hoechstens = 500

    public init(speicher: UserDefaults = .standard) {
        self.speicher = speicher
        if let d = speicher.data(forKey: Self.schluessel),
           let m = try? JSONFormat.dekodierer(.knapp).decode([BefindenMarke].self, from: d) {
            marken = m.sorted { $0.zeit < $1.zeit }
        }
    }

    /// Neue Rückmeldung. Zwei gleiche innerhalb von zehn Minuten zählen als eine (doppelt gedrückt).
    @discardableResult
    public func merke(_ stufe: BefindenMarke.Stufe, jetzt: Date = Zeitgeber.jetzt) -> BefindenMarke {
        if let letzte = marken.last, letzte.stufe == stufe, jetzt.timeIntervalSince(letzte.zeit) < 600 { return letzte }
        let marke = BefindenMarke(zeit: jetzt, stufe: stufe)
        marken = Array((marken + [marke]).suffix(Self.hoechstens))
        sichern()
        return marke
    }

    public func loesche(_ marke: BefindenMarke) {
        marken.removeAll { $0 == marke }
        sichern()
    }

    public func marken(am tag: Date, kalender: Calendar) -> [BefindenMarke] {
        marken.filter { kalender.isDate($0.zeit, inSameDayAs: tag) }
    }

    private func sichern() {
        speicher.set(try? JSONFormat.kodierer(.knapp).encode(marken), forKey: Self.schluessel)
        Task { await schreiben() }
    }

    /// Schreibt `befinden.json` (alle gemerkten Rückmeldungen, älteste zuerst). Ohne Ablageort passiert nichts.
    public func schreiben(jetzt: Date = Zeitgeber.jetzt) async {
        guard let ziel = ort?.befindenDatei else { return }
        let inhalt: [String: Any] = [
            "vertrag": 1,
            "erzeugt": VertragsZeit.text(jetzt),
            "marken": marken.map { ["zeit": VertragsZeit.text($0.zeit), "stufe": $0.stufe.rawValue] },
        ]
        guard let daten = try? JSONSerialization.data(withJSONObject: inhalt, options: [.prettyPrinted, .sortedKeys]) else { return }
        _ = try? await Task.detached(priority: .utility) {
            try Dateien.ordnerAnlegen(ziel.deletingLastPathComponent())
            try Dateien.koordiniertSchreiben(daten, nach: ziel)
        }.value
    }
}
