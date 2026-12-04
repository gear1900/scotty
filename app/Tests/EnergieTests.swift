import Foundation
import Testing
@testable import Scotty

/// Koffein-Restmenge, Energiekurve des Tages und Erholung der Muskelgruppen (Modelle, reine Rechnung).
@MainActor
@Suite("Energie, Koffein und Muskeln")
struct EnergieTests {
    static var berlin: Calendar { GesundheitTests.berlin }
    static func zeit(_ tag: Int, _ h: Int, _ m: Int) -> Date { GesundheitTests.zeit(tag, h, m) }

    @Test("Koffein: steigt 45 Minuten an, halbiert sich alle 5 Stunden, Dosen addieren sich")
    func koffein() {
        let kaffee = [KoffeinDosis(zeit: Self.zeit(21, 8, 0), mg: 100)]
        #expect(EnergieRechnung.koffein(kaffee, um: Self.zeit(21, 7, 59)) == 0)
        // Nach 5 Stunden die Hälfte, nach 10 ein Viertel.
        #expect(abs(EnergieRechnung.koffein(kaffee, um: Self.zeit(21, 13, 0)) - 50) < 0.01)
        #expect(abs(EnergieRechnung.koffein(kaffee, um: Self.zeit(21, 18, 0)) - 25) < 0.01)
        // Nach 15 Minuten ist erst ein Drittel aufgenommen.
        let frueh = EnergieRechnung.koffein(kaffee, um: Self.zeit(21, 8, 15))
        #expect(frueh > 30 && frueh < 34)
        let zwei = kaffee + [KoffeinDosis(zeit: Self.zeit(21, 13, 0), mg: 100)]
        #expect(abs(EnergieRechnung.koffein(zwei, um: Self.zeit(21, 18, 0)) - 75) < 0.01)
    }

    @Test("Letzte Tasse: so spät, dass zur Schlafenszeit höchstens 50 mg übrig sind; sonst keine mehr")
    func letzteTasse() throws {
        let bett = Self.zeit(21, 23, 0)
        // Ohne Koffein: 95 mg müssen auf 50 fallen → 5 h · log2(95/50) ≈ 4 h 38 min vor dem Schlafen.
        let ohne = try #require(EnergieRechnung.letzteTasseBis([], schlafenszeit: bett))
        #expect(abs(bett.timeIntervalSince(ohne) / 3600 - 4.63) < 0.02)
        // Die Tasse zu genau dieser Zeit lässt 50 mg übrig.
        #expect(abs(EnergieRechnung.koffein([KoffeinDosis(zeit: ohne, mg: 95)], um: bett) - 50) < 0.1)
        // Mit einem Kaffee am Morgen muss die letzte Tasse früher sein.
        let morgens = [KoffeinDosis(zeit: Self.zeit(21, 8, 0), mg: 200)]
        let mit = try #require(EnergieRechnung.letzteTasseBis(morgens, schlafenszeit: bett))
        #expect(mit < ohne)
        // Später Energydrink: schon über der Grenze.
        #expect(EnergieRechnung.letzteTasseBis([KoffeinDosis(zeit: Self.zeit(21, 20, 0), mg: 160)], schlafenszeit: bett) == nil)
        // Eine Mini-Dosis unter dem freien Rest geht bis zur Schlafenszeit.
        #expect(EnergieRechnung.letzteTasseBis([], schlafenszeit: bett, tasse: 30) == bett)
    }

    @Test("Wachtag: Aufwachzeit vom Band, Schlafenszeit als Median der Einschlafzeiten (auch nach Mitternacht)")
    func wachtag() {
        var tage: [BandTag] = []
        // Eingeschlafen 23:30, 00:30 und 01:10 → Median 00:30.
        for (tag, h, m) in [(19, 23, 30), (20, 0, 30), (21, 1, 10)] {
            var t = BandTag(datum: String(format: "2026-11-%02d", tag))
            t.schlafVon = h >= 18 ? Self.zeit(tag - 1, h, m) : Self.zeit(tag, h, m)
            t.schlafBis = Self.zeit(tag, 8, 0)
            t.schlafMin = 420
            tage.append(t)
        }
        let tag = EnergieRechnung.tag(tage: tage, schuldMin: 120, jetzt: Self.zeit(21, 12, 0), kalender: Self.berlin)
        #expect(tag.gemessen && tag.aufgewacht == Self.zeit(21, 8, 0) && tag.schlafenszeit == Self.zeit(22, 0, 30))
        // Ohne Band: 07:00 angenommen, 16 Stunden wach.
        let ohne = EnergieRechnung.tag(tage: [], schuldMin: 0, jetzt: Self.zeit(21, 12, 0), kalender: Self.berlin)
        #expect(!ohne.gemessen && ohne.aufgewacht == Self.zeit(21, 7, 0) && ohne.schlafenszeit == Self.zeit(21, 23, 0))
    }

    @Test("Schlafbedarf lernen: erst ab 14 Nächten mit 5 guten, dann Mittel der guten Nächte auf Viertelstunden")
    func schlafbedarf() {
        func nacht(_ t: Int, _ min: Int, erholung: Int?) -> BandTag {
            var b = BandTag(datum: String(format: "2026-11-%02d", t)); b.schlafMin = min; b.erholung = erholung; return b
        }
        let jetzt = Self.zeit(21, 10, 0)
        // 13 Nächte reichen nicht.
        let wenige = (9...21).map { nacht($0, 450, erholung: 5) }
        let w = BandRechnung.schlafbedarf(tage: wenige, jetzt: jetzt, kalender: Self.berlin)
        #expect(w.minuten == nil && w.naechte == 13 && w.gute == 13)
        // 16 Nächte: 6 gute mit 7 h 50 min, 10 schlechte mit 6 h → 7 h 45 min. Das Nickerchen zählt nicht.
        var tage = (1...6).map { nacht($0, 470, erholung: 5) } + (7...16).map { nacht($0, 360, erholung: 2) }
        tage.append(nacht(17, 40, erholung: 6))
        let g = BandRechnung.schlafbedarf(tage: tage, jetzt: jetzt, kalender: Self.berlin)
        #expect(g.minuten == 465 && g.naechte == 16 && g.gute == 6)
        // Ohne Erholungsstufe zählt die HRV gegen den eigenen Median.
        var hrv = (1...16).map { nacht($0, $0 > 8 ? 510 : 390, erholung: nil) }
        for i in hrv.indices { hrv[i].hrvMs = i >= 8 ? 60 : 40 }
        #expect(BandRechnung.schlafbedarf(tage: hrv, jetzt: jetzt, kalender: Self.berlin).minuten == 510)
        // Grenzen: nie unter 6,5 und nie über 9,5 Stunden.
        let kurz = (1...16).map { nacht($0, 300, erholung: 5) }
        #expect(BandRechnung.schlafbedarf(tage: kurz, jetzt: jetzt, kalender: Self.berlin).minuten == 390)
    }

    @Test("Rückmeldung: merken, doppeltes Drücken zählt einmal, löschen, überlebt den Neustart, befinden.json")
    func befinden() async throws {
        let d = try #require(UserDefaults(suiteName: "scotty.befinden.\(UUID().uuidString)"))
        let b = Befinden(speicher: d)
        let a = b.merke(.muede, jetzt: Self.zeit(21, 14, 0))
        #expect(b.merke(.muede, jetzt: Self.zeit(21, 14, 5)) == a && b.marken.count == 1)
        b.merke(.energie, jetzt: Self.zeit(21, 14, 6))
        b.merke(.muede, jetzt: Self.zeit(21, 15, 0))
        #expect(b.marken.map(\.stufe) == [.muede, .energie, .muede])
        b.loesche(a)
        #expect(Befinden(speicher: d).marken.map(\.stufe) == [.energie, .muede])
        let tmp = try TempOrdner()
        b.ort = Ablageort(documents: tmp.url)
        await b.schreiben(jetzt: Self.zeit(21, 16, 0))
        let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: tmp.url.appendingPathComponent("Gesundheit/befinden.json"))) as? [String: Any])
        let marken = try #require(json["marken"] as? [[String: String]])
        #expect(marken.map { $0["stufe"] } == ["energie", "muede"] && marken[0]["zeit"] == VertragsZeit.text(Self.zeit(21, 14, 6)))
    }

    @Test("Energiekurve: Anlauf, zwei Hochs mit Tief dazwischen, abends runter; Schlafschuld drückt")
    func energie() throws {
        let tag = EnergieTag(aufgewacht: Self.zeit(21, 7, 0), schlafenszeit: Self.zeit(21, 23, 0), schuldMin: 0, gemessen: true)
        func e(_ h: Int, _ m: Int = 0) -> Double { EnergieRechnung.energie(um: Self.zeit(21, h, m), tag: tag) ?? -1 }
        #expect(EnergieRechnung.energie(um: Self.zeit(21, 6, 0), tag: tag) == nil)
        #expect(e(7, 10) < e(8, 30) && e(8, 30) < e(11))          // Anlauf
        #expect(e(11) > e(15) && e(18, 30) > e(15))                 // Vormittagshoch · Tief · Abendhoch
        #expect(e(22, 45) < e(18, 30) - 25)                         // Runterfahren
        #expect((5...100).contains(e(11)) && e(11) > 70)
        // Schlafdruck: Die letzte Nacht zählt am stärksten (5 Punkte je fehlender Stunde), ältere Schuld schwächer
        // (1,5 je Stunde), zusammen höchstens 25; er wächst über den Tag.
        var kurz = tag
        kurz.nachtMin = 360; kurz.bedarfMin = 480; kurz.schuldMin = 240
        #expect(abs(EnergieRechnung.schlafdruck(kurz) - (2 * 5 + 2 * 1.5)) < 0.01)
        func k(_ h: Int) -> Double { EnergieRechnung.energie(um: Self.zeit(21, h, 0), tag: kurz) ?? -1 }
        #expect(e(11) - k(11) > 6 && e(21) - k(21) > e(11) - k(11))
        var lang = tag
        lang.nachtMin = 600; lang.schuldMin = 0
        #expect(EnergieRechnung.schlafdruck(lang) == -5)
        var sehr = tag
        sehr.nachtMin = 120; sehr.schuldMin = 3000
        #expect(EnergieRechnung.schlafdruck(sehr) == 25)
        // Koffein hebt die Kurve, mit Sättigung; ohne Dosen ändert sich nichts.
        let kaffee = [KoffeinDosis(zeit: Self.zeit(21, 13, 0), mg: 150)]
        let mit = try #require(EnergieRechnung.energie(um: Self.zeit(21, 15, 0), tag: tag, dosen: kaffee))
        #expect(mit > e(15) + 5 && mit < e(15) + 14)
        #expect(EnergieRechnung.energie(um: Self.zeit(21, 12, 0), tag: tag, dosen: kaffee) == e(12))
        #expect(EnergieRechnung.koffeinSchub(mg: 100_000) < 14)
        // Beste Tasse: 45 Minuten vor dem Nachmittagstief; nachmittags gibt es keine Empfehlung mehr.
        let tief = try #require(EnergieRechnung.phasen(tag).first { $0.name == "Nachmittagstief" })
        #expect(EnergieRechnung.tasseFuersTief([], tag: tag, jetzt: Self.zeit(21, 9, 0)) == tief.von.addingTimeInterval(-2700))
        #expect(EnergieRechnung.tasseFuersTief([], tag: tag, jetzt: Self.zeit(21, 16, 0)) == nil)

        let phasen = EnergieRechnung.phasen(tag)
        #expect(phasen.map(\.name) == ["Anlauf", "Vormittagshoch", "Nachmittagstief", "Abendhoch", "Runterfahren"])
        #expect(phasen.first?.von == tag.aufgewacht && phasen.last?.bis == tag.schlafenszeit)
        #expect(EnergieRechnung.phase(um: Self.zeit(21, 15, 0), tag: tag)?.name == "Nachmittagstief")
        #expect(EnergieRechnung.phase(um: Self.zeit(21, 23, 30), tag: tag) == nil)
    }

    @Test("Muskeln: Übung trifft Haupt- und Nebenmuskeln; frisch bis 24 h, Erholung bis 72 h, nie trainiert ist bereit; Regelmäßigkeit über vier Wochen")
    func muskeln() throws {
        func einheit(_ datum: String, _ uebung: String, saetze: Int) -> Einheit {
            Einheit(datum: datum, titel: nil,
                    uebungen: [EinheitsUebung(uebung: uebung, saetze: Array(repeating: Satz(gewichtKg: 50, wiederholungen: 8), count: saetze))])
        }
        // Zuordnung am Namen, sonst über die grobe Gruppe.
        #expect(MuskelRechnung.muskeln(uebung: "Klimmzüge unterstützt", gruppe: "Rücken").haupt == [.lat])
        #expect(MuskelRechnung.muskeln(uebung: "Kabel-Crunches", gruppe: "Bauch").haupt == [.bauch])
        #expect(MuskelRechnung.muskeln(uebung: "Kurzhantel-Curls", gruppe: "Arme") == ([.bizeps], [.unterarme]))
        #expect(MuskelRechnung.muskeln(uebung: "Rumänisches Kreuzheben", gruppe: "Beine").haupt == [.beinbeuger, .gesaess])
        #expect(MuskelRechnung.muskeln(uebung: "Wadenheben sitzend", gruppe: "Beine").haupt == [.waden])
        #expect(MuskelRechnung.muskeln(uebung: "Etwas Neues", gruppe: "Arme").haupt == [.bizeps, .trizeps])
        #expect(MuskelRechnung.muskeln(uebung: "Dehnen", gruppe: "Beweglichkeit").haupt.isEmpty)

        let einheiten = [
            einheit("2026-10-28", "Bankdrücken", saetze: 8),   // 24 Tage her → Schnitt 8/4 = 2
            einheit("2026-11-16", "Bankdrücken", saetze: 5),   // 5 Tage her → Woche, bereit
            einheit("2026-11-20", "Latziehen", saetze: 5),     // gestern 06:30 → Lat erholt sich
            einheit("2026-11-21", "Kniebeugen", saetze: 4),    // heute 06:30 → Oberschenkel vorn + Po frisch
            einheit("2026-11-22", "Crunches", saetze: 3),      // Zukunft zählt nicht
        ]
        let liste = MuskelRechnung.staende(einheiten: einheiten, gruppeVon: [:], jetzt: Self.zeit(21, 12, 0), kalender: Self.berlin)
        #expect(liste.count == Muskel.allCases.count)
        func s(_ m: Muskel) throws -> MuskelStand { try #require(liste.first { $0.muskel == m }) }
        #expect(try s(.brust).zustand == .bereit && s(.brust).saetzeWoche == 5 && s(.brust).schnittWoche == 2)
        #expect(try s(.lat).zustand == .erholtSich && s(.lat).saetzeWoche == 5 && s(.lat).schnittWoche == 0)
        #expect(try s(.quadrizeps).zustand == .frisch && s(.gesaess).zustand == .frisch && s(.quadrizeps).saetzeWoche == 4)
        // Nur mitgearbeitet (Beinbeuger bei Kniebeugen heute): einen Tag in Erholung, ohne eigene Sätze.
        #expect(try s(.beinbeuger).zustand == .erholtSich && s(.beinbeuger).saetzeWoche == 0 && s(.beinbeuger).zuletzt == nil)
        // Bizeps hat gestern beim Latziehen mitgearbeitet: nach über 24 Stunden wieder bereit.
        #expect(try s(.bizeps).zustand == .bereit)
        // Nie trainiert gilt als bereit.
        #expect(try s(.bauch).zustand == .bereit && s(.bauch).zuletzt == nil && s(.waden).zustand == .bereit)
        // Ohne ältere Einheiten gibt es keinen Schnitt zum Vergleichen.
        let jung = MuskelRechnung.staende(einheiten: Array(einheiten[2...3]), gruppeVon: [:], jetzt: Self.zeit(21, 12, 0),
                                          kalender: Self.berlin)
        #expect(jung.allSatisfy { $0.schnittWoche == nil })

        // Muskelkater-Tag: vorgestern früh Beine → heute Mittag (53 h) noch in Erholung, nach 72 h bereit.
        let beine = [einheit("2026-11-19", "Beinstrecker", saetze: 4)]
        func quad(_ jetzt: Date) -> MuskelStand.Zustand? {
            MuskelRechnung.staende(einheiten: beine, gruppeVon: [:], jetzt: jetzt, kalender: Self.berlin)
                .first { $0.muskel == .quadrizeps }?.zustand
        }
        #expect(quad(Self.zeit(21, 12, 0)) == .erholtSich && quad(Self.zeit(22, 7, 0)) == .bereit)

        // Regelmäßigkeit: vier Wochen, Hauptmuskel voll, mitgearbeitet halb, je Woche seit der ersten Einheit.
        let regeln = MuskelRechnung.regelmaessigkeit(einheiten: einheiten, gruppeVon: [:], jetzt: Self.zeit(21, 12, 0),
                                                     kalender: Self.berlin)
        func r(_ m: Muskel) throws -> MuskelRegel { try #require(regeln.first { $0.muskel == m }) }
        // Brust: 13 Sätze in 4 Wochen = 3,25 je Woche, in 2 von 4 Wochen → kommt zu kurz.
        #expect(try r(.brust).stufe == .wenig && r(.brust).saetzeJeWoche == 3.25 && r(.brust).wochenDran == 2 && r(.brust).wochen == 4)
        // Trizeps hat nur mitgearbeitet (halbe Sätze), Bauch und Waden kamen gar nicht dran.
        #expect(try r(.trizeps).saetzeJeWoche == 1.625 && r(.trizeps).wochenDran == 0 && r(.trizeps).stufe == .wenig)
        #expect(try r(.bauch).stufe == .garNicht && r(.waden).stufe == .garNicht && r(.bauch).zuletzt == nil)
        // Jede Woche 6 Sätze Bankdrücken → regelmäßig. Eine einzelne Woche zählt als eine Woche, nicht als vier.
        let jedeWoche = ["2026-10-30", "2026-11-06", "2026-11-13", "2026-11-20"].map { einheit($0, "Bankdrücken", saetze: 6) }
        let gut = MuskelRechnung.regelmaessigkeit(einheiten: jedeWoche, gruppeVon: [:], jetzt: Self.zeit(21, 12, 0), kalender: Self.berlin)
        #expect(gut.first { $0.muskel == .brust }?.stufe == .regelmaessig && gut.first { $0.muskel == .brust }?.wochenDran == 4)
        let neu = MuskelRechnung.regelmaessigkeit(einheiten: [einheit("2026-11-20", "Bankdrücken", saetze: 6)], gruppeVon: [:],
                                                  jetzt: Self.zeit(21, 12, 0), kalender: Self.berlin)
        #expect(neu.first { $0.muskel == .brust }?.stufe == .regelmaessig && neu.first { $0.muskel == .brust }?.wochen == 1)
    }
}
