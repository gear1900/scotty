import Foundation
import Testing
@testable import Scotty

@Suite("Vertrag")
struct VertragTests {
    let decoder = JSONDecoder()

    @Test("Eintrag-Beispiel aus VERTRAG.md wird vollständig gelesen")
    func eintragBeispiel() throws {
        let e = try decoder.decode(Eintrag.self, from: Data(VertragsBeispiele.eintrag.utf8))
        #expect(e.vertrag == 1)
        #expect(e.id == "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11")
        #expect(e.revision == 2)
        #expect(e.aufgenommen == VertragsZeit.datum("2026-11-18T05:41:12Z"))
        #expect(e.geaendert == VertragsZeit.datum("2026-11-18T06:52:40+01:00"))
        #expect(e.foto == "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11.jpg")
        #expect(e.artVermutung == .training)
        #expect(e.artQuelle == .geraet)
        #expect(e.notiz == "ging leicht")
        #expect(e.imStudio == true)
        #expect(e.training?.uebung == "Bankdrücken")
        #expect(e.training?.uebungQuelle == .aehnlichkeit)
        #expect(e.training?.saetze == [Satz(gewichtKg: 50, wiederholungen: 8), Satz(gewichtKg: 50, wiederholungen: 8)])
        #expect(e.geloescht == false)
    }

    @Test("Eintrag schreibt genau die Vertragsschlüssel, auch null-Werte")
    func eintragSchluessel() throws {
        let beispiel = try JSONSerialization.jsonObject(with: Data(VertragsBeispiele.eintrag.utf8)) as! [String: Any]
        let e = try decoder.decode(Eintrag.self, from: Data(VertragsBeispiele.eintrag.utf8))
        let geschrieben = try JSONSerialization.jsonObject(with: JSONFormat.kodierer(.vertrag).encode(e)) as! [String: Any]
        // Vertrag 1.2: zusätzlich `gruppe` (immer geschrieben, hier null).
        #expect(Set(geschrieben.keys) == Set(beispiel.keys).union(["gruppe"]))
        #expect(geschrieben["gruppe"] is NSNull)
        let training = geschrieben["training"] as! [String: Any]
        #expect(Set(training.keys) == ["uebung", "uebung_quelle", "saetze"])
        let satz = (training["saetze"] as! [[String: Any]])[0]
        #expect(Set(satz.keys) == ["gewicht_kg", "wiederholungen"])

        var ohne = e
        ohne.training = nil
        ohne.imStudio = nil
        let text = String(decoding: try JSONFormat.kodierer(.vertrag).encode(ohne), as: UTF8.self)
        #expect(text.contains("\"training\" : null"))
        #expect(text.contains("\"im_studio\" : null"))
    }

    @Test("Eintrag übersteht Schreiben und Lesen unverändert")
    func eintragRundreise() throws {
        let e = try decoder.decode(Eintrag.self, from: Data(VertragsBeispiele.eintrag.utf8))
        let wieder = try decoder.decode(Eintrag.self, from: JSONFormat.kodierer(.vertrag).encode(e))
        #expect(wieder == e)
    }

    @Test("Zeiten werden mit Offset geschrieben und mit Offset/Z/Bruchteilen gelesen")
    func zeiten() throws {
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        let d = try #require(VertragsZeit.datum("2026-11-18T19:03:57+01:00"))
        #expect(VertragsZeit.text(d, zone: berlin) == "2026-11-18T19:03:57+01:00")
        #expect(VertragsZeit.text(d, zone: .gmt) == "2026-11-18T18:03:57+00:00")
        #expect(VertragsZeit.text(d, zone: TimeZone(secondsFromGMT: -16200)!) == "2026-11-18T13:33:57-04:30")
        #expect(VertragsZeit.datum("2026-11-18T18:03:57Z") == d)
        #expect(VertragsZeit.datum("2026-11-18T19:03:57+0100") == d)
        #expect(VertragsZeit.datum("2026-11-18T19:03:57.250+01:00") == d.addingTimeInterval(0.25))
        #expect(VertragsZeit.datum("2026-07-01T08:00:00+02:00") == VertragsZeit.datum("2026-07-01T06:00:00Z"))
        #expect(VertragsZeit.datum("18.11.2026 19:03") == nil)
        #expect(VertragsZeit.datum("2026-11-18T19:03:57+01:00 x") == nil)
        #expect(VertragsZeit.tagText(d, zone: berlin) == "2026-11-18")
        #expect(VertragsZeit.tag("2026-11-18", zone: berlin) == VertragsZeit.datum("2026-11-18T00:00:00+01:00"))
    }

    @Test("Tageskennung: eine Stelle für Datum, Kalender und gelesene Teile (B1)")
    func tageskennung() {
        let d = Testzeit.um("2026-11-30 23:59")
        #expect(VertragsZeit.tagText(d, zone: Testzeit.zone) == "2026-11-30")
        #expect(VertragsZeit.tagText(d, zone: .gmt) == "2026-11-30")
        #expect(VertragsZeit.tagText(Testzeit.um("2026-12-01 00:30"), zone: .gmt) == "2026-11-30")
        #expect(VertragsZeit.tagText(d, kalender: Testzeit.kalender) == "2026-11-30")
        #expect(VertragsZeit.tagText(jahr: 2026, monat: 3, tag: 7) == "2026-03-07")
        // Bio-Tag und Erinnerungen rechnen im Kalender des Geräts.
        let r = TagRechner(kalender: Testzeit.kalender, gesundheit: [], band: [])
        #expect(r.text(d) == "2026-11-30")
        #expect(r.verschoben("2026-11-30", um: 1) == "2026-12-01")
        #expect(LaborLeser.datum(["Abnahme: 7.3.2026"]) == "2026-03-07")
    }

    @Test("Wochentage: eine Tabelle für Kennung, Kurz- und Langname (B2)")
    func wochentage() {
        #expect((1...7).map(Wochentage.kennung) == ["so", "mo", "di", "mi", "do", "fr", "sa"])
        #expect((1...7).map(Wochentage.kurz) == ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"])
        #expect((1...7).map(Wochentage.lang) == ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"])
        #expect((1...7).compactMap(Wochentage.adverb)
                == ["sonntags", "montags", "dienstags", "mittwochs", "donnerstags", "freitags", "samstags"])
        #expect(Wochentage.kurzAbMontag == ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"])
        #expect(Wochentage.kurz(0) == "" && Wochentage.lang(8) == "" && Wochentage.adverb(0) == nil)
        #expect(Wochentage.kennung(Testzeit.jetzt, kalender: Testzeit.kalender) == "mo")   // 30.11.2026
        #expect(WochenKarten.tagNamen == Wochentage.kurzAbMontag)
        #expect(Wecker(minuten: 7 * 60, tage: [1, 2, 4]).tageText == "Mo, Mi, So")
        let r = TagRechner(kalender: Testzeit.kalender, gesundheit: [], band: [])
        #expect(r.wochentag("2026-12-06") == "so" && r.wochentag("kein Tag") == "")
    }

    @Test("Trainingsvolumen: eine Regel für Verlauf, Wochenrückblick und Trainingsseiten (B4)")
    func trainingsvolumen() {
        let s = [Satz(gewichtKg: 52.5, wiederholungen: 8), Satz(gewichtKg: nil, wiederholungen: 10),
                 Satz(gewichtKg: 0, wiederholungen: 12)]
        #expect(s.volumenKg == 420)
        #expect([Satz]().volumenKg == 0)
        #expect(TrainingsRechnung.verlaufPunkt("2026-11-30", s).volumenKg == 420)
    }

    @Test("Welche Art gilt: Nutzer vor Auswertung, eine Regel für Liste, Detail und Tagesstand (B6)")
    func geltendeArt() {
        let geraet = Eintrag(id: "a", aufgenommen: Testzeit.jetzt, artVermutung: .essen)
        let nutzer = Eintrag(id: "b", aufgenommen: Testzeit.jetzt, artVermutung: .getraenk, artQuelle: .nutzer)
        #expect(geraet.geltendeArt(ausgewertet: .training) == .training)
        #expect(geraet.geltendeArt(ausgewertet: nil) == .essen)
        #expect(nutzer.geltendeArt(ausgewertet: .essen) == .getraenk)
        #expect(EintragsStatus.ausgewertet(art: .training, ergebnis: "").anzeigeArt(geraet) == .training)
        #expect(EintragsStatus.vorlaeufig(art: .training, ergebnis: "").anzeigeArt(geraet) == .essen)
        #expect(EintragsStatus.wartet.anzeigeArt(geraet) == .essen)
        #expect(EintragsStatus.ausgewertet(art: .training, ergebnis: "").anzeigeArt(nutzer) == .getraenk)
    }

    @Test("F37: Tageskennung gregorianisch, auch mit buddhistischem Gerätekalender")
    func tageskennungFremderKalender() {
        var buddhistisch = Calendar(identifier: .buddhist)
        buddhistisch.timeZone = Testzeit.zone
        let d = Testzeit.jetzt
        #expect(buddhistisch.component(.year, from: d) == 2569)
        // Bio-Tag, Erinnerungen und Claude-Tageslimit schreiben wie `VertragsZeit.tag` liest (vorher „2569-11-30“).
        #expect(VertragsZeit.tagText(d, zone: Testzeit.zone) == "2026-11-30")
        #expect(VertragsZeit.tagText(d, kalender: buddhistisch) == "2026-11-30")
        let r = TagRechner(kalender: buddhistisch, gesundheit: [], band: [])
        #expect(r.text(d) == "2026-11-30" && r.verschoben("2026-11-30", um: 1) == "2026-12-01")
        #expect(r.bioTag(Testzeit.um("2026-12-01 02:00")) == "2026-11-30")
        // Tagesstand und Tageszuordnung: dieselben Tage wie im gregorianischen Kalender.
        typealias Z = GeraeteZentraleTests
        let eingabe = ZentraleEingabe(eintraege: [Z.eintrag("a", Testzeit.um("2026-11-30 12:00"), .essen)],
                                      auswertungen: ["a": Z.auswertung("a", .essen, [Z.essen("Brot", kcal: 250, eiweiss: 8)])])
        let fremd = GeraeteZentrale.rechne(eingabe, jetzt: d, kalender: buddhistisch)
        let gregorianisch = GeraeteZentrale.rechne(eingabe, jetzt: d, kalender: Testzeit.kalender)
        #expect(fremd.heute?.datum == "2026-11-30" && fremd.heute?.kcal == 250)
        #expect(fremd.tage.map(\.datum) == gregorianisch.tage.map(\.datum))
        #expect(VertragsZeit.tag(r.bioTag(d), zone: Testzeit.zone) == buddhistisch.startOfDay(for: d))
        // Alter aus dem Geburtsjahr: gregorianisches Jahr.
        #expect(VertragsZeit.jahr(d, zone: Testzeit.zone) == 2026)
    }

    @Test("Stand-Beispiel aus VERTRAG.md wird vollständig gelesen")
    func standBeispiel() throws {
        let s = try decoder.decode(Stand.self, from: Data(VertragsBeispiele.stand.utf8))
        #expect(s.vertrag == 1)
        #expect(s.erzeugt == VertragsZeit.datum("2026-11-18T20:35:02+01:00"))
        #expect(s.ziele == Ziele(kcal: 2300, eiweissG: 125, trinkenMl: 2500, koffeinMgMax: 400))
        let h = try #require(s.heute)
        #expect(h.datum == "2026-11-18")
        #expect(h.kcal == 1470 && h.eiweissG == 127 && h.kohlenhydrateG == 100 && h.fettG == 62)
        #expect(h.trinkenMl == 800 && h.koffeinMg == 160)
        #expect(h.letztesKoffein == VertragsZeit.datum("2026-11-18T14:10:00+01:00"))
        #expect(h.supplements == [SupplementStatus(name: "Kreatin", genommen: false)])
        #expect(h.scottyNotiz == "Eiweiß passt, es fehlen noch rund 800 kcal.")
        #expect(h.mahlzeiten.count == 1)
        #expect(h.mahlzeiten[0].titel == "Schweinefilet, Spätzle, Pilzrahmsoße")
        #expect(h.mahlzeiten[0].kcal == 1040 && h.mahlzeiten[0].eiweissG == 67 && h.mahlzeiten[0].eintragId == nil)
        #expect(h.getraenke.count == 1)
        #expect(h.getraenke[0].titel == "Monster Rehab" && h.getraenke[0].mengeMl == 500)
        #expect(h.getraenke[0].kcal == 50 && h.getraenke[0].koffeinMg == 160)
        #expect(s.tage == [TagesWerte(datum: "2026-11-18", kcal: 1470, eiweissG: 127, trinkenMl: 800, koffeinMg: 160, trainiert: true)])
        #expect(s.gewicht == [Gewichtsmessung(datum: "2026-11-18", kg: 77.0, koerperfettProzent: nil)])
        let plan = try #require(s.training.planHeute)
        #expect(plan.titel == "Brust" && plan.hinweis == "Bankdrücken: versuch 52,5 kg.")
        #expect(plan.uebungen == [PlanUebung(uebung: "Bankdrücken", saetze: 5, wiederholungen: 8, gewichtKg: 52.5)])
        #expect(s.training.uebungen.count == 1)
        let u = s.training.uebungen[0]
        #expect(u.uebung == "Bankdrücken" && u.muskelgruppe == "Brust")
        #expect(u.letzte == LetzteEinheit(datum: "2026-11-16", saetze: [Satz(gewichtKg: 50, wiederholungen: 8)]))
        #expect(u.verlauf == [VerlaufsPunkt(datum: "2026-11-16", bestesGewichtKg: 50, besteWiederholungen: 8, volumenKg: 2000)])
        #expect(s.training.einheiten.count == 1)
        #expect(s.training.einheiten[0].uebungen[0].saetze == [Satz(gewichtKg: 50, wiederholungen: 8)])
        #expect(s.verarbeitet == [Verarbeitet(id: "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11", revision: 2, art: .training,
                                              ergebnis: "Bankdrücken · 5 × 8 mit 50 kg")])
        #expect(s.training.uebung("bankdrücken ")?.uebung == "Bankdrücken")
    }

    @Test("Stand: fehlende Schlüssel, null, unbekannte Schlüssel und Kommazahlen werden nachsichtig gelesen")
    func standNachsichtig() throws {
        let json = #"""
        {"vertrag": 2, "neu_in_v2": {"x": 1},
         "ziele": {"kcal": 2300.0, "eiweiss_g": null},
         "heute": {"datum": "2026-11-18", "kcal": 1470.4, "supplements": [{"name": "Kreatin"}, 17],
                   "letztes_koffein": "kaputt"},
         "gewicht": [{"datum": "2026-11-17", "kg": "77,3"}],
         "training": {"plan_heute": null, "uebungen": [{"uebung": "Dips", "letzte": {"datum": "2026-11-16",
                      "saetze": [{"gewicht_kg": null, "wiederholungen": 10.0}]}}]},
         "verarbeitet": [{"id": "ABC", "revision": 1, "art": "neue_art", "ergebnis": "x"}, {"revision": 3}]}
        """#
        let s = try decoder.decode(Stand.self, from: Data(json.utf8))
        #expect(s.vertrag == 2)
        #expect(s.erzeugt == nil)
        #expect(s.ziele.kcal == 2300 && s.ziele.eiweissG == nil && s.ziele.trinkenMl == nil)
        #expect(s.heute?.kcal == 1470.4)
        #expect(s.heute?.supplements == [SupplementStatus(name: "Kreatin", genommen: false)])
        #expect(s.heute?.letztesKoffein == nil)
        #expect(s.heute?.mahlzeiten.isEmpty == true)
        #expect(s.tage.isEmpty)
        #expect(s.gewicht.first?.kg == 77.3)
        #expect(s.training.planHeute == nil)
        // Vertrag 1.2: `gewicht_kg: null` heißt unbekannt (nicht mehr 0 = Körpergewicht).
        #expect(s.training.uebungen.first?.letzte?.saetze == [Satz(gewichtKg: nil, wiederholungen: 10)])
        #expect(s.verarbeitet == [Verarbeitet(id: "abc", revision: 1, art: .sonstiges, ergebnis: "x")])

        let leer = try decoder.decode(Stand.self, from: Data("{}".utf8))
        #expect(leer.heute == nil && leer.verarbeitet.isEmpty && leer.training.uebungen.isEmpty)
    }

    @Test("Eintrag: unbekannte Art und Zusatzschlüssel stören nicht, fehlende Optionen werden null")
    func eintragNachsichtig() throws {
        let json = #"""
        {"vertrag": 1, "id": "AAAA-BBBB", "revision": 3, "aufgenommen": "2026-11-18T06:41:12+01:00",
         "art_vermutung": "smoothie_bowl", "zukunft": true}
        """#
        let e = try decoder.decode(Eintrag.self, from: Data(json.utf8))
        #expect(e.id == "aaaa-bbbb")
        #expect(e.artVermutung == .sonstiges)
        #expect(e.artQuelle == .geraet)
        #expect(e.geaendert == e.aufgenommen)
        #expect(e.foto == "aaaa-bbbb.jpg")
        #expect(e.imStudio == nil && e.training == nil && e.notiz == "" && e.geloescht == false)
        #expect(throws: DecodingError.self) { try decoder.decode(Eintrag.self, from: Data(#"{"revision": 1}"#.utf8)) }
    }

    @Test("Neue Einträge: id in Kleinbuchstaben, Foto <id>.jpg, Revision 1")
    func neuerEintrag() {
        let e = Eintrag(id: "3F0C1C2E-6A53-4A0E-9D0B-0F6F0A4F2B11", aufgenommen: Testzeit.jetzt, artVermutung: .essen)
        #expect(e.id == "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11")
        #expect(e.foto == "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11.jpg")
        #expect(e.revision == 1 && e.vertrag == 1 && e.geaendert == e.aufgenommen)
    }

    @Test("Status: ausgewertet nur, wenn die verarbeitete Revision aktuell ist")
    func status() throws {
        var e = Eintrag(id: "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11", revision: 2, aufgenommen: Testzeit.jetzt, artVermutung: .training)
        let s = try decoder.decode(Stand.self, from: Data(VertragsBeispiele.stand.utf8))
        #expect(s.status(fuer: e) == .ausgewertet(art: .training, ergebnis: "Bankdrücken · 5 × 8 mit 50 kg"))
        e.revision = 3
        #expect(s.status(fuer: e) == .wartet)
        let fremd = Eintrag(aufgenommen: Testzeit.jetzt, artVermutung: .essen)
        #expect(s.status(fuer: fremd) == .wartet)
    }

    @Test("Demo-Stand ist vertragsgemäß und liest sich zurück")
    func demoStand() throws {
        let s = DemoDaten.stand()
        let wieder = try decoder.decode(Stand.self, from: JSONFormat.kodierer(.vertrag).encode(s))
        #expect(wieder.tage.count == 90)
        #expect(wieder.heuteIstAktuell())
        #expect(wieder.training.planHeute?.uebungen.count == 3)
        #expect(wieder.verarbeitet.count == 4)
        #expect(wieder.ziele == s.ziele)
        #expect(wieder.gewicht.count == s.gewicht.count)
    }
}
