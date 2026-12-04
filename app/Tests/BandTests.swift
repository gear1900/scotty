import Foundation
import Testing
@testable import Scotty

/// Polar Loop (A10, Vertrag 1.5): Rechnung, Datei für den Mac, Live-Puls, Ablauf Koppeln → Abgleich.
@MainActor
@Suite("Polar Loop (Band)")
struct BandTests {
    static var berlin: Calendar { GesundheitTests.berlin }
    static func zeit(_ tag: Int, _ h: Int, _ m: Int) -> Date { GesundheitTests.zeit(tag, h, m) }

    @Test("Schlafphasen: Minuten je Phase, letzte Phase läuft bis zum Aufwachen")
    func phasen() {
        // 01:00 bis 08:00 = 420 min: 60 leicht, 90 tief, 30 wach, 120 rem, 120 leicht.
        let n = BandNacht(von: Self.zeit(21, 1, 0), bis: Self.zeit(21, 8, 0), datum: "2026-11-21",
                          phasen: [(0, .leicht), (3600, .tief), (9000, .wach), (10_800, .rem), (18_000, .leicht)])
        let m = BandRechnung.phasenMinuten(n)
        #expect(m[.leicht] == 180 && m[.tief] == 90 && m[.wach] == 30 && m[.rem] == 120)
    }

    @Test("Tage: Nacht nach Mitternacht gehört zum Aufwachtag, Schlaf ohne Wachzeit, Erholung umgerechnet")
    func tage() throws {
        var roh = BandRohdaten()
        roh.schritte = ["2026-11-20": 12_161, "2026-11-21": 300]
        roh.aktiveKcal = ["2026-11-20": 640]
        roh.naechte = [
            BandNacht(von: Self.zeit(21, 1, 40), bis: Self.zeit(21, 9, 10), datum: "2026-11-21",
                      phasen: [(0, .leicht), (5400, .tief), (10_800, .wach), (12_000, .rem), (16_000, .leicht)]),
            // Mittagsschlaf am selben Tag: zählt nicht, die längste Nacht gewinnt.
            BandNacht(von: Self.zeit(21, 14, 0), bis: Self.zeit(21, 14, 30), datum: "2026-11-21", phasen: [(0, .leicht)]),
        ]
        roh.erholung = [BandErholung(datum: "2026-11-21", hrvMs: 61, schlagAbstandMs: 1100, atemAbstandMs: 4250, stufe: 4)]
        roh.puls = ["2026-11-20": [BandPulsPunkt(minute: 10, puls: 52), BandPulsPunkt(minute: 400, puls: 131),
                                   BandPulsPunkt(minute: 900, puls: 72), BandPulsPunkt(minute: 905, puls: 0)]]
        let tage = BandRechnung.tage(aus: roh, vorhandene: [], jetzt: Self.zeit(21, 10, 0), kalender: Self.berlin)
        #expect(tage.map(\.datum) == ["2026-11-20", "2026-11-21"])
        let gestern = try #require(tage.first), heute = try #require(tage.last)
        #expect(gestern.schritte == 12_161 && gestern.aktiveKcal == 640 && gestern.schlafMin == nil)
        #expect(gestern.pulsMin == 52 && gestern.pulsMax == 131 && gestern.pulsMittel == 85)
        // 450 min im Bett, 20 min wach.
        #expect(heute.schlafMin == 430 && heute.wachMin == 20 && heute.tiefMin == 90)
        #expect(heute.schlafVon == Self.zeit(21, 1, 40) && heute.schlafBis == Self.zeit(21, 9, 10))
        #expect(heute.hrvMs == 61 && heute.pulsNacht == 55 && heute.atemProMin == 14.1 && heute.erholung == 4)
    }

    @Test("Tage mischen: Neues ersetzt, Fehlendes bleibt, älter als 100 Tage fällt weg")
    func mischen() throws {
        var alt = BandTag(datum: "2026-11-20")
        alt.schritte = 9000; alt.hrvMs = 55
        var uralt = BandTag(datum: "2026-07-01")
        uralt.schritte = 4000
        var roh = BandRohdaten()
        roh.schritte = ["2026-11-20": 12_161]
        let tage = BandRechnung.tage(aus: roh, vorhandene: [alt, uralt], jetzt: Self.zeit(21, 10, 0), kalender: Self.berlin)
        #expect(tage.count == 1)
        #expect(tage.first?.schritte == 12_161 && tage.first?.hrvMs == 55)
    }

    @Test("Live-Puls: Fenster von drei Minuten, frisch nur wenige Sekunden, Lücken zählen nicht in die Spanne")
    func live() {
        let start = Self.zeit(21, 10, 0)
        var v: [PulsProbe] = []
        for s in 0..<240 {
            v = BandRechnung.verlauf(v, plus: PulsProbe(zeit: start.addingTimeInterval(Double(s)), puls: s == 200 ? nil : 60 + s % 10))
        }
        #expect(v.count == 181)
        #expect(BandRechnung.aktuell(v, jetzt: start.addingTimeInterval(241)) == 69)
        #expect(BandRechnung.aktuell(v, jetzt: start.addingTimeInterval(260)) == nil)
        #expect(BandRechnung.spanne(v) == .init(min: 60, max: 69, mittel: 65))
        #expect(BandRechnung.spanne([PulsProbe(zeit: start, puls: nil)]) == nil)
        #expect(BandRechnung.einordnung(puls: 58, nachtpuls: 55) == "Ruhe")
        #expect(BandRechnung.einordnung(puls: 72, nachtpuls: 55) == "entspannt")
        #expect(BandRechnung.einordnung(puls: 150, nachtpuls: 55) == "sehr hoch")
    }

    @Test("Abgleich-Takt: frühestens nach 15 Minuten, außer auf Knopfdruck")
    func takt() {
        let t = Self.zeit(21, 10, 0)
        #expect(BandRechnung.sollAbgleichen(zuletzt: nil, jetzt: t, erzwingen: false))
        #expect(!BandRechnung.sollAbgleichen(zuletzt: t.addingTimeInterval(-600), jetzt: t, erzwingen: false))
        #expect(BandRechnung.sollAbgleichen(zuletzt: t.addingTimeInterval(-600), jetzt: t, erzwingen: true))
        #expect(BandRechnung.sollAbgleichen(zuletzt: t.addingTimeInterval(-901), jetzt: t, erzwingen: false))
    }

    @Test("band.json: alle Schlüssel werden geschrieben (auch null) und wieder gelesen")
    func datei() throws {
        var t = BandTag(datum: "2026-11-21")
        t.schlafMin = 430; t.schlafVon = Self.zeit(21, 1, 40); t.hrvMs = 61
        let daten = try JSONFormat.kodierer(.vertrag).encode(BandDatei(erzeugt: Self.zeit(21, 10, 0), geraet: "Polar Loop", akkuProzent: 82, tage: [t]))
        let objekt = try #require(try JSONSerialization.jsonObject(with: daten) as? [String: Any])
        #expect(Set(objekt.keys) == ["vertrag", "erzeugt", "geraet", "akku_prozent", "schlafbedarf_min", "tage"])
        let tag = try #require((objekt["tage"] as? [[String: Any]])?.first)
        #expect(Set(tag.keys) == ["datum", "schritte", "aktive_kcal", "schlaf_min", "schlaf_von", "schlaf_bis", "leicht_min",
                                  "tief_min", "rem_min", "wach_min", "hrv_ms", "puls_nacht", "atem_pro_min", "erholung",
                                  "puls_min", "puls_max", "puls_mittel", "einheiten", "haut_temp",
                                  "training_kcal", "grund_kcal"])
        #expect(tag["schritte"] is NSNull && tag["schlaf_min"] as? Int == 430)
        #expect((tag["schlaf_von"] as? String)?.wholeMatch(of: PrueferTests.zeitMuster) != nil)
        let zurueck = try JSONFormat.dekodierer(.vertrag).decode(BandDatei.self, from: daten)
        #expect(zurueck.tage == [t] && zurueck.akkuProzent == 82 && zurueck.geraet == "Polar Loop")
    }

    @Test("Polar rechnet Tage in UTC: Ortstag hin und zurück, auch kurz nach Mitternacht")
    func utc() {
        let kurzNachMitternacht = Self.zeit(21, 0, 30) // 20.11. 23:30 UTC
        let tag = PolarTreiber.utcTag(kurzNachMitternacht, kalender: Self.berlin)
        #expect(PolarTreiber.text(utcTag: tag) == "2026-11-21")
        #expect(PolarTreiber.text(DateComponents(year: 2026, month: 3, day: 7)) == "2026-03-07")
        #expect(PolarTreiber.text(DateComponents(year: 0, month: 0, day: 0)) == nil)
    }

    @Test("Ablauf mit Beispielband: koppeln → verbunden → Puls läuft → Abgleich schreibt band.json → vergessen")
    func ablauf() async throws {
        let tmp = try TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.band.\(UUID().uuidString)"))
        let kern = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
        await kern.hochfahren()
        let band = kern.band
        #expect(band.zustand == .nichtGekoppelt && !band.gekoppelt)

        band.setzeVordergrund(true, ort: kern.ort)
        band.koppeln(BandFund(id: BeispielBand.kennung, name: "Polar Loop DEMO1234", rssi: -50))
        #expect(band.gekoppelt && d.string(forKey: "bandId") == BeispielBand.kennung)
        for _ in 0..<100 where band.abgeglichenUm == nil || band.verlauf.isEmpty {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(band.zustand == .verbunden && band.akku == 82)
        #expect(band.puls() != nil && band.verlauf.count > 100)
        #expect(band.tage.count >= 13 && band.letzteNacht?.schlafMin != nil && !band.pulsHeute.isEmpty)

        let datei = try JSONFormat.dekodierer(.vertrag).decode(BandDatei.self, from: Data(contentsOf: kern.ort.bandDatei))
        #expect(datei.tage == band.tage && datei.akkuProzent == 82)

        // Im Hintergrund hält der Live-Puls an.
        kern.inaktivGeworden()
        let stand = band.verlauf.count
        try await Task.sleep(for: .milliseconds(1300))
        #expect(band.verlauf.count == stand)

        band.entkoppeln()
        #expect(band.zustand == .nichtGekoppelt && band.verlauf.isEmpty && d.string(forKey: "bandId") == nil)
        // Die abgelegten Tage bleiben.
        #expect(FileManager.default.fileExists(atPath: kern.ort.bandDatei.path))
    }

    @Test("Nachtpuls aus Schlagabständen: Fünf-Minuten-Mittel, Lücken zählen nur für die Zeit, gespeicherte Werte gewinnen")
    func pulsAusAbstaenden() {
        // 03:00 Uhr: 400 Schläge mit 1000 ms (60/min), dann 2 Minuten ohne Hautkontakt, dann 300 Schläge mit 1200 ms (50/min).
        var a: [(ms: Int, gueltig: Bool)] = Array(repeating: (1000, true), count: 400)
        a += Array(repeating: (1000, false), count: 120)
        a += Array(repeating: (1200, true), count: 300)
        let p = BandRechnung.pulsAusAbstaenden(startSekunde: 3 * 3600, abstaende: a)
        #expect(p.first == BandPulsPunkt(minute: 180, puls: 60))
        #expect(p.last?.puls == 50 && p.allSatisfy { $0.minute % 5 == 0 && $0.minute >= 180 && $0.minute < 200 })
        // Zu wenige Schläge oder unsinnige Abstände ergeben keinen Punkt.
        #expect(BandRechnung.pulsAusAbstaenden(startSekunde: 0, abstaende: Array(repeating: (1000, true), count: 10)).isEmpty)
        #expect(BandRechnung.pulsAusAbstaenden(startSekunde: 0, abstaende: Array(repeating: (5000, true), count: 50)).isEmpty)
        let m = BandRechnung.mischePuls([BandPulsPunkt(minute: 182, puls: 77)], p)
        #expect(m.first == BandPulsPunkt(minute: 182, puls: 77) && m.count == p.count)
        #expect(PolarTreiber.sekunde("03:00:07.50") == 10_807 && PolarTreiber.sekunde("kaputt") == nil)
        // Ein Wert je fünf Minuten; eine spätere, kürzere Lesung ergänzt die Kurve und löscht nichts.
        let doppelt = [BandPulsPunkt(minute: 600, puls: 80), BandPulsPunkt(minute: 602, puls: 90), BandPulsPunkt(minute: 606, puls: 70)]
        #expect(BandRechnung.pulsRaster(doppelt) == [BandPulsPunkt(minute: 600, puls: 85), BandPulsPunkt(minute: 605, puls: 70)])
        let spaeter = BandRechnung.pulsErgaenzen(doppelt, [BandPulsPunkt(minute: 607, puls: 72), BandPulsPunkt(minute: 700, puls: 95)])
        #expect(spaeter == [BandPulsPunkt(minute: 600, puls: 85), BandPulsPunkt(minute: 605, puls: 72), BandPulsPunkt(minute: 700, puls: 95)])
    }

    @Test("Belastungsblock: viele Werte unter einer Startzeit füllen ihre ganze Dauer, nicht nur einen Punkt")
    func pulsAusBloecken() {
        // 05:55 und 06:00 ein Wert (Ruhe), 06:00:30 ein Block mit 90 Minuten Training (ein Wert je Sekunde),
        // danach 07:35 wieder Ruhe.
        let training = Array(repeating: 120, count: 45 * 60) + Array(repeating: 150, count: 45 * 60)
        let p = BandRechnung.pulsAusBloecken([(5 * 3600 + 55 * 60, [92]), (6 * 3600, [104]), (6 * 3600 + 30, training),
                                              (7 * 3600 + 35 * 60, [100])])
        #expect(p.first == BandPulsPunkt(minute: 355, puls: 92) && p.last == BandPulsPunkt(minute: 455, puls: 100))
        let kurve = BandRechnung.pulsRaster(p)
        #expect(BandRechnung.pulsLuecken(kurve).isEmpty)
        #expect(kurve.first { $0.minute == 380 }?.puls == 120 && kurve.first { $0.minute == 440 }?.puls == 150)
        // Der Block endet um 07:30:30 und reicht nicht in die Ruhe danach.
        #expect(p.filter { $0.minute > 450 } == [BandPulsPunkt(minute: 455, puls: 100)])
        // Mehr Werte, als bis zum nächsten Block Platz ist: zusammenrücken statt überlaufen.
        let eng = BandRechnung.pulsAusBloecken([(0, Array(repeating: 130, count: 1200)), (600, [70])])
        #expect(eng.filter { $0.puls == 130 }.map(\.minute) == Array(0..<10) && eng.last == BandPulsPunkt(minute: 10, puls: 70))
        // Nullen (keine Messung) zählen für die Zeit, nicht für den Puls; über Mitternacht fällt nichts in den Tag.
        let nullen = BandRechnung.pulsAusBloecken([(0, Array(repeating: 0, count: 60) + Array(repeating: 110, count: 60))])
        #expect(nullen == [BandPulsPunkt(minute: 1, puls: 110)])
        #expect(BandRechnung.pulsAusBloecken([(86_390, Array(repeating: 100, count: 60))]) == [BandPulsPunkt(minute: 1439, puls: 100)])
        // Trainingseinheit: Werte als Unterschiede ab einem Stützpunkt, alle fünf Sekunden ein Wert.
        #expect(BandRechnung.ausUnterschieden([0, 2, 3, 0, -5, 400], stuetzen: [0: 100, 3: 140]) == [100, 102, 105, 140, 135, 0])
        let einheit = BandRechnung.pulsAusBloecken([(6 * 3600, Array(repeating: 130, count: 720))], sekundenJeWert: 5)
        #expect(einheit.count == 60 && einheit.first?.minute == 360 && einheit.last?.minute == 419)
        // Zusammenfassung der Einheit für band.json; sie überlebt das Aufräumen des Bandes und hebt den Tageshöchstwert.
        let von = Self.zeit(23, 6, 0)
        let e = BandRechnung.einheit(von: von, werte: [0, 0] + Array(repeating: 120, count: 3000) + Array(repeating: 160, count: 3000), sekundenJeWert: 1)
        #expect(e == BandEinheit(von: von, min: 100, pulsMittel: 140, pulsMax: 160))
        #expect(BandRechnung.einheit(von: von, werte: [100, 100], sekundenJeWert: 1) == nil)
        var roh = BandRohdaten()
        roh.einheiten["2026-11-23"] = [BandEinheit(von: von, min: 100, pulsMittel: 140, pulsMax: 160)]
        roh.puls["2026-11-23"] = [BandPulsPunkt(minute: 600, puls: 90)]
        let jetzt = Self.zeit(23, 18, 0)
        let erst = BandRechnung.tage(aus: roh, vorhandene: [], jetzt: jetzt, kalender: Self.berlin)
        #expect(erst.last?.einheiten.count == 1 && erst.last?.pulsMax == 160)
        var spaeter = BandRohdaten()
        spaeter.einheiten["2026-11-23"] = [BandEinheit(von: von, min: 101, pulsMittel: 141, pulsMax: 161),
                                           BandEinheit(von: Self.zeit(23, 14, 0), min: 30, pulsMittel: 120, pulsMax: 150)]
        let dann = BandRechnung.tage(aus: spaeter, vorhandene: erst, jetzt: jetzt, kalender: Self.berlin)
        #expect(dann.last?.einheiten.map(\.min) == [101, 30])
        // Weg oder Training: Schritte je Minute aus der Minuten-Aktivität; fehlen sie später, bleiben die alten stehen.
        let minuten: [(beginn: Date, sekunden: Int, schritte: [Int])] = [(Self.zeit(23, 0, 0), 60, Array(repeating: 0, count: 360) + Array(repeating: 100, count: 30) + Array(repeating: 10, count: 1050))]
        #expect(BandRechnung.schritte(von: von, bis: Self.zeit(23, 6, 30), abschnitte: minuten) == 3000)
        #expect(BandRechnung.schritte(von: Self.zeit(24, 6, 0), bis: Self.zeit(24, 7, 0), abschnitte: minuten) == nil)
        #expect(BandEinheit(von: von, min: 30, schritte: 3000).art == .weg && BandEinheit(von: von, min: 100, schritte: 1500).art == .bewegung)
        #expect(BandEinheit(von: von, min: 30).art == nil)
        // Training heißt eine Einheit nur, wenn der Nutzer in dieser Zeit in Scotty trainiert hat; das „ja“ bleibt stehen.
        let markiert = BandRechnung.mitTraining(dann, zeiten: [Self.zeit(23, 6, 40)])
        #expect(markiert.last?.einheiten.map(\.art) == [.training, nil] && markiert.last?.einheiten.map(\.mitTraining) == [true, false])
        #expect(BandRechnung.mitTraining(markiert, zeiten: []).last?.einheiten.first?.mitTraining == true)
        var mitSchritten = BandRohdaten()
        mitSchritten.einheiten["2026-11-23"] = [BandEinheit(von: von, min: 101, pulsMittel: 141, pulsMax: 161, schritte: 1500)]
        let beschriftet = BandRechnung.tage(aus: mitSchritten, vorhandene: dann, jetzt: jetzt, kalender: Self.berlin)
        let wieder = BandRechnung.tage(aus: spaeter, vorhandene: beschriftet, jetzt: jetzt, kalender: Self.berlin)
        #expect(wieder.last?.einheiten.map(\.schritte) == [1500, nil])
        let daten = try? JSONFormat.kodierer(.vertrag).encode(dann)
        #expect(daten.flatMap { try? JSONFormat.dekodierer(.vertrag).decode([BandTag].self, from: $0) } == dann)
    }

    @Test("Einheit mit Hin- und Heimweg: Training reicht vom ersten bis zum letzten Eintrag, verlängert bis der Nutzer geht")
    func einheitTeilen() {
        // 05:50 Beginn: 30 min gehen (100 Schritte/min, Puls 110), 100 min Studio (5 Schritte/min, Puls 140, einmal 180),
        // 35 min heim (100 Schritte/min, Puls 115). Einträge in Scotty von 06:33 bis 07:50.
        let von = Self.zeit(23, 5, 50)
        var verlauf = Array(repeating: BandMinute(puls: 110, pulsMax: 115, schritte: 100), count: 30)
        verlauf += Array(repeating: BandMinute(puls: 140, pulsMax: 150, schritte: 5), count: 100)
        verlauf += Array(repeating: BandMinute(puls: 115, pulsMax: 120, schritte: 100), count: 35)
        verlauf[80].pulsMax = 180
        let e = BandEinheit(von: von, min: 165, pulsMittel: 130, pulsMax: 180)
        let zeiten = [Self.zeit(23, 6, 33), Self.zeit(23, 7, 10), Self.zeit(23, 7, 50)]
        let teile = BandRechnung.teile(e, verlauf: verlauf, zeiten: zeiten)
        #expect(teile.map(\.min) == [30, 100, 35] && teile.map(\.mitTraining) == [false, true, false])
        #expect(teile.map(\.art) == [.weg, .training, .weg])
        #expect(teile[1].pulsMittel == 140 && teile[1].pulsMax == 180 && teile[0].pulsMax == 115)
        #expect(teile[1].von == von.addingTimeInterval(30 * 60) && teile[0].schritte == 3000)
        // Ohne Eintrag in der Zeit bleibt die Einheit ganz; ohne Schritte gelten feste Ränder (5 davor, 15 danach).
        #expect(BandRechnung.teile(e, verlauf: verlauf, zeiten: [Self.zeit(23, 12, 0)]) == [e])
        let ohne = BandRechnung.teile(e, verlauf: verlauf.map { BandMinute(puls: $0.puls, pulsMax: $0.pulsMax) }, zeiten: zeiten)
        // Ohne Schritte: 15 min nach dem letzten Eintrag; davor reicht das Training so weit zurück, wie der Puls passt.
        #expect(ohne.map(\.min) == [30, 106, 29])
        // In den Tagen: Die Teile ersetzen die ganze Einheit; wächst das Training, bleibt kein alter Teil liegen;
        // sind Scottys Einträge später weg, bleibt die Teilung stehen.
        var roh = BandRohdaten()
        roh.einheiten["2026-11-23"] = [e]
        roh.einheitVerlauf[von] = verlauf.map { BandMinute(puls: $0.puls, pulsMax: $0.pulsMax) }
        roh.schrittAbschnitte = [(von, 60, verlauf.map { $0.schritte ?? 0 })]
        let jetzt = Self.zeit(23, 18, 0)
        let tage = BandRechnung.tage(aus: roh, vorhandene: [], jetzt: jetzt, kalender: Self.berlin)
        let frueh = BandRechnung.teileEinheiten(tage, roh: roh, zeiten: [Self.zeit(23, 6, 33)])
        // Mitten im Training (erst ein Eintrag): Training reicht vorerst 20 Minuten über den Eintrag hinaus.
        #expect(frueh.last?.einheiten.map(\.min) == [30, 34, 101])
        let geteilt = BandRechnung.teileEinheiten(BandRechnung.tage(aus: roh, vorhandene: frueh, jetzt: jetzt, kalender: Self.berlin), roh: roh, zeiten: zeiten)
        #expect(geteilt.last?.einheiten.map(\.min) == [30, 100, 35] && geteilt.last?.pulsMax == 180)
        let spaeter = BandRechnung.teileEinheiten(BandRechnung.tage(aus: roh, vorhandene: geteilt, jetzt: jetzt, kalender: Self.berlin), roh: roh, zeiten: [])
        #expect(spaeter.last?.einheiten.map(\.min) == [30, 100, 35])
    }

    @Test("Puls je Runde: Start, Spitze und Pause aus der Sekundenkurve; Supersatz zählt als eine Runde")
    func pulsRunden() throws {
        // Kurve ab 07:00: 120 Ruhe; Runde 1 von 07:01:00 bis 07:01:40 hoch auf 160, danach 100 s Abfall auf 125,
        // Runde 2 von 07:03:20 bis 07:04:00 hoch auf 170.
        let von = Self.zeit(23, 7, 0)
        var werte = Array(repeating: 120, count: 60)
        werte += (0..<40).map { 120 + $0 }              // 07:01:00 – 07:01:40 → 159
        werte += (0..<100).map { 160 - $0 * 35 / 100 }  // bis 07:03:20 → 125
        werte += (0..<40).map { 125 + $0 * 45 / 40 }    // bis 07:04:00 → 169
        werte += Array(repeating: 150, count: 120)
        let kurve = BandSekunden(von: von, sekundenJeWert: 1, werte: werte)
        let r1 = von.addingTimeInterval(105), r2 = von.addingTimeInterval(245)
        // Supersatz: die zweite Übung wird je Runde etwas später abgehakt, Satz 3 hat keine Uhrzeit.
        let t = TrainingsAngabe(uebung: "Bankdrücken", uebungQuelle: .nutzer,
                                saetze: [Satz(gewichtKg: 40, wiederholungen: 10, um: r1.addingTimeInterval(-5)),
                                         Satz(gewichtKg: 40, wiederholungen: 10, um: r2.addingTimeInterval(-5)),
                                         Satz(gewichtKg: 40, wiederholungen: 8)],
                                zweite: ZweiteUebungAngabe(art: .supersatz, uebung: "Seitheben", uebungQuelle: .nutzer,
                                                           saetze: [Satz(gewichtKg: 0, wiederholungen: 10, um: r1),
                                                                    Satz(gewichtKg: 0, wiederholungen: 10, um: r2)]))
        #expect(BandRechnung.rundenZeiten(t) == [r1, r2, nil])
        let runden = BandRechnung.pulsRunden(zeiten: BandRechnung.rundenZeiten(t), kurven: [kurve], beginn: von.addingTimeInterval(30))
        let erste = try #require(runden[0]), zweite = try #require(runden[1])
        #expect(runden.count == 3 && runden[2] == nil)
        #expect(erste.pauseSek == nil && erste.start == 120 && (154...160).contains(erste.spitze))
        // Pause: von der Spitze der ersten Runde (um 07:01:40) bis zum Tal bei 07:03:20, also rund 100 s.
        #expect((90...105).contains(zweite.pauseSek ?? 0) && (125...130).contains(zweite.start) && (155...169).contains(zweite.spitze))
        // Spät abgehakt (zwei Minuten nach dem Satz, der Puls ist schon wieder unten): gleiche Spitze, gleiche Pause.
        let spaet = BandRechnung.pulsRunden(zeiten: [r1, von.addingTimeInterval(360)], kurven: [kurve], beginn: von.addingTimeInterval(30))
        #expect(spaet[1]?.spitze == zweite.spitze && spaet[1]?.start == zweite.start && spaet[1]?.pauseSek == zweite.pauseSek)
        // Keine Kurve für die Zeit: nichts.
        #expect(BandRechnung.pulsRunden(zeiten: [Self.zeit(24, 7, 0)], kurven: [kurve], beginn: nil) == [nil])
        #expect(PulsRundenListe.text(PulsRunde(pauseSek: 100, start: 128, spitze: 162)) == "Pause 1:40 · Start 128 · Spitze 162")
        #expect(PulsRundenListe.text(PulsRunde(pauseSek: nil, start: 120, spitze: 158)) == "Start 120 · Spitze 158")
        // Die Uhrzeit wird beim Abhaken gesetzt, bleibt beim Korrigieren stehen und steht nur dann im Eintrag.
        var offen = OffeneUebung.neu(traegerId: "a", treffer: nil, quelle: nil, vorhandene: nil, ersatzGewicht: 20, jetzt: von)
        offen.bestaetige(satz: 0, jetzt: r1)
        offen.oeffne(satz: 0, jetzt: r2)
        offen.bestaetige(satz: 0, jetzt: r2)
        #expect(offen.bestaetigteSaetze.first?.um == r1)
        let json = String(data: try JSONFormat.kodierer(.vertrag).encode([Satz(gewichtKg: 40, wiederholungen: 10), Satz(gewichtKg: 40, wiederholungen: 10, um: r1)]), encoding: .utf8) ?? ""
        #expect(json.components(separatedBy: "\"um\"").count == 2)
        #expect(try JSONFormat.dekodierer(.vertrag).decode([Satz].self, from: Data(json.utf8)).map(\.um) == [nil, r1])
    }

    @Test("Text ohne Foto zu Laufband oder Dehnen ist Training, auch mit Tippfehler; Essen bleibt Essen")
    func trainingsText() throws {
        #expect(BandRechnung.istTrainingsText("Bisschen warm laufen auf laufbaned ca 10 minuten"))
        #expect(BandRechnung.istTrainingsText("10 min Dehnen") && BandRechnung.istTrainingsText("Aufwärmen am Crosstrainer"))
        #expect(BandRechnung.istTrainingsText("3 Runden Bankdrücken leicht", uebungen: ["Bankdrücken"]))
        #expect(!BandRechnung.istTrainingsText("Abends noch eine Handvoll Nüsse") && !BandRechnung.istTrainingsText("Wasser 0,5 l"))
        let tmp = TempOrdner()
        let s = EintragsSpeicher(ordner: tmp.unter("E"))
        let lauf = try s.anlegenText("warm laufen auf dem Laufband", art: nil)
        #expect(lauf.art == .training && lauf.artQuelle == .geraet)
        #expect(try s.anlegenText("Nüsse", art: nil).art == .sonstiges)
    }

    @Test("Einheit mit Aufwärmen auf dem Laufband: Gehminuten mit Trainingspuls direkt davor zählen zum Training")
    func aufwaermen() {
        // 20 min Weg (Puls 110), 10 min Laufband (viele Schritte, Puls 140), 60 min Training (Puls 145), 20 min heim.
        let von = Self.zeit(23, 6, 0)
        var verlauf = Array(repeating: BandMinute(puls: 110, pulsMax: 115, schritte: 100), count: 20)
        verlauf += Array(repeating: BandMinute(puls: 140, pulsMax: 160, schritte: 120), count: 10)
        verlauf += Array(repeating: BandMinute(puls: 145, pulsMax: 170, schritte: 5), count: 60)
        verlauf += Array(repeating: BandMinute(puls: 112, pulsMax: 118, schritte: 100), count: 20)
        let teile = BandRechnung.teile(BandEinheit(von: von, min: 110), verlauf: verlauf,
                                       zeiten: [Self.zeit(23, 6, 35), Self.zeit(23, 7, 20)])
        #expect(teile.map(\.min) == [20, 70, 20] && teile.map(\.art) == [.weg, .training, .weg])
    }

    @Test("Hauttemperatur: Median der Nacht, Abweichung vom eigenen Normalwert erst ab sieben Nächten")
    func hautTemperatur() {
        let beginn = Self.berlin.startOfDay(for: Self.zeit(23, 12, 0))
        // Ganztägige Messung alle fünf Minuten: tagsüber kühl (30 °C), im Schlaf 01:00–07:00 warm (34,5 °C).
        let ganztags: [(sekunde: Int, grad: Double)] = (0..<288).map { i in
            let s = i * 300
            return (s, (3600...25_200).contains(s) ? 34.5 : 30)
        }
        #expect(BandRechnung.hautNacht(ganztags, tagesbeginn: beginn, nacht: (Self.zeit(23, 1, 0), Self.zeit(23, 7, 0))) == 34.5)
        // Ohne bekannte Nacht: 1 bis 6 Uhr. Kurze Messung (nur die Nacht): alle Werte. Ausreißer und zu wenige Werte zählen nicht.
        #expect(BandRechnung.hautNacht(ganztags, tagesbeginn: nil, nacht: nil) == 34.5)
        let kurz: [(sekunde: Int, grad: Double)] = (0..<60).map { ($0 * 300, $0 == 5 ? 80 : 33.25) }
        #expect(BandRechnung.hautNacht(kurz, tagesbeginn: beginn, nacht: nil) == 33.25)
        #expect(BandRechnung.hautNacht(Array(kurz.prefix(4)), tagesbeginn: beginn, nacht: nil) == nil)
        var tage: [BandTag] = (10...16).map { var t = BandTag(datum: "2026-11-\($0)"); t.hautTemp = 34.0; return t }
        var heute = BandTag(datum: "2026-11-17"); heute.hautTemp = 34.6
        #expect(BandRechnung.hautAbweichung(tage: tage.dropFirst() + [heute], datum: "2026-11-17") == (nil, 6))
        tage.append(heute)
        let a = BandRechnung.hautAbweichung(tage: tage, datum: "2026-11-17")
        #expect(a.abweichung == 0.6 && a.naechte == 7)
        #expect(NachtKarte.hautText(abweichung: 0.6, naechte: 7) == "+0,6 °C" && NachtKarte.hautText(abweichung: nil, naechte: 3) == "lernt noch")
    }

    @Test("Ohne Polar-App: Scotty räumt das Band auf (drei Tage bleiben) und schreibt Körperdaten samt Schlafziel")
    func aufraeumenUndKoerper() async throws {
        let tmp = try TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.band.\(UUID().uuidString)"))
        let treiber = BeispielBand()
        let e = Einstellungen(speicher: d)
        #expect(e.bandAufraeumen)
        e.schlafbedarfMinuten = 450
        let kern = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: e, bandTreiber: treiber)
        await kern.hochfahren()
        let band = kern.band
        band.setzeVordergrund(true, ort: kern.ort)
        band.koppeln(BandFund(id: BeispielBand.kennung, name: "Polar Loop DEMO1234", rssi: -50))
        for _ in 0..<100 where band.abgeglichenUm == nil || band.koerper == nil || treiber.geloeschtBis == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        let grenze = try #require(treiber.geloeschtBis)
        let heute = band.kalender.startOfDay(for: Zeitgeber.jetzt)
        #expect(band.kalender.dateComponents([.day], from: grenze, to: heute).day == BandRechnung.behalteTage)
        // Das Schlafziel auf dem Band folgt beim Abgleich dem Schlafbedarf.
        for _ in 0..<40 where band.koerper?.schlafzielMin != 450 { try await Task.sleep(for: .milliseconds(25)) }
        #expect(band.koerper?.groesseCm == 182 && band.koerper?.schlafzielMin == 450 && band.koerper?.gewichtKg == 80)
        // F18: Das Schlafziel steht schon, der Abgleich läuft aber noch; währenddessen lehnt das Band das Schreiben ab.
        for _ in 0..<80 where band.gleichtAb || band.schreibtKoerper { try await Task.sleep(for: .milliseconds(25)) }

        #expect(await band.koerperSchreiben(groesseCm: 182, gewichtKg: 78.5))
        #expect(band.koerper?.gewichtKg == 78.5 && band.koerper?.schlafzielMin == 450 && band.koerper?.pulsMax == 185)
        // Echtes Gewicht: unter 1 kg Abweichung bleibt das Band, darüber wird nachgeführt.
        band.gewichtQuelle = { 79.0 }
        await band.abgleichen(erzwingen: true)
        #expect(band.koerper?.gewichtKg == 78.5)
        band.gewichtQuelle = { 80.24 }
        await band.abgleichen(erzwingen: true)
        #expect(band.koerper?.gewichtKg == 80.2 && band.koerper?.groesseCm == 182)

        let g = BandKoerper(groesseCm: 10, gewichtKg: 999, schlafzielMin: 60, geburt: Testzeit.jetzt, maennlich: true, pulsMax: 500,
                            ruhepuls: 0, vo2Max: 0, trainingsstufe: 33, alltag: 9).gestutzt
        #expect(g.groesseCm == 90 && g.gewichtKg == 300 && g.schlafzielMin == 300 && g.pulsMax == 240)
        #expect(g.ruhepuls == 20 && g.vo2Max == 10 && g.trainingsstufe == 30 && g.alltag == 3)
    }

    @Test("F33: „Größe aufs Band schreiben“ bestätigt den Erfolg und meldet einen Fehler")
    func koerperMeldung() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.band.\(UUID().uuidString)"))
        let treiber = BeispielBand()
        let kern = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d), bandTreiber: treiber)
        await kern.hochfahren()
        let band = kern.band
        band.setzeVordergrund(true, ort: kern.ort)
        band.koppeln(BandFund(id: BeispielBand.kennung, name: "Polar Loop DEMO1234", rssi: -50))
        for _ in 0..<100 where band.abgeglichenUm == nil || band.koerper == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        for _ in 0..<80 where band.gleichtAb || band.schreibtKoerper { try await Task.sleep(for: .milliseconds(25)) }
        // Gerätetest 1.12.: keine Meldung, weder bei Erfolg noch bei Fehler.
        #expect(band.koerperMeldung == nil)
        #expect(await band.koerperSchreiben(groesseCm: 184, gewichtKg: 80))
        #expect(band.koerperMeldung == BandMeldung(ok: true, text: "Gespeichert: Das Band rechnet jetzt mit 184 cm."))
        treiber.koerperScheitert = true
        #expect(await band.koerperSchreiben(groesseCm: 185, gewichtKg: 80) == false)
        #expect(band.koerperMeldung?.ok == false)
        #expect(band.koerperMeldung?.text.hasPrefix("Das Band hat die Größe nicht übernommen.") == true)
        #expect(band.koerper?.groesseCm == 184)
        // Nicht verbunden: gleich eine Meldung statt nichts.
        band.entkoppeln()
        #expect(band.koerperMeldung == nil)
        #expect(await band.koerperSchreiben(groesseCm: 186, gewichtKg: 80) == false)
        #expect(band.koerperMeldung == .koerperBesetzt)
    }

    @Test("Software des Bandes: Update finden, erst abgleichen, dann einspielen; danach aktuell")
    func firmware() async throws {
        let tmp = try TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.band.\(UUID().uuidString)"))
        let kern = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d),
                             bandTreiber: BeispielBand(updateDa: true))
        await kern.hochfahren()
        let band = kern.band
        band.setzeVordergrund(true, ort: kern.ort)
        band.koppeln(BandFund(id: BeispielBand.kennung, name: "Polar Loop DEMO1234", rssi: -50))
        for _ in 0..<100 where band.abgeglichenUm == nil || band.firmwareVersion == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(band.firmwareVersion == "1.0.0" && band.firmwareStand == nil && band.updateSperre == nil)
        await band.firmwarePruefen()
        #expect(band.firmwareStand == .verfuegbar(version: "2.0.0"))

        let vorher = try #require(band.abgeglichenUm)
        await band.firmwareAktualisieren()
        #expect(band.updateSchritt == .fertig && !band.updateLaeuft && band.firmwareStand == .aktuell)
        #expect(try #require(band.abgeglichenUm) > vorher)
        for _ in 0..<40 where band.firmwareVersion != "2.0.0" { try await Task.sleep(for: .milliseconds(25)) }
        #expect(band.firmwareVersion == "2.0.0")
    }

    @Test("F34: Kommt die Version nicht über Bluetooth, liest Scotty sie aus der Geräte-Datei des Bands")
    func firmwareOhneDIS() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.band.\(UUID().uuidString)"))
        let kern = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d),
                             bandTreiber: BeispielBand(ohneDIS: true))
        await kern.hochfahren()
        let band = kern.band
        band.setzeVordergrund(true, ort: kern.ort)
        band.koppeln(BandFund(id: BeispielBand.kennung, name: "Polar Loop DEMO1234", rssi: -50))
        for _ in 0..<100 where band.abgeglichenUm == nil || band.firmwareVersion == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        // Gerätetest 1.12.: „unbekannt · aktuell“ – die Version kam nie an.
        #expect(band.firmwareVersion == "1.0.0")
        await band.firmwarePruefen()
        #expect(EinstellungenAnsicht.softwareText(band) == "1.0.0 · aktuell")
    }

    @Test("F37: Band-Tage gregorianisch, auch mit buddhistischem Gerätekalender")
    func utcTagGregorianisch() {
        var buddhistisch = Calendar(identifier: .buddhist)
        buddhistisch.timeZone = Self.berlin.timeZone
        let mittag = Self.zeit(30, 12, 0)
        #expect(PolarTreiber.text(utcTag: PolarTreiber.utcTag(mittag, kalender: buddhistisch)) == "2026-11-30")
        #expect(PolarTreiber.utcTag(mittag, kalender: buddhistisch) == PolarTreiber.utcTag(mittag, kalender: Self.berlin))
        // Kurz nach Mitternacht in Berlin ist in UTC noch der Vortag; gezählt wird der Berliner Tag.
        #expect(PolarTreiber.text(utcTag: PolarTreiber.utcTag(GesundheitTests.zeit(1, 0, 30, monat: 12), kalender: buddhistisch)) == "2026-12-01")
    }

    @Test("F34: Geräte-Datei: Version aus Feld 3 wie im SDK, kaputte Daten ergeben nichts")
    func geraeteDatei() {
        let modell = Array("Polar Loop".utf8)
        // bootloader 1.0.5 (Feld 1), device 5.0.12 (Feld 3), svn 300 (Feld 4), Modell (Feld 7).
        let datei: [UInt8] = [0x0A, 0x06, 0x08, 0x01, 0x10, 0x00, 0x18, 0x05,
                              0x1A, 0x06, 0x08, 0x05, 0x10, 0x00, 0x18, 0x0C,
                              0x20, 0xAC, 0x02,
                              0x3A, UInt8(modell.count)] + modell
        #expect(BandGeraeteDatei.version(Data(datei)) == "5.0.12")
        // Fehlende Felder zählen als 0 (Protobuf lässt Nullen weg).
        #expect(BandGeraeteDatei.version(Data([0x1A, 0x04, 0x08, 0x06, 0x18, 0x01])) == "6.0.1")
        #expect(BandGeraeteDatei.version(Data()) == nil)
        #expect(BandGeraeteDatei.version(Data([0x0A, 0x02, 0x08, 0x01])) == nil)   // ohne Feld 3
        #expect(BandGeraeteDatei.version(Data([0x1A, 0x10, 0x08])) == nil)         // Länge zu groß
        #expect(BandGeraeteDatei.version(Data([0x1A, 0x00])) == nil)               // leere Version
    }

    @Test("F34: Ohne Versionsnummer ein ehrlicher Text statt „unbekannt · aktuell“")
    func softwareText() {
        #expect(EinstellungenAnsicht.softwareText(version: nil, stand: .aktuell) == "aktuell laut Polar")
        #expect(EinstellungenAnsicht.softwareText(version: nil, stand: .verfuegbar(version: "2.1.0")) == "2.1.0 verfügbar")
        #expect(EinstellungenAnsicht.softwareText(version: nil, stand: .unklar("x")) == "Prüfung fehlgeschlagen")
        #expect(EinstellungenAnsicht.softwareText(version: nil, stand: nil) == "noch nicht gelesen")
        #expect(EinstellungenAnsicht.softwareText(version: "5.0.12", stand: .aktuell) == "5.0.12 · aktuell")
        for stand: BandFirmwareStand? in [.aktuell, .verfuegbar(version: "2"), .unklar("x"), nil] {
            #expect(!EinstellungenAnsicht.softwareText(version: nil, stand: stand).contains("unbekannt"))
        }
    }

    @Test("Morgens: Band zeichnet noch Schlaf auf → keine Nacht; „Ich bin wach“ beendet und holt sie ab")
    func schlafBeenden() async throws {
        let tmp = try TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.band.\(UUID().uuidString)"))
        let treiber = BeispielBand(schlafLaeuft: true)
        let kern = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d),
                             bandTreiber: treiber)
        await kern.hochfahren()
        let band = kern.band
        band.schlafWartezeit = .milliseconds(20)
        band.setzeVordergrund(true, ort: kern.ort)
        band.koppeln(BandFund(id: BeispielBand.kennung, name: "Polar Loop DEMO1234", rssi: -50))
        for _ in 0..<100 where band.abgeglichenUm == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(band.schlafLaeuft && band.nachtVonHeute() == nil)
        // F18: Der erste Abgleich nach dem Koppeln kann noch laufen; solange weist das Band jeden weiteren ab.
        for _ in 0..<80 where band.gleichtAb { try await Task.sleep(for: .milliseconds(25)) }
        // Die Frage „Schon wach?“ kommt nur zwischen 4 und 15 Uhr; „Noch nicht“ vertagt sie um eine halbe Stunde.
        let k = band.kalender
        let morgens = try #require(k.date(bySettingHour: 8, minute: 0, second: 0, of: Zeitgeber.jetzt))
        let nachts = try #require(k.date(bySettingHour: 1, minute: 0, second: 0, of: Zeitgeber.jetzt))
        band.wachFrageSpaeter(jetzt: nachts)
        await band.abgleichen(erzwingen: true, jetzt: nachts.addingTimeInterval(3600))
        #expect(!band.wachFrageOffen)
        await band.abgleichen(erzwingen: true, jetzt: morgens)
        #expect(band.wachFrageOffen)
        band.wachFrageSpaeter(jetzt: morgens)
        await band.abgleichen(erzwingen: true, jetzt: morgens.addingTimeInterval(600))
        #expect(!band.wachFrageOffen)
        await band.abgleichen(erzwingen: true, jetzt: morgens.addingTimeInterval(2400))
        #expect(band.wachFrageOffen)

        // „Ich bin wach“ mitten im Abgleich (genau dann erscheint die Frage): Das Band weist einen zweiten Auftrag
        // ab, also wartet Scotty den Abgleich ab, statt einen Fehler zu zeigen.
        treiber.leseDauer = .milliseconds(300)
        let abgleich = Task { await band.abgleichen(erzwingen: true, jetzt: morgens.addingTimeInterval(2500)) }
        for _ in 0..<100 where !band.gleichtAb { try await Task.sleep(for: .milliseconds(10)) }
        #expect(band.gleichtAb)
        await band.schlafBeenden()
        await abgleich.value
        treiber.leseDauer = .zero
        #expect(band.fehler == nil)
        #expect(!band.schlafLaeuft && !band.beendetSchlaf && band.hinweis == nil && !band.wachFrageOffen)
        #expect(band.nachtVonHeute()?.schlafVon != nil)
        let datei = try JSONFormat.dekodierer(.vertrag).decode(BandDatei.self, from: Data(contentsOf: kern.ort.bandDatei))
        #expect(datei.tage == band.tage)
    }

    @Test("Schlafschuld: Summe über 14 Nächte, lange Nächte bauen ab, fehlende zählen nicht, nie unter null")
    func schlafschuld() {
        func tag(_ t: Int, _ min: Int?) -> BandTag {
            var b = BandTag(datum: String(format: "2026-11-%02d", t)); b.schlafMin = min; b.schritte = 1; return b
        }
        let jetzt = Self.zeit(21, 10, 0)
        // 19.: 6 h (−120), 20.: 9 h (+60), 21.: 7 h (−60) → 120 min Schuld; 18. ohne Messung; 1.11. außerhalb.
        let tage = [tag(1, 200), tag(18, nil), tag(19, 360), tag(20, 540), tag(21, 420)]
        let s = BandRechnung.schlafschuld(tage: tage, bedarfMin: 480, jetzt: jetzt, kalender: Self.berlin)
        #expect(s.minuten == 120 && s.naechte == 3 && s.belastbar && s.fenster.count == 14)
        #expect(s.fenster.first?.datum == "2026-11-08" && s.fenster.last?.datum == "2026-11-21")
        let satt = BandRechnung.schlafschuld(tage: [tag(19, 600), tag(20, 600), tag(21, 600)], bedarfMin: 480, jetzt: jetzt, kalender: Self.berlin)
        #expect(satt.minuten == 0)
        let wenig = BandRechnung.schlafschuld(tage: [tag(21, 300)], bedarfMin: 480, jetzt: jetzt, kalender: Self.berlin)
        #expect(wenig.minuten == 180 && !wenig.belastbar)
        #expect(BandRechnung.schuldEinordnung(minuten: 30) == "ausgeschlafen")
        #expect(BandRechnung.schuldEinordnung(minuten: 400) == "deutlich im Minus")
    }

    @Test("Bio-Tag: nach Mitternacht bleibt der Vortag „Heute“, wenn die Zentrale das nach Mitternacht so sagt")
    func bioTag() {
        let k = Self.berlin
        var s = Stand()
        s.heute = Heute(datum: "2026-11-20")
        s.erzeugt = Self.zeit(21, 1, 15)
        #expect(s.heuteIstAktuell(jetzt: Self.zeit(21, 1, 30), kalender: k))
        #expect(!s.heuteIstAktuell(jetzt: Self.zeit(21, 13, 0), kalender: k))
        // Auswertung noch von gestern Abend: nicht aktuell.
        s.erzeugt = Self.zeit(20, 21, 58)
        #expect(!s.heuteIstAktuell(jetzt: Self.zeit(21, 1, 30), kalender: k))
        s.heute = Heute(datum: "2026-11-21")
        #expect(s.heuteIstAktuell(jetzt: Self.zeit(21, 1, 30), kalender: k))
    }

    @Test("Bewegung & Schlaf: Lücken aus Apple Health füllt das Band, vorhandene Werte bleiben")
    func bewegung() {
        var w = HeutigeBewegung()
        w.schritte = 5000
        var t = BandTag(datum: "2026-11-21")
        t.schritte = 7000; t.schlafMin = 430; t.pulsNacht = 55
        #expect(BewegungAbschnitt.ergaenze(&w, band: t))
        #expect(w.schritte == 5000 && w.schlafMin == 430 && w.ruhepuls == 55)
        var voll = w
        #expect(!BewegungAbschnitt.ergaenze(&voll, band: t))
        #expect(!BewegungAbschnitt.ergaenze(&w, band: nil))
    }
}

@Suite("Polar Loop – Puls der Nacht")
struct NachtPulsTests {
    static let berlin: Calendar = {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return k
    }()

    static func zeit(_ tag: Int, _ stunde: Int, _ minute: Int) -> Date {
        berlin.date(from: DateComponents(year: 2026, month: 11, day: tag, hour: stunde, minute: minute))!
    }

    @Test("Die Kurve geht über Mitternacht und endet beim Aufwachen")
    func ueberMitternacht() {
        let puls = ["2026-11-27": [BandPulsPunkt(minute: 22 * 60, puls: 80), BandPulsPunkt(minute: 23 * 60 + 30, puls: 62),
                                   BandPulsPunkt(minute: 23 * 60 + 32, puls: 60)],
                    "2026-11-28": [BandPulsPunkt(minute: 180, puls: 50), BandPulsPunkt(minute: 7 * 60, puls: 58),
                                   BandPulsPunkt(minute: 8 * 60, puls: 90)]]
        let k = BandRechnung.nachtPuls(von: Self.zeit(27, 23, 10), bis: Self.zeit(28, 7, 5), puls: puls, kalender: Self.berlin)
        #expect(k.map(\.puls) == [61, 50, 58])
        #expect(k.first?.zeit == Self.zeit(27, 23, 30) && k.last?.zeit == Self.zeit(28, 7, 0))
    }

    @Test("Spätere Lesung ohne den Vortag löscht den Abend nicht, 14 Nächte bleiben")
    func nachfuehren() {
        var t = BandTag(datum: "2026-11-28")
        t.schlafVon = Self.zeit(27, 23, 10)
        t.schlafBis = Self.zeit(28, 7, 5)
        let erst = BandRechnung.nachtPulsNachfuehren([:], tage: [t], puls: [
            "2026-11-27": [BandPulsPunkt(minute: 23 * 60 + 30, puls: 62)],
            "2026-11-28": [BandPulsPunkt(minute: 180, puls: 50)]], kalender: Self.berlin)
        let dann = BandRechnung.nachtPulsNachfuehren(erst, tage: [t], puls: [
            "2026-11-28": [BandPulsPunkt(minute: 180, puls: 52), BandPulsPunkt(minute: 240, puls: 49)]], kalender: Self.berlin)
        #expect(dann["2026-11-28"]?.map(\.puls) == [62, 52, 49])

        var alt: [String: [NachtPulsPunkt]] = [:]
        for tag in 1...20 { alt[String(format: "2026-10-%02d", tag)] = [NachtPulsPunkt(zeit: Self.zeit(1, 3, 0), puls: 50)] }
        let gekuerzt = BandRechnung.nachtPulsNachfuehren(alt, tage: [], puls: [:], kalender: Self.berlin)
        #expect(gekuerzt.count == 14 && gekuerzt["2026-10-06"] == nil && gekuerzt["2026-10-07"] != nil)
    }
}

@Suite("Band-Schritte für Apple Health")
struct BandSchritteHealthTests {
    @Test("Minuten-Schritte werden 5-Minuten-Stücke, leere Minuten bleiben Lücke, Zukunft fällt weg")
    func stuecke() {
        let beginn = Date(timeIntervalSince1970: 1_800_000_000)   // durch 300 teilbar
        let minuten = [10, 0, 5, 0, 0, 0, 0, 0, 0, 0, 7]          // Minute 0–4: 15, 5–9: 0, 10: 7
        let s = BandRechnung.schrittStuecke([(beginn, 60, minuten)], bis: beginn.addingTimeInterval(600))
        #expect(s == [1_800_000_000: 15])
        let alle = BandRechnung.schrittStuecke([(beginn, 60, minuten)])
        #expect(alle == [1_800_000_000: 15, 1_800_000_600: 7])
        let gemischt = BandRechnung.schrittStueckeMischen([1_800_000_000: 3, 1_000: 9], alle, jetzt: beginn)
        #expect(gemischt == [1_800_000_000: 15, 1_800_000_600: 7])
    }

    @Test("Soll: je Stück eine Probe mit eigener Kennung; ein gewachsenes Stück wird ersetzt, nicht verdoppelt")
    func soll() {
        let jetzt = Date(timeIntervalSince1970: 1_800_001_000)
        let s = HealthSchreibRechnung.soll(eintraege: [], auswertungen: [:], waage: [],
                                           schritte: [1_800_000_000: 15, 1_800_000_300: 0], jetzt: jetzt)
        #expect(s.wuensche.map(\.kennung) == ["scotty.schritte.1800000000"])
        #expect(s.wuensche.first?.inhalt == .schritte(anzahl: 15, sekunden: 300))
        let zuletzt = ["scotty.schritte.1800000000": HealthGeschrieben(version: 1, zeit: Date(timeIntervalSince1970: 1_800_000_000),
                                                                        inhalt: .schritte(anzahl: 9, sekunden: 300))]
        let a = HealthSchreibRechnung.abgleich(soll: s, zuletzt: zuletzt)
        guard case .schreiben(let p) = a.first else { Issue.record("nichts geschrieben"); return }
        #expect(a.count == 1)
        #expect(p.ersetzt && p.version == 2)
        #expect(HealthSchreibRechnung.abgleich(soll: s, zuletzt: ["scotty.schritte.1800000000": HealthGeschrieben(
            version: 2, zeit: Date(timeIntervalSince1970: 1_800_000_000), inhalt: .schritte(anzahl: 15, sekunden: 300))]).isEmpty)
    }
}
