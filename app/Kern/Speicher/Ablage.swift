import Foundation

/// Der Ablageordner im eigenen App-Speicher: `Eingang/` (Einträge), `Stand/` (Tagesstand) und die übrigen Dateien
/// des Vertrags. Ist der Tresor an, spiegelt `TresorSpiegel` diesen Ordner verschlüsselt in den gewählten Ordner.
public struct Ablageort: Sendable, Equatable {
    public var documents: URL

    public init(documents: URL) {
        self.documents = documents
    }

    public var eingang: URL { documents.appendingPathComponent("Eingang", isDirectory: true) }
    public var standOrdner: URL { documents.appendingPathComponent("Stand", isDirectory: true) }
    public var standDatei: URL { standOrdner.appendingPathComponent("stand.json") }
    /// Vertrag 1.1: `Gesundheit/gesundheit.json` (schreibt nur die App).
    public var gesundheitOrdner: URL { documents.appendingPathComponent("Gesundheit", isDirectory: true) }
    public var gesundheitDatei: URL { gesundheitOrdner.appendingPathComponent("gesundheit.json") }
    /// Vertrag 1.5: `Gesundheit/band.json` (Polar Loop, schreibt nur die App).
    public var bandDatei: URL { gesundheitOrdner.appendingPathComponent("band.json") }
    /// Vertrag 1.8: `Gesundheit/befinden.json` (die Rückmeldungen des Nutzers „müde“ / „viel Energie“).
    public var befindenDatei: URL { gesundheitOrdner.appendingPathComponent("befinden.json") }

    /// Vertrag 1.26: `Labor/labor.json` (Laborbefunde: Datum und Werte, schreibt nur die App).
    public var laborDatei: URL { documents.appendingPathComponent("Labor", isDirectory: true).appendingPathComponent("labor.json") }
    /// Vertrag 1.27: `Waage/messungen.json` (Messungen der Waage, schreibt nur die App).
    public var waageOrdner: URL { documents.appendingPathComponent("Waage", isDirectory: true) }
    /// Vertrag 1.25: `Statusbilder/<JJJJ-MM-TT_HHMMSS>.jpg` (Fotos für den Zeitraffer, schreibt nur die App).
    public var statusbilderOrdner: URL { documents.appendingPathComponent("Statusbilder", isDirectory: true) }
    /// Vertrag 1.24: `Gesundheit/wecker.json` (geplante Wecker und Aufwach-Protokoll, schreibt nur die App).
    public var weckerDatei: URL { gesundheitOrdner.appendingPathComponent("wecker.json") }
    /// Vertrag 1.31: `Trainingsplan/plan.json` (Trainingsplan, schreibt nur die App; liegt hier, damit der Tresor ihn
    /// sichert, F11).
    public var trainingsplanDatei: URL {
        documents.appendingPathComponent("Trainingsplan", isDirectory: true).appendingPathComponent("plan.json")
    }
    /// Vertrag 1.23: `Profil/profil.json` (Profil und geltende Tageswerte, schreibt nur die App).
    public var profilOrdner: URL { documents.appendingPathComponent("Profil", isDirectory: true) }
    public var profilDatei: URL { profilOrdner.appendingPathComponent("profil.json") }

    /// Kennung für das Ablage-Protokoll.
    var kennung: String { "lokal" }
}

/// Ergebnis eines Ablage-Laufs.
public struct AblageBericht: Sendable, Equatable {
    public var geschrieben: Int = 0
    public var fehlgeschlagen: Int = 0
    public var ausstehend: Int = 0
}

/// Spiegelt die lokale Kopie der Einträge nach `Eingang/` im Ablageordner.
///
/// - Quelle ist immer die lokale JSON in `lokalerOrdner` (nie ein übergebener Wert), daher ist die Reihenfolge
///   der Aufrufe egal: es wird immer der neueste Stand geschrieben.
/// - Erst das Foto, dann die JSON (die Zentrale verarbeitet eine JSON ohne Foto noch nicht).
/// - Ein Protokoll merkt sich je id die abgelegte Revision; `nachholen` holt alles nach, was noch fehlt.
/// - Gelöschte Einträge: nach erfolgreicher Ablage der Löschmarke wird das lokale Foto entfernt.
public actor Ablage {
    public let lokalerOrdner: URL
    public let protokollDatei: URL
    public let ort: Ablageort

    struct Vermerk: Codable, Equatable {
        var revision: Int
        var ort: String
    }

    private var protokoll: [String: Vermerk]

    public init(lokalerOrdner: URL, protokollDatei: URL, ort: Ablageort) {
        self.lokalerOrdner = lokalerOrdner
        self.protokollDatei = protokollDatei
        self.ort = ort
        if let d = try? Data(contentsOf: protokollDatei),
           let p = try? JSONFormat.dekodierer(.knapp).decode([String: Vermerk].self, from: d) {
            protokoll = p
        } else {
            protokoll = [:]
        }
    }

    /// Legt einen Eintrag ab, falls nötig. Gibt `true` zurück, wenn der Eingang danach aktuell ist.
    @discardableResult
    public func ablegen(id: String) -> Bool {
        let id = id.lowercased()
        guard let eintrag = lokalerEintrag(id) else { return false }
        if istAktuell(eintrag) { return true }
        do {
            try Dateien.ordnerAnlegen(ort.eingang)
            // Text-Einträge (Vertrag 1.1, `foto: null`) haben kein Foto – nur die JSON wird abgelegt.
            let fotoLokal = eintrag.foto.map { lokalerOrdner.appendingPathComponent($0) }
            if let fotoLokal, let name = eintrag.foto {
                let fotoZiel = ort.eingang.appendingPathComponent(name)
                // Neu schreiben, wenn es fehlt oder das lokale Foto neuer ist (z. B. nach „Drehen“).
                let veraltet = (Dateien.aenderungsdatum(fotoLokal) ?? .distantPast)
                    > (Dateien.aenderungsdatum(fotoZiel) ?? .distantPast)
                if Dateien.existiert(fotoLokal), !Dateien.existiert(fotoZiel) || veraltet {
                    try Dateien.koordiniertSchreiben(Data(contentsOf: fotoLokal), nach: fotoZiel)
                }
            }
            let json = try Data(contentsOf: lokalerOrdner.appendingPathComponent("\(id).json"))
            try Dateien.koordiniertSchreiben(json, nach: ort.eingang.appendingPathComponent("\(id).json"))
            protokoll[id] = Vermerk(revision: eintrag.revision, ort: ort.kennung)
            speichereProtokoll()
            if eintrag.geloescht, let fotoLokal {
                try? FileManager.default.removeItem(at: fotoLokal)
            }
            return true
        } catch {
            return false
        }
    }

    /// „Neu aufnehmen“: Liegt der Eintrag noch nirgends im Eingang, werden die lokalen Dateien entfernt und `true`
    /// zurückgegeben (nichts für die Zentrale). Sonst `false` – dann gilt die Löschmarke nach Vertrag.
    /// Läuft im Aktor ohne Unterbrechung, kann sich also nicht mit `ablegen` überschneiden.
    public func verwerfeWennNichtAbgelegt(id: String) -> Bool {
        let id = id.lowercased()
        guard protokoll[id] == nil else { return false }
        try? FileManager.default.removeItem(at: lokalerOrdner.appendingPathComponent("\(id).json"))
        try? FileManager.default.removeItem(at: lokalerOrdner.appendingPathComponent("\(id).jpg"))
        return true
    }

    /// Holt alles nach, was im aktuellen Ort fehlt oder veraltet ist.
    @discardableResult
    public func nachholen() -> AblageBericht {
        var bericht = AblageBericht()
        for eintrag in lokaleEintraege() where !istAktuell(eintrag) {
            if ablegen(id: eintrag.id) { bericht.geschrieben += 1 } else { bericht.fehlgeschlagen += 1 }
        }
        bericht.ausstehend = anzahlAusstehend()
        return bericht
    }

    /// Wie viele lokale Einträge im aktuellen Ort noch fehlen oder veraltet sind.
    public func anzahlAusstehend() -> Int {
        lokaleEintraege().filter { !istAktuell($0) }.count
    }

    // MARK: Intern

    private func istAktuell(_ e: Eintrag) -> Bool {
        guard let v = protokoll[e.id] else { return false }
        return v.ort == ort.kennung && v.revision >= e.revision
    }

    private func lokalerEintrag(_ id: String) -> Eintrag? {
        let url = lokalerOrdner.appendingPathComponent("\(id).json")
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONFormat.dekodierer(.vertrag).decode(Eintrag.self, from: d)
    }

    private func lokaleEintraege() -> [Eintrag] {
        let dateien = (try? FileManager.default.contentsOfDirectory(at: lokalerOrdner, includingPropertiesForKeys: nil)) ?? []
        return dateien.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONFormat.dekodierer(.vertrag).decode(Eintrag.self, from: Data(contentsOf: $0)) }
            .sorted { $0.aufgenommen < $1.aufgenommen }
    }

    private func speichereProtokoll() {
        if let d = try? JSONFormat.kodierer(.knapp).encode(protokoll) {
            try? Dateien.schreibeAtomar(d, nach: protokollDatei)
        }
    }
}
