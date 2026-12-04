import Foundation

/// Der eine Weg für JSON: Jeder Kodierer und Dekodierer der App kommt von hier (B8). Die Formen bleiben verschieden,
/// weil sich sonst Dateien auf dem Gerät und im Tresor ändern würden; ein Test (`SpeicherTests`, „JSON-Format“) hält
/// jede Form Zeichen für Zeichen fest. Geschrieben wird über `Dateien.schreibeAtomar`.
///
/// Neue Dateien nehmen `.vertrag` (Vertragsdateien) bzw. `.geraet` (mit Datum), Merkzettel `.knapp`. Den Dekodierer
/// immer in derselben Form wie den Kodierer nehmen: Die Form bestimmt, wie ein `Date` gelesen wird.
enum JSONFormat {
    enum Form: CaseIterable, Sendable {
        /// Vertragsdateien (`Eintraege/<id>.json`, `stand.json`, `band.json`, `gesundheit.json`): lesbar, sortiert,
        /// „/“ bleibt „/“; `Date` als Zahl (die Vertragstypen schreiben ihre Zeiten selbst als Text, `VertragsZeit`).
        case vertrag
        /// Gerät-Vertrag (Auswertungen, Rückmeldungen, angenommen, Produktliste, Tresor-Info, Prüfstand-Läufe):
        /// lesbar, sortiert, „/“ bleibt „/“, `Date` als ISO 8601 mit Zeitzone.
        case geraet
        /// Eigene Dateien der App (`profil.json`, `wecker.json`, Waage, Erinnerungszustand, Trainingsplan):
        /// lesbar, sortiert, ISO 8601, „/“ wird „\/“.
        case datei
        /// Laborwerte (`labor.json`): lesbar, sortiert, `Date` als Zahl, „/“ wird „\/“.
        case labor
        /// Merkzettel mit Datum in den Einstellungen (Profil, Aufwach-Nächte): knapp, ISO 8601.
        case knappIso
        /// Was zuletzt nach Health ging (`health-geschrieben.json`): knapp, sortiert, `Date` als Zahl mit Bruchteil
        /// (ISO 8601 würde die Bruchteile kappen und den Vergleich stören).
        case sortiert
        /// Swift-Standard: knapp, unsortiert, `Date` als Zahl. Merkzettel in den Einstellungen und interne Dateien
        /// (Protokolle, Band-Nebendateien, Geräte-Gedächtnis).
        case knapp
        /// Prüfstand-Batterie (eine Zeile je Wert): knapp, sortiert, „/“ bleibt „/“, ISO 8601.
        case zeile
    }

    static func kodierer(_ form: Form) -> JSONEncoder {
        let e = JSONEncoder()
        switch form {
        case .vertrag, .geraet: e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        case .datei, .labor: e.outputFormatting = [.prettyPrinted, .sortedKeys]
        case .sortiert: e.outputFormatting = [.sortedKeys]
        case .zeile: e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        case .knappIso, .knapp: break
        }
        if form.datumIso { e.dateEncodingStrategy = .iso8601 }
        return e
    }

    static func dekodierer(_ form: Form) -> JSONDecoder {
        let d = JSONDecoder()
        if form.datumIso { d.dateDecodingStrategy = .iso8601 }
        return d
    }
}

extension JSONFormat.Form {
    /// `Date` als ISO 8601 statt als Zahl (Sekunden seit 2001).
    var datumIso: Bool {
        switch self {
        case .geraet, .datei, .knappIso, .zeile: true
        case .vertrag, .labor, .sortiert, .knapp: false
        }
    }
}
