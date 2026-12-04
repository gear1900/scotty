import Foundation
import Testing
@testable import Scotty

/// Apple Health (Vertrag 1.1): Datei, Schlaf-Zuordnung, Zusammenfassen, Schreibtakt, Anzeige-Logik.
@MainActor
@Suite("Apple Health (Gesundheit)")
struct GesundheitTests {
    static var berlin: Calendar {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return k
    }

    /// Zeitpunkt in Berlin.
    static func zeit(_ tag: Int, _ h: Int, _ m: Int, monat: Int = 11) -> Date {
        berlin.date(from: DateComponents(year: 2026, month: monat, day: tag, hour: h, minute: m))!
    }

    // MARK: Vertrag

    @Test("Vertragsbeispiel wird gelesen; geschriebene Datei hat genau dessen Schlüssel, auch bei null")
    func vertrag() throws {
        let d = try JSONDecoder().decode(GesundheitsDatei.self, from: Data(VertragsBeispiele.gesundheit.utf8))
        #expect(d.vertrag == 1 && d.tage.count == 1)
        let t = try #require(d.tage.first)
        #expect(t.datum == "2026-11-18" && t.schritte == 8421 && t.aktiveKcal == 512 && t.streckeKm == 6.1)
        #expect(t.schlafMin == 412 && t.ruhepuls == 54 && t.hrvMs == 62 && t.gewichtKg == nil && t.koerperfettProzent == nil)
        #expect(t.schlafVon == VertragsZeit.datum("2026-11-17T23:40:00+01:00"))

        let geschrieben = try JSONSerialization.jsonObject(with: JSONFormat.kodierer(.vertrag).encode(
            GesundheitsDatei(erzeugt: Testzeit.jetzt, tage: [GesundheitsTag(datum: "2026-11-18")]))) as? [String: Any]
        let beispiel = try JSONSerialization.jsonObject(with: Data(VertragsBeispiele.gesundheit.utf8)) as? [String: Any]
        let a = try #require(geschrieben), b = try #require(beispiel)
        #expect(Set(a.keys) == Set(b.keys))
        let tagA = try #require((a["tage"] as? [[String: Any]])?.first)
        let tagB = try #require((b["tage"] as? [[String: Any]])?.first)
        #expect(Set(tagA.keys) == Set(tagB.keys))
        #expect(tagA["schritte"] is NSNull && tagA["schlaf_von"] is NSNull)
        #expect((a["erzeugt"] as? String)?.wholeMatch(of: PrueferTests.zeitMuster) != nil)
    }

    // MARK: Schlaf

    @Test("Schlaf über Mitternacht gehört zum Aufwachtag; kurzes Wachliegen bleibt eine Nacht")
    func schlafAufwachtag() {
        let proben = [
            SchlafProbe(von: Self.zeit(17, 23, 40), bis: Self.zeit(18, 2, 30), art: .schlaf),
            SchlafProbe(von: Self.zeit(18, 2, 30), bis: Self.zeit(18, 3, 0), art: .wach),
            SchlafProbe(von: Self.zeit(18, 3, 0), bis: Self.zeit(18, 6, 5), art: .schlaf),
        ]
        let t = GesundheitsRechnung.schlafNachTag(proben, kalender: Self.berlin)
        #expect(t.keys.sorted() == ["2026-11-18"])
        #expect(t["2026-11-18"]?.minuten == 170 + 185)
        #expect(t["2026-11-18"]?.von == Self.zeit(17, 23, 40) && t["2026-11-18"]?.bis == Self.zeit(18, 6, 5))
    }

    @Test("Uhr und iPhone messen gleichzeitig: nichts doppelt; Nickerchen zählt mit, Hauptschlaf bleibt die Nacht")
    func schlafDoppeltUndNickerchen() {
        let proben = [
            SchlafProbe(von: Self.zeit(17, 23, 0), bis: Self.zeit(18, 6, 0), art: .schlaf),     // Uhr
            SchlafProbe(von: Self.zeit(17, 23, 30), bis: Self.zeit(18, 6, 30), art: .schlaf),   // iPhone
            SchlafProbe(von: Self.zeit(18, 14, 0), bis: Self.zeit(18, 14, 30), art: .schlaf),   // Nickerchen
            SchlafProbe(von: Self.zeit(18, 23, 15), bis: Self.zeit(19, 7, 0), art: .schlaf),    // nächste Nacht
        ]
        let t = GesundheitsRechnung.schlafNachTag(proben, kalender: Self.berlin)
        #expect(t["2026-11-18"]?.minuten == 450 + 30)
        #expect(t["2026-11-18"]?.von == Self.zeit(17, 23, 0) && t["2026-11-18"]?.bis == Self.zeit(18, 6, 30))
        #expect(t["2026-11-19"]?.minuten == 465)
    }

    @Test("Nur „im Bett“ (ältere Quellen) zählt, wenn es für den Tag keinen Schlaf gibt; Wach zählt nie")
    func schlafImBett() {
        let proben = [
            SchlafProbe(von: Self.zeit(16, 23, 0), bis: Self.zeit(17, 7, 0), art: .imBett),
            SchlafProbe(von: Self.zeit(17, 22, 30), bis: Self.zeit(18, 7, 0), art: .imBett),
            SchlafProbe(von: Self.zeit(17, 23, 0), bis: Self.zeit(18, 6, 0), art: .schlaf),
            SchlafProbe(von: Self.zeit(18, 23, 0), bis: Self.zeit(19, 6, 0), art: .wach),
        ]
        let t = GesundheitsRechnung.schlafNachTag(proben, kalender: Self.berlin)
        #expect(t["2026-11-17"]?.minuten == 480)
        #expect(t["2026-11-18"]?.minuten == 420)
        #expect(t["2026-11-19"] == nil)
    }

    // MARK: Zusammenfassen

    @Test("30 Tage bis heute, älteste zuerst; Gewicht letzte Messung des Tages, Körperfett in Prozent, Strecke in km")
    func tage() {
        var r = GesundheitsRohdaten()
        r.schritte = ["2026-11-18": 8421.4, "2026-10-19": 999]   // 10-19 liegt vor dem Zeitraum
        r.aktiveKcal = ["2026-11-18": 511.6]
        r.streckeMeter = ["2026-11-18": 6104]
        r.ruhepuls = ["2026-11-18": 53.6]
        r.hrvMs = ["2026-11-18": 61.96]
        r.gewichtKg = [Messwert(zeit: Self.zeit(18, 7, 0), wert: 77.4), Messwert(zeit: Self.zeit(18, 21, 0), wert: 77.9),
                       Messwert(zeit: Self.zeit(17, 7, 0), wert: 77.2)]
        r.koerperfettAnteil = [Messwert(zeit: Self.zeit(18, 7, 0), wert: 0.1634)]
        let t = GesundheitsRechnung.tage(aus: r, jetzt: Self.zeit(18, 22, 40), kalender: Self.berlin)
        #expect(t.count == 30)
        #expect(t.first?.datum == "2026-10-20" && t.last?.datum == "2026-11-18")
        let h = t.last!
        #expect(h.schritte == 8421 && h.aktiveKcal == 512 && h.streckeKm == 6.1 && h.ruhepuls == 54 && h.hrvMs == 62)
        #expect(h.gewichtKg == 77.9 && h.koerperfettProzent == 16.3)
        #expect(t[t.count - 2].gewichtKg == 77.2 && t[t.count - 2].schritte == nil)
        #expect(t.first?.istLeer == true)
    }

    @Test("Schreibtakt: höchstens alle 15 Minuten, erzwingen geht immer")
    func takt() {
        let t0 = Self.zeit(18, 12, 0)
        #expect(GesundheitsRechnung.sollSchreiben(zuletzt: nil, jetzt: t0))
        #expect(!GesundheitsRechnung.sollSchreiben(zuletzt: t0, jetzt: t0.addingTimeInterval(14 * 60)))
        #expect(GesundheitsRechnung.sollSchreiben(zuletzt: t0, jetzt: t0.addingTimeInterval(15 * 60)))
        #expect(GesundheitsRechnung.sollSchreiben(zuletzt: t0, jetzt: t0.addingTimeInterval(60), erzwingen: true))
        // Uhr zurückgestellt: nicht hängen bleiben
        #expect(GesundheitsRechnung.sollSchreiben(zuletzt: t0, jetzt: t0.addingTimeInterval(-3600)))
    }

    @Test("Heute: Werte aus stand.json, wenn vorhanden, sonst aus Health; Ziel aus den geltenden Zielen")
    func heutigeWerte() {
        let jetzt = Testzeit.jetzt
        let heute = VertragsZeit.tagText(jetzt)
        let health = [GesundheitsTag(datum: heute, schritte: 5000, schlafMin: 400, schlafVon: jetzt.addingTimeInterval(-60_000),
                                     schlafBis: jetzt.addingTimeInterval(-36_000), ruhepuls: 55)]
        let ohne = GesundheitsRechnung.heutigeWerte(stand: nil, gesundheit: health, ziele: TagesZiele(), jetzt: jetzt)
        #expect(ohne.schritte == 5000 && ohne.schlafMin == 400 && ohne.ruhepuls == 55 && ohne.schritteZiel == 8000 && !ohne.ausStand)

        var s = Stand(ziele: Ziele(schritte: 10_000), heute: Heute(datum: heute, schritte: 6200, ruhepuls: 52))
        let mit = GesundheitsRechnung.heutigeWerte(stand: s, gesundheit: health, ziele: TagesZiele(schritte: 10_000), jetzt: jetzt)
        #expect(mit.schritte == 6200 && mit.ruhepuls == 52 && mit.schlafMin == 400 && mit.schritteZiel == 10_000 && mit.ausStand)

        s.heute?.datum = "2000-01-01"   // Stand von einem anderen Tag zählt nicht
        #expect(GesundheitsRechnung.heutigeWerte(stand: s, gesundheit: health, ziele: TagesZiele(), jetzt: jetzt).schritte == 5000)
        #expect(GesundheitsRechnung.heutigeWerte(stand: nil, gesundheit: [], ziele: TagesZiele(), jetzt: jetzt).istLeer)
    }

    @Test("Schritte: eine Regel – Health vor Band, Band füllt nur Lücken; Schrittziel 8000 an einer Stelle (B3)")
    func schritteRegel() {
        #expect(GesundheitsRechnung.schritte(health: 3231, band: 10_181) == 3231)
        #expect(GesundheitsRechnung.schritte(health: nil, band: 10_181) == 10_181)
        #expect(GesundheitsRechnung.schritte(health: nil, band: nil) == nil)
        var band = BandTag(datum: "2026-11-30")
        band.schritte = 10_181
        var w = HeutigeBewegung()
        #expect(GesundheitsRechnung.heutigeSchritte(w, band: band) == 10_181)
        w.schritte = 3231
        #expect(GesundheitsRechnung.heutigeSchritte(w, band: band) == 3231)
        #expect(GesundheitsRechnung.heutigeSchritte(HeutigeBewegung(), band: nil) == nil)
        // Tagesstand: dieselbe Regel je Tag.
        let r = TagRechner(kalender: Testzeit.kalender, gesundheit: [GesundheitsTag(datum: "2026-11-29", schritte: 3231)],
                           band: [band, { var b = BandTag(datum: "2026-11-29"); b.schritte = 10_181; return b }()])
        #expect(r.gesundheit("2026-11-29").schritte == 3231 && r.gesundheit("2026-11-30").schritte == 10_181)
        // Schrittziel
        #expect(ZielRechnung.schritteStandard == 8000 && HeutigeBewegung().schritteZiel == 8000)
        var z = TagesZiele()
        #expect(z.schritteZiel == 8000)
        z.schritte = 12_000
        #expect(z.schritteZiel == 12_000)
    }

    @Test("F38: „Bewegung & Schlaf“ nimmt das Schrittziel aus den geltenden Zielen, nicht aus stand.json")
    func schrittzielEineQuelle() {
        let eigene = TagesZiele(schritte: 12_000, herkunft: .profil)
        // Heute/Körper/Verlauf: geltende Ziele (12.000) – „Bewegung“ dasselbe, ohne Stand …
        #expect(eigene.schritteZiel == 12_000)
        #expect(GesundheitsRechnung.heutigeWerte(stand: nil, gesundheit: [], ziele: eigene, jetzt: Testzeit.jetzt).schritteZiel == 12_000)
        // … und mit einem Stand, der noch das alte Ziel trägt (vor der nächsten Rechnung nach dem Ändern).
        let alt = Stand(ziele: Ziele(schritte: 10_000))
        #expect(GesundheitsRechnung.heutigeWerte(stand: alt, gesundheit: [], ziele: eigene, jetzt: Testzeit.jetzt).schritteZiel == 12_000)
        // Ohne eigenes Ziel der Standard, auch wenn der Stand etwas anderes sagt.
        #expect(GesundheitsRechnung.heutigeWerte(stand: alt, gesundheit: [], ziele: TagesZiele(), jetzt: Testzeit.jetzt).schritteZiel == 8000)
    }

    @Test("Schritte je Tag: Stand hat Vorrang, Health füllt Lücken; Texte")
    func schritteUndTexte() {
        let s = Stand(tage: [TagesWerte(datum: "2026-11-17", schritte: 9000), TagesWerte(datum: "2026-11-16")])
        let g = [GesundheitsTag(datum: "2026-11-17", schritte: 8000), GesundheitsTag(datum: "2026-11-18", schritte: 3000)]
        let t = GesundheitsRechnung.schritteJeTag(stand: s, gesundheit: g)
        #expect(t.map(\.datum) == ["2026-11-17", "2026-11-18"])
        #expect(t.map(\.schritte) == [9000, 3000])
        #expect(UebersichtRechnung.dauerText(minuten: 412) == "6 h 52 min")
        #expect(UebersichtRechnung.dauerText(minuten: 480) == "8 h")
        #expect(UebersichtRechnung.dauerText(minuten: 45) == "45 min")
        #expect(UebersichtRechnung.schritteText(6240, ziel: 8000) == "noch 1.760 Schritte bis zum Ziel")
        #expect(UebersichtRechnung.schritteText(9000, ziel: 8000) == "Ziel erreicht")
    }

    @Test("Stand 1.1: neue optionale Felder werden gelesen, fehlen sie, bleibt alles wie bisher")
    func standFelder() throws {
        let json = #"""
        {"vertrag": 1, "ziele": {"kcal": 2300, "schritte": 8000},
         "heute": {"datum": "2026-11-18", "schritte": 8421, "aktive_kcal": 512, "schlaf_min": 412, "ruhepuls": 54},
         "tage": [{"datum": "2026-11-18", "schritte": 8421, "schlaf_min": null}]}
        """#
        let s = try JSONDecoder().decode(Stand.self, from: Data(json.utf8))
        #expect(s.ziele.schritte == 8000 && s.heute?.schritte == 8421 && s.heute?.aktiveKcal == 512)
        #expect(s.heute?.schlafMin == 412 && s.heute?.ruhepuls == 54)
        #expect(s.tage.first?.schritte == 8421 && s.tage.first?.schlafMin == nil)
        let alt = try JSONDecoder().decode(Stand.self, from: Data(VertragsBeispiele.stand.utf8))
        #expect(alt.ziele.schritte == nil && alt.heute?.schritte == nil && alt.tage.first?.schritte == nil)
    }

    // MARK: Ablauf

    @Test("Ohne Verbindung wird nichts gelesen und nichts geschrieben – auch nicht beim Start", .timeLimit(.minutes(1)))
    func ohneVerbindung() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.health.\(UUID().uuidString)"))
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d),
                          gesundheitsQuelle: BeispielGesundheit(gefragt: false))
        await k.hochfahren()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(k.gesundheit.zustand == .nichtVerbunden)
        _ = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.essen), artErsatz: .essen)
        await k.gesundheit.aktualisieren(ort: k.ort)
        #expect(!Dateien.existiert(k.ort.gesundheitDatei))
        #expect(k.gesundheit.tage.isEmpty)
    }

    @Test("Verbinden schreibt gesundheit.json in den Ablageort; danach höchstens alle 15 min", .timeLimit(.minutes(1)))
    func verbindenUndTakt() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.health.\(UUID().uuidString)"))
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d),
                          gesundheitsQuelle: BeispielGesundheit(gefragt: false))
        await k.hochfahren()
        await k.gesundheitVerbinden()
        #expect(k.gesundheit.zustand == .verbunden && k.einstellungen.gesundheitGefragt)
        let datei = k.ort.gesundheitDatei
        #expect(datei.path.hasSuffix("Ablage/Documents/Gesundheit/gesundheit.json"))
        let erste = try JSONDecoder().decode(GesundheitsDatei.self, from: Data(contentsOf: datei))
        #expect(erste.tage.count == 30 && erste.tage.last?.datum == VertragsZeit.tagText(Zeitgeber.jetzt))
        #expect(erste.tage.last?.schritte != nil)
        let geschrieben = try #require(k.gesundheit.geschriebenUm)

        await k.gesundheit.aktualisieren(ort: k.ort, jetzt: geschrieben.addingTimeInterval(5 * 60))
        #expect(k.gesundheit.geschriebenUm == geschrieben)
        await k.gesundheit.aktualisieren(ort: k.ort, jetzt: geschrieben.addingTimeInterval(16 * 60))
        #expect(k.gesundheit.geschriebenUm == geschrieben.addingTimeInterval(16 * 60))

        // Neustart: Zustand bleibt verbunden (gemerkt), ohne erneut zu fragen.
        let k2 = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d),
                           gesundheitsQuelle: BeispielGesundheit(gefragt: false))
        #expect(k2.gesundheit.zustand == .verbunden)
    }
}
