import Foundation
import Testing
@testable import Scotty

/// A9: Text auf dem Foto, gelernte Reihenfolge, neue Gewichtung der Übungswahl.
@MainActor
@Suite("Text und Reihenfolge (A9)")
struct TextReihenfolgeTests {
    static let katalog: [KatalogUebung] = [
        KatalogUebung(uebung: "Klimmzüge", muskelgruppe: "Rücken", geraet: .koerper, tag: "fr"),
        KatalogUebung(uebung: "Latziehen", muskelgruppe: "Rücken", geraet: .kabel, tag: "fr", schrittKg: 7,
                      vorschlag: .init(saetze: 5, wiederholungen: 12, gewichtKg: 39, quelle: "letztes_mal")),
        KatalogUebung(uebung: "Rudern am Kabel", muskelgruppe: "Rücken", geraet: .kabel, tag: "fr"),
        KatalogUebung(uebung: "Beinpresse", muskelgruppe: "Beine", geraet: .maschine, tag: "mi"),
        KatalogUebung(uebung: "Klimmzüge unterstützt", muskelgruppe: "Rücken", geraet: .maschineUnterstuetzt, tag: "fr"),
        KatalogUebung(uebung: "Kurzhantel-Curls", muskelgruppe: "Arme", geraet: .kurzhantel, tag: "fr"),
    ]

    @Test("Katalog-Abgleich: Groß/Klein, Bindestrich, zusammengeschrieben, OCR-Fehler, Synonyme")
    func katalogText() {
        #expect(Textform.ascii("Klimm-Züge  UNTERSTÜTZT!") == "klimm zuge unterstutzt")
        #expect(Textabgleich.katalogTreffer(["LAT PULLD0WN"], katalog: Self.katalog)["Latziehen"] == 1)
        #expect(Textabgleich.katalogTreffer(["LATPULLDOWN"], katalog: Self.katalog)["Latziehen"] == 1)
        #expect(Textabgleich.katalogTreffer(["Seated Row"], katalog: Self.katalog)["Rudern am Kabel"] == 1)
        #expect(Textabgleich.katalogTreffer(["LEG PRESS"], katalog: Self.katalog)["Beinpresse"] == 1)
        #expect(Textabgleich.katalogTreffer(["ASSISTED CHIN/DIP"], katalog: Self.katalog)["Klimmzüge unterstützt"] == 1)
        // echte Texte aus dem Studio (A9): Marke und Studio-Name treffen nichts
        #expect(Textabgleich.katalogTreffer(["MATRIX"], katalog: Self.katalog).isEmpty)
        #expect(Textabgleich.katalogTreffer(["ED FITNES"], katalog: Self.katalog).isEmpty)
    }

    @Test("Markante Stücke: ohne WARNING/kg/Zahlenreihen, Modellnummern bleiben")
    func markant() {
        let s = Textabgleich.markanteStuecke(["WARNING", "18 kg", "39 kg", "55 lbs", "MATRIX G7-S33", "Lat Pulldown"])
        #expect(s == ["s33", "lat", "pulldown"])   // Marke „matrix“ und das kurze „g7“ fallen weg
        // echte Stapel-Lesefehler (A9)
        #expect(Textabgleich.markanteStuecke(["59", "66", "25 +g", "55kл", "115c", "10Ibs", "30m"]).isEmpty)
    }

    @Test("Gelernter Text: eindeutige Stücke zählen stark, die Marke auf vielen Geräten kaum")
    func gelernt() {
        let gelernt: [String: [String: Int]] = [
            "matrix": ["Klimmzüge": 1, "Rudern am Kabel": 1],
            "s33": ["Latziehen": 2],
        ]
        #expect(Textabgleich.gelernteTreffer(["matrix"], gelernt: gelernt).isEmpty)
        #expect((Textabgleich.gelernteTreffer(["matrix", "s33"], gelernt: gelernt)["Latziehen"] ?? 0) >= 0.9)
    }

    @Test("Hantel-Aufdruck: genau ein kg-Wert → Vorschlag; Gewichtsstapel (viele Werte) → nichts")
    func hantel() {
        #expect(Textabgleich.hantelGewicht(["12,5 KG"]) == 12.5)
        #expect(Textabgleich.hantelGewicht(["10kg", "10 kg"]) == 10)
        // echter Stapel 070904
        #expect(Textabgleich.hantelGewicht(["18 kg", "39 kg", "45 kg", "4.5 kg", "25 lbs", "11 kg", "25 kg"]) == nil)
        #expect(Textabgleich.hantelGewicht(["MATRIX"]) == nil)
    }

    @Test("Reihenfolge: Nachfolger der letzten Übung am gleichen Wochentag, sonst n-te Übung; Erledigtes fällt weg")
    func reihenfolge() {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Berlin")!
        func fr(_ d: Int) -> Date { k.date(from: DateComponents(year: 2026, month: 11, day: d, hour: 7))! }   // 13., 6. = Fr
        let einheiten = [
            Reihenfolge.Einheit(tag: fr(13), uebungen: ["Klimmzüge", "Latziehen", "Rudern am Kabel", "Kurzhantel-Curls"]),
            Reihenfolge.Einheit(tag: fr(6), uebungen: ["Klimmzüge", "Latziehen", "Rudern am Kabel"]),
            Reihenfolge.Einheit(tag: k.date(from: DateComponents(year: 2026, month: 11, day: 11, hour: 7))!,   // Mi
                                uebungen: ["Beinpresse", "Latziehen", "Klimmzüge"]),
        ]
        let nach = Reihenfolge.vorschlag(einheiten, wochentag: 6, zuletzt: "Latziehen", position: 2,
                                         erledigt: ["Klimmzüge", "Latziehen"], kalender: k)
        #expect(nach.max { $0.value < $1.value }?.key == "Rudern am Kabel")
        let erste = Reihenfolge.vorschlag(einheiten, wochentag: 6, zuletzt: nil, position: 0, erledigt: [], kalender: k)
        #expect(erste.max { $0.value < $1.value }?.key == "Klimmzüge")
        #expect(Reihenfolge.vorschlag([], wochentag: 6, zuletzt: nil, position: 0, erledigt: []).isEmpty)
    }

    @Test("Gewichtung: gelernter Text > Katalog-Text > Reihenfolge > Wochentag > Bildähnlichkeit; Begründung")
    func gewichtung() {
        var s = Uebungssignale()
        s.tag = "fr"
        s.wochentagName = "freitags"
        s.zuletzt = "Latziehen"
        s.abstaende = ["Kurzhantel-Curls": 0.1]
        s.reihenfolge = ["Rudern am Kabel": 0.8]
        let a = Uebungsrangfolge.vorauswahl(Self.katalog, s)
        #expect(a?.uebung.uebung == "Rudern am Kabel" && a?.grund == "kommt freitags nach Latziehen")
        s.textKatalog = ["Klimmzüge unterstützt": 1]
        let b = Uebungsrangfolge.vorauswahl(Self.katalog, s)
        #expect(b?.uebung.uebung == "Klimmzüge unterstützt" && b?.grund == "Schild erkannt" && b?.quelle == .aehnlichkeit)
        s.textGelernt = ["Latziehen": 1]
        s.erledigt = []
        #expect(Uebungsrangfolge.vorauswahl(Self.katalog, s)?.grund == "Schild wiedererkannt")
        // Bildähnlichkeit allein schlägt den Wochentag nicht mehr deutlich
        var nurBild = Uebungssignale()
        nurBild.abstaende = ["Beinpresse": 0.2]
        nurBild.tag = "fr"
        #expect(Uebungsrangfolge.sortiere(Self.katalog, nurBild).first?.uebung.tag == "fr")
    }

    @Test("Ablauf: Schild auf dem Foto wählt die Übung, der Nutzer bestätigt, beim nächsten Mal erkennt die App den Text wieder",
          .timeLimit(.minutes(1)))
    func ablauf() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.a9.\(UUID().uuidString)"))
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
        await k.hochfahren()
        try Dateien.schreibeAtomar(JSONFormat.kodierer(.vertrag).encode(Stand(training: TrainingsStand(katalog: Self.katalog))),
                                   nach: k.ort.standDatei)
        await k.standLeser.neuLaden()
        let geraet = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        await k.training.textUebernehmen(["LAT PULLDOWN", "MATRIX G7-S33", "WARNING"], fuer: geraet.id)
        var o = try #require(k.training.offeneUebung())
        #expect(o.uebung == "Latziehen" && o.grund == "Schild erkannt")
        #expect(k.speicher.eintrag(geraet.id)?.textImFoto == ["LAT PULLDOWN", "MATRIX G7-S33", "WARNING"])
        o.bestaetige(satz: 0, jetzt: Zeitgeber.jetzt)
        try k.training.aktualisiereUebung(o)
        #expect(k.texte.gelernt["s33"]?["Latziehen"] == 1)
        k.training.uebungAbschliessen()
        // Nächstes Mal (eine Woche später): Schild ohne Übungsnamen, nur die Modellnummer. Am selben Tag zählt
        // Latziehen als schon gemacht (−2) und fiele unter die Schwelle der Vorauswahl; nur freitags (Katalog-Tag
        // „fr“, +1) reichte es knapp, darum war der Test bisher nur an Freitagen grün.
        let spaeter = Zeitgeber.jetzt.addingTimeInterval(7 * 86_400)
        let wieder = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), zeitpunkt: spaeter, artErsatz: .training)
        await k.training.textUebernehmen(["G7-S33"], fuer: wieder.id, jetzt: spaeter)
        #expect(k.training.offeneUebung(jetzt: spaeter)?.uebung == "Latziehen"
                && k.training.offeneUebung(jetzt: spaeter)?.grund == "Schild wiedererkannt")
        // Hantel-Aufdruck als Gewichtsvorschlag
        k.training.uebungAbschliessen(jetzt: spaeter)
        let hantel = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), zeitpunkt: spaeter, artErsatz: .training)
        await k.training.textUebernehmen(["12,5 KG"], fuer: hantel.id, jetzt: spaeter)
        #expect(k.training.offeneUebung(jetzt: spaeter)?.gewichtVomFoto == 12.5)
    }

    @Test("Vertrag 1.4: text_im_foto optional – fehlt ohne Text, wird gelesen und gekürzt geschrieben")
    func vertrag() throws {
        var e = Eintrag(aufgenommen: Testzeit.jetzt, artVermutung: .training)
        let ohne = try #require(try JSONSerialization.jsonObject(with: JSONFormat.kodierer(.vertrag).encode(e)) as? [String: Any])
        #expect(ohne["text_im_foto"] == nil)
        e.textImFoto = Array(repeating: String(repeating: "x", count: 80), count: 20)
        let mit = try #require(try JSONSerialization.jsonObject(with: JSONFormat.kodierer(.vertrag).encode(e)) as? [String: Any])
        let t = try #require(mit["text_im_foto"] as? [String])
        #expect(t.count == 15 && t.allSatisfy { $0.count == 60 })
        let gelesen = try JSONDecoder().decode(Eintrag.self, from: Data(#"{"id": "a", "text_im_foto": ["MATRIX", "LAT PULLDOWN"]}"#.utf8))
        #expect(gelesen.textImFoto == ["MATRIX", "LAT PULLDOWN"])
    }
}
