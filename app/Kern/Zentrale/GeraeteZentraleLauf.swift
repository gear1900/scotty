import Foundation

// Spur E (Vertrag 1.28): Ein-/Ausgabe zum Tagesstand auf dem Gerät. Liest `Geraet/eintraege/`, `Rueckmeldung/` und
// `Geraet/angenommen.json`, rechnet mit `GeraeteZentrale` und schreibt `Stand/stand.json` atomar in der Form, die
// `StandLeser` liest.

public enum GeraeteZentraleLauf {
    /// Auswertungen nur für Einträge der letzten so vielen Tage lesen (Nährwerte zählen nur 90 Tage; Trainings kommen
    /// aus den Einträgen selbst). Hält den Lauf auch bei vielen Einträgen schnell.
    public static let auswertungTage = 120

    /// Rechnet den Stand und schreibt `Stand/stand.json`. Liefert den geschriebenen Stand.
    /// - Parameters:
    ///   - eintraege: alle Einträge aus dem Speicher (auch gelöschte, sie werden übergangen).
    ///   - ziele: geltende Tageswerte (`ScottyKern.tagesZiele.alsZiele`).
    ///   - gesundheit: `Gesundheit`-Tage (Health), `band`: Band-Tage, `gewicht`: z. B. `waage.tageswerte()`.
    ///   - immerUebernehmen: Schalter „Änderungen von außen immer übernehmen“.
    ///   - scottyNotiz: Notiz „Von Scotty“ für heute (Spur D), sonst `nil`.
    @discardableResult
    public static func laufen(ort: Ablageort, eintraege: [Eintrag], ziele: Ziele, gesundheit: [GesundheitsTag] = [],
                              band: [BandTag] = [], gewicht: [Gewichtsmessung] = [], immerUebernehmen: Bool,
                              scottyNotiz: String? = nil, plan: GeraetePlan = .start,
                              gelernteNamen: [String: String] = [:], tagEndetMitSchlaf: Bool = true,
                              tagesplaene: [String: TagesPlan] = [:], uhrTrainings: [UhrTraining] = [],
                              jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) throws -> Stand {
        var eingabe = eingabe(ort: ort, eintraege: eintraege, ziele: ziele, gesundheit: gesundheit, band: band,
                              gewicht: gewicht, immerUebernehmen: immerUebernehmen, scottyNotiz: scottyNotiz, plan: plan,
                              gelernteNamen: gelernteNamen, jetzt: jetzt)
        eingabe.tagEndetMitSchlaf = tagEndetMitSchlaf
        eingabe.tagesplaene = tagesplaene
        eingabe.uhrTrainings = uhrTrainings
        let stand = GeraeteZentrale.rechne(eingabe, jetzt: jetzt, kalender: kalender)
        try schreibe(stand, ort: ort, kalender: kalender)
        return stand
    }

    /// Liest alles aus dem Ablageort, was die Rechnung braucht (ohne zu schreiben).
    public static func eingabe(ort: Ablageort, eintraege: [Eintrag], ziele: Ziele, gesundheit: [GesundheitsTag] = [],
                               band: [BandTag] = [], gewicht: [Gewichtsmessung] = [], immerUebernehmen: Bool,
                               scottyNotiz: String? = nil, plan: GeraetePlan = .start,
                               gelernteNamen: [String: String] = [:], jetzt: Date = Zeitgeber.jetzt) -> ZentraleEingabe {
        let grenze = jetzt.addingTimeInterval(-Double(auswertungTage) * 86_400)
        let ids = Set(eintraege.filter { !$0.geloescht && $0.aufgenommen >= grenze }.map(\.id))
        return ZentraleEingabe(eintraege: eintraege, auswertungen: leseAuswertungen(ort: ort, ids: ids),
                               rueckmeldungen: leseRueckmeldungen(ort: ort), immerUebernehmen: immerUebernehmen,
                               angenommen: leseAngenommen(ort: ort), gesundheit: gesundheit, band: band, gewicht: gewicht,
                               ziele: ziele, plan: plan, scottyNotiz: scottyNotiz, gelernteNamen: gelernteNamen)
    }

    // MARK: Lesen

    /// `Geraet/eintraege/<id>.json` für die gegebenen ids (fehlende oder kaputte Dateien fallen weg).
    public static func leseAuswertungen(ort: Ablageort, ids: Set<String>) -> [String: GeraetAuswertung] {
        let decoder = JSONFormat.dekodierer(.geraet)
        var aus: [String: GeraetAuswertung] = [:]
        for id in ids {
            guard let daten = try? Data(contentsOf: ort.geraetDatei(id)),
                  let a = try? decoder.decode(GeraetAuswertung.self, from: daten) else { continue }
            aus[id] = a
        }
        return aus
    }

    /// Alle Rückmeldungen aus `Rueckmeldung/*.json` (kaputte fallen weg).
    public static func leseRueckmeldungen(ort: Ablageort) -> [Rueckmeldung] {
        let fm = FileManager.default
        guard let namen = try? fm.contentsOfDirectory(atPath: ort.rueckmeldungOrdner.path) else { return [] }
        let decoder = JSONFormat.dekodierer(.geraet)
        return namen.filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.sorted().compactMap { name in
            guard let daten = try? Data(contentsOf: ort.rueckmeldungOrdner.appendingPathComponent(name)) else { return nil }
            return try? decoder.decode(Rueckmeldung.self, from: daten)
        }
    }

    /// `Geraet/angenommen.json`: angenommene Vorschläge. Gelesen wird eine Liste von ids oder `{"ids": [...]}`.
    public static func leseAngenommen(ort: Ablageort) -> Set<String> {
        guard let daten = try? Data(contentsOf: ort.angenommenDatei) else { return [] }
        if let liste = try? JSONFormat.dekodierer(.geraet).decode([String].self, from: daten) { return Set(liste.map { $0.lowercased() }) }
        if let datei = try? JSONFormat.dekodierer(.geraet).decode(AngenommenDatei.self, from: daten) { return Set(datei.ids.map { $0.lowercased() }) }
        return []
    }

    /// Form von `Geraet/angenommen.json`.
    struct AngenommenDatei: Codable {
        var vertrag: Int? = 1
        var ids: [String]
    }

    // MARK: Vorschläge

    /// Offene Vorschläge einer eigenen KI (nur sinnvoll, wenn „immer übernehmen“ aus ist).
    public static func offeneVorschlaege(ort: Ablageort, eintraege: [Eintrag]) -> [RueckmeldungEintrag] {
        GeraeteZentrale.offeneVorschlaege(rueckmeldungen: leseRueckmeldungen(ort: ort), eintraege: eintraege,
                                          angenommen: leseAngenommen(ort: ort))
    }

    /// Nimmt Vorschläge an: ergänzt `Geraet/angenommen.json` um `ids`. Danach neu rechnen (`laufen`).
    public static func annehmen(ids: [String], ort: Ablageort) throws {
        // Gespeichert wird je Eintrag der Inhalt, der angenommen wurde (id#prüfsumme), nicht nur die id.
        let rueck = GeraeteZentrale.juengsteRueckmeldungen(leseRueckmeldungen(ort: ort))
        let schluessel = ids.compactMap { rueck[$0.lowercased()].map(GeraeteZentrale.annahmeSchluessel) }
        let alle = leseAngenommen(ort: ort).union(schluessel)
        let daten = try JSONFormat.kodierer(.geraet).encode(AngenommenDatei(ids: alle.sorted()))
        try Dateien.schreibeAtomar(daten, nach: ort.angenommenDatei)
    }

    // MARK: Schreiben

    /// Kodiert den Stand so, wie `StandLeser` ihn liest (Zeiten nach Vertrag, snake_case, sortierte Schlüssel).
    public static func kodiere(_ stand: Stand) throws -> Data {
        try JSONFormat.kodierer(.vertrag).encode(stand)
    }

    /// Schreibt `Stand/stand.json` atomar. Unverändert (bis auf `erzeugt` am selben Tag) wird nicht neu geschrieben,
    /// damit `StandLeser` und Tresor nicht unnötig anspringen.
    public static func schreibe(_ stand: Stand, ort: Ablageort, kalender: Calendar = .current) throws {
        let url = ort.standDatei
        if let alt = try? Data(contentsOf: url), var vorher = try? StandLeser.dekodiere(alt),
           let e1 = vorher.erzeugt, let e2 = stand.erzeugt, kalender.isDate(e1, inSameDayAs: e2) {
            vorher.erzeugt = stand.erzeugt
            if vorher == stand { return }
        }
        try Dateien.schreibeAtomar(try kodiere(stand), nach: url)
    }
}
