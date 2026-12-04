import Foundation
import Testing
@testable import Scotty

/// Analysen: rechnen von Anfang an, sagen selbst, wie belastbar sie sind und was sie genauer macht.
@MainActor
@Suite("Analysen")
struct AnalysenTests {
    static var berlin: Calendar { GesundheitTests.berlin }
    static func zeit(_ tag: Int, _ h: Int, _ m: Int) -> Date { GesundheitTests.zeit(tag, h, m) }
    static func datum(_ tag: Int) -> String { String(format: "2026-11-%02d", tag) }

    @Test("Reife: zählt, was da ist, und trägt den Hinweis nur, solange Daten fehlen")
    func reife() {
        let lernt = Analyse(id: "a", titel: "A", symbol: "x", reife: AnalyseReife(vorhanden: 3, noetig: 14, einheit: "Nächten"))
        #expect(!lernt.reife.reif && lernt.reife.text == "3 von 14 Nächten")
        #expect(lernt.vorlaeufigText == "Noch zu ungenau: 3 von 14 Nächten. Wird von selbst genauer und fließt erst dann ein.")
        let fertig = Analyse(id: "a", titel: "A", symbol: "x", reife: AnalyseReife(vorhanden: 20, noetig: 14, einheit: "Nächten"))
        #expect(fertig.reife.reif && fertig.vorlaeufigText == nil && fertig.reife.text == "14 von 14 Nächten")
    }

    @Test("Verbrauch: Essen minus Gewichtsänderung; die Spanne schrumpft mit den Wiegetagen")
    func verbrauch() throws {
        // 20 Tage: jeden Tag 3.000 kcal, das Gewicht steigt um 0,05 kg am Tag (= 385 kcal Überschuss).
        let jetzt = Self.zeit(22, 9, 0)
        let tage = (2...21).map { TagesWerte(datum: Self.datum($0), kcal: 3000) }
        let gewicht = (2...22).map { Gewichtsmessung(datum: Self.datum($0), kg: 77 + Double($0 - 2) * 0.05) }
        let v = try #require(Analysen.verbrauch(tage: tage, gewicht: gewicht, jetzt: jetzt, kalender: Self.berlin))
        #expect(abs(v.kcal - 2615) < 2 && abs(v.trendKgJeWoche - 0.35) < 0.001 && v.wiegetage == 21)
        // Tägliches Wiegen: nach 14 Tagen rund ±255, nach 28 Tagen rund ±90 kcal (halbe Schwankung 0,5 kg).
        let s14 = try #require(Analysen.verbrauchSpanne(wiegeTage: (0..<14).map(Double.init)))
        let s28 = try #require(Analysen.verbrauchSpanne(wiegeTage: (0..<28).map(Double.init)))
        #expect(s14 > s28 * 2.5 && (200...300).contains(s14) && (70...110).contains(s28))
        let a = Analysen.verbrauchAnalyse(tage: tage, gewicht: gewicht, zielKcal: 2300, bandKcal: 2900, jetzt: jetzt, kalender: Self.berlin)
        #expect(a.reife.reif && a.zeilen.first?.contains("2.600") == true)
        #expect(a.zeilen.contains { $0.contains("Viertelkilo") && $0.contains("2.300") } && a.zeilen.contains { $0.contains("Band") })
        #expect(a.tipps.first?.contains("Jeden Morgen") == true)
        // Drei Wiegungen in vier Tagen: es gibt eine Zahl, aber mit Hinweis und ohne Zielvorschlag.
        let frueh = Analysen.verbrauchAnalyse(tage: tage, gewicht: Array(gewicht.suffix(5)), zielKcal: 2300, bandKcal: nil, jetzt: jetzt, kalender: Self.berlin)
        #expect(!frueh.reife.reif && frueh.vorlaeufigText != nil && !frueh.zeilen.contains { $0.contains("Viertelkilo") })
        #expect(frueh.zeilen.contains { $0.contains("Startwert ohne Messung") })
        // Ohne Gewicht: keine Zahl, aber ein Satz, was fehlt.
        let leer = Analysen.verbrauchAnalyse(tage: tage, gewicht: [], zielKcal: nil, bandKcal: nil, jetzt: jetzt, kalender: Self.berlin)
        #expect(leer.reife.vorhanden == 0 && leer.zeilen.count == 1)
    }

    @Test("Beste Nacht: erst nur die beste, ab sechs Nächten der Vergleich gut gegen schlecht")
    func nacht() {
        func nacht(_ tag: Int, schlaf: Int, hrv: Int, puls: Int, einschlafStunde: Int) -> BandTag {
            var t = BandTag(datum: Self.datum(tag))
            t.schlafMin = schlaf; t.hrvMs = hrv; t.pulsNacht = puls
            t.schlafVon = einschlafStunde >= 18 ? Self.zeit(tag - 1, einschlafStunde, 0) : Self.zeit(tag, einschlafStunde, 0)
            t.schlafBis = Self.zeit(tag, 7, 0)
            return t
        }
        // Gute Nächte: früh im Bett, wenig Koffein davor. Schlechte: spät, viel Koffein.
        let gut = [10, 12, 14].map { nacht($0, schlaf: 480, hrv: 70, puls: 52, einschlafStunde: 22) }
        let schlecht = [11, 13, 15].map { nacht($0, schlaf: 300, hrv: 40, puls: 66, einschlafStunde: 1) }
        let tage = (9...15).map { TagesWerte(datum: Self.datum($0), kcal: 2600, koffeinMg: [10, 12, 14].contains($0) ? 400 : 80) }
        let wenige = Analysen.nachtAnalyse(band: Array((gut + schlecht).prefix(3)), tage: tage, kalender: Self.berlin)
        #expect(!wenige.reife.reif && wenige.zeilen.count == 1 && wenige.zeilen[0].hasPrefix("Beste Nacht bisher"))
        let a = Analysen.nachtAnalyse(band: (gut + schlecht).sorted { $0.datum < $1.datum }, tage: tage, kalender: Self.berlin)
        #expect(a.reife.text == "6 von 14 Nächten" && a.vorlaeufigText != nil)
        #expect(a.zeilen.contains { $0.contains("22:00") && $0.contains("01:00") })
        #expect(a.zeilen.contains { $0.contains("80 mg vor guten") && $0.contains("400 mg vor schlechten") })
    }

    @Test("Pausen: Länge der Pause gegen den Abfall der Wiederholungen")
    func pausen() {
        // Sechs Einträge mit je vier Runden: nach kurzen Pausen (60 s) fallen die Wiederholungen um 2, nach langen (180 s) gar nicht.
        var runden: [RundenWert] = []
        for e in 0..<6 {
            let kurz = e % 2 == 0
            for n in 1...4 {
                runden.append(RundenWert(eintragId: "e\(e)", datum: Self.datum(10 + e), uebung: "Bankdrücken", nummer: n,
                                         pauseSek: n == 1 ? nil : (kurz ? 60 : 180), start: 125, spitze: 160,
                                         wiederholungen: kurz ? 12 - 2 * (n - 1) : 10, wiederholungenZweite: nil))
            }
        }
        let a = Analysen.pausenAnalyse(runden)
        #expect(a.reife.text == "18 von 60 Runden" && !a.reife.reif)
        #expect(a.zeilen.contains { $0.contains("fallen die Wiederholungen im Schnitt um 2,0") && $0.contains("bleiben die Wiederholungen gleich") })
        #expect(Analysen.pausenAnalyse([]).zeilen.count == 1)
    }

    @Test("Energie: Rückmeldungen gegen die Kurve, Koffein als geliehene Energie")
    func energie() {
        let marken = [BefindenMarke(zeit: Self.zeit(20, 14, 30), stufe: .muede), BefindenMarke(zeit: Self.zeit(21, 14, 40), stufe: .muede),
                      BefindenMarke(zeit: Self.zeit(22, 14, 20), stufe: .muede), BefindenMarke(zeit: Self.zeit(22, 10, 0), stufe: .energie)]
        // Kurve: vormittags über dem Tagesmittel, nachmittags darunter.
        let a = Analysen.energieAnalyse(marken: marken, koffeinMg: 150, koffeinSchub: 7.8, kurve: { t in
            (Self.berlin.component(.hour, from: t) < 12 ? 70 : 40, 55)
        }, kalender: Self.berlin)
        #expect(a.reife.text == "4 von 20 Rückmeldungen")
        #expect(a.zeilen.first == "Die Energiekurve passte zu 4 von 4 deiner Rückmeldungen.")
        #expect(a.zeilen.contains { $0.contains("gegen 14:30 Uhr") } && a.zeilen.contains { $0.contains("geliehen") })
    }

    @Test("Ausdauer: Laufband und Dehnen haben keine Sätze, sondern Dauer, Tempo, Steigung")
    func ausdauer() throws {
        #expect(Ausdauer.ist("Laufband") && Ausdauer.ist("Dehnen") && Ausdauer.ist("Rudermaschine"))
        #expect(!Ausdauer.ist("Rudern am Kabel") && !Ausdauer.ist("Bankdrücken") && !Ausdauer.ist(nil))
        let t = Self.zeit(23, 6, 33)
        var u = OffeneUebung.neu(traegerId: "a", treffer: nil, quelle: nil, vorhandene: nil, ersatzGewicht: nil, jetzt: t)
        u.waehle(nil, name: "Laufband", jetzt: t)
        #expect(u.istAusdauer && u.angabe.saetze.isEmpty && u.angabe.ausdauer == Ausdauer())
        u.setzeAusdauer(Ausdauer(dauerMin: 10, tempoKmh: 9.5, steigungProzent: 1), jetzt: t)
        #expect(u.angabe.ausdauer?.text == "10 min · 9,5 km/h · 1 % Steigung")
        let json = try JSONFormat.kodierer(.vertrag).encode(u.angabe)
        let zurueck = try JSONFormat.dekodierer(.vertrag).decode(TrainingsAngabe.self, from: json)
        #expect(zurueck.ausdauer == Ausdauer(dauerMin: 10, tempoKmh: 9.5, steigungProzent: 1) && zurueck.uebung == "Laufband")
        // Übungen mit Sätzen tragen den Schlüssel nicht.
        let kraft = try JSONFormat.kodierer(.vertrag).encode(TrainingsAngabe(uebung: "Bankdrücken", uebungQuelle: .nutzer, saetze: []))
        #expect(String(data: kraft, encoding: .utf8)?.contains("ausdauer") == false)
    }

    @Test("Tagebuch: Supersatz als ein Block (eine Seite nennt den Partner), Kalender mit Montag zuerst")
    func tagebuch() {
        let s = [Satz(gewichtKg: 40, wiederholungen: 10)]
        let e = Einheit(datum: "2026-11-23", titel: "Brust", uebungen: [
            EinheitsUebung(uebung: "Laufband", saetze: [], uhrzeit: "06:33", dauerMin: 10),
            EinheitsUebung(uebung: "Schrägbankdrücken Langhantel", saetze: s, uhrzeit: "07:05", verbund: .supersatz, partner: "Schulterdrücken Langhantel"),
            EinheitsUebung(uebung: "Schulterdrücken Langhantel", saetze: s + s, uhrzeit: "07:05", verbund: .supersatz, partner: "Schrägbankdrücken Kurzhantel"),
            EinheitsUebung(uebung: "Dips", saetze: s, uhrzeit: "07:47")])
        let b = Tagebuch.bloecke(e, kalender: Self.berlin)
        #expect(b.map(\.titel) == ["Laufband", "Schrägbankdrücken Langhantel + Schulterdrücken Langhantel", "Dips"])
        #expect(b.map(\.verbund) == [nil, .supersatz, nil] && b[1].runden == 2 && b[0].ohneSaetze)
        #expect(b[0].beginn == Self.zeit(23, 6, 33) && b[0].ende == Self.zeit(23, 7, 5) && b[1].ende == Self.zeit(23, 7, 47) && b[2].ende == nil)
        // November 2026 beginnt an einem Sonntag: sechs Wochenzeilen, der 1. steht ganz rechts.
        let wochen = Tagebuch.monat(Self.zeit(23, 12, 0), einheiten: [e], heute: Self.zeit(23, 12, 0), kalender: Self.berlin)
        #expect(wochen.count == 6 && wochen[0].last??.nummer == 1 && wochen[0].first == .some(nil))
        let tag = wochen.joined().compactMap { $0 }.first { $0.nummer == 23 }
        #expect(tag?.einheit?.titel == "Brust" && tag?.istHeute == true)
        #expect(VerbundRunden.kurz(Satz(gewichtKg: 0, wiederholungen: 8)) == "8 × Körper")
    }

    @Test("Blockende und Trainingszeit: nächster Block, Dauer ohne Sätze, sonst 20 Minuten; Band-Training geht vor (B10)")
    func blockzeiten() {
        let s = [Satz(gewichtKg: 40, wiederholungen: 10)]
        let e = Einheit(datum: "2026-11-23", titel: "Brust", uebungen: [
            EinheitsUebung(uebung: "Laufband", saetze: [], uhrzeit: "06:33", dauerMin: 10),
            EinheitsUebung(uebung: "Bankdrücken", saetze: s, uhrzeit: "07:05"),
            EinheitsUebung(uebung: "Dips", saetze: s, uhrzeit: "07:47")])
        let b = Tagebuch.bloecke(e, kalender: Self.berlin)
        // Ohne Sätze mit Dauer: höchstens die Dauer, nicht bis zum nächsten Block.
        #expect(Tagebuch.blockEnde(b[0], von: b[0].beginn!) == Self.zeit(23, 6, 43))
        // Mit Sätzen: bis zum Beginn des nächsten Blocks; der letzte ohne Dauer 20 Minuten.
        #expect(Tagebuch.blockEnde(b[1], von: b[1].beginn!) == Self.zeit(23, 7, 47))
        #expect(Tagebuch.blockEnde(b[2], von: b[2].beginn!) == Self.zeit(23, 8, 7))
        // Ohne Band: von der ersten Übung bis 20 Minuten nach Beginn der letzten.
        let ohneBand = Tagebuch.trainingsZeit(e, bloecke: b, bandTage: [])
        #expect(ohneBand?.von == Self.zeit(23, 6, 33) && ohneBand?.bis == Self.zeit(23, 8, 7))
        // Mit Band: die längste Band-Einheit der Art Training an diesem Tag (ein Weg zählt nicht).
        var band = BandTag(datum: "2026-11-23")
        band.einheiten = [BandEinheit(von: Self.zeit(23, 6, 30), min: 15, mitTraining: true),
                          BandEinheit(von: Self.zeit(23, 7, 0), min: 55, mitTraining: true),
                          BandEinheit(von: Self.zeit(23, 12, 0), min: 90, schritte: 9000)]
        let mitBand = Tagebuch.trainingsZeit(e, bloecke: b, bandTage: [BandTag(datum: "2026-11-22"), band])
        #expect(mitBand?.von == Self.zeit(23, 7, 0) && mitBand?.bis == Self.zeit(23, 7, 55))
        // Keine Uhrzeiten und kein Band: kein Zeitraum.
        let ohneZeit = Einheit(datum: "2026-11-23", titel: nil, uebungen: [EinheitsUebung(uebung: "Dips", saetze: s)])
        #expect(Tagebuch.trainingsZeit(ohneZeit, bloecke: Tagebuch.bloecke(ohneZeit, kalender: Self.berlin), bandTage: []) == nil)
    }
}
