import Foundation
import Testing
@testable import Scotty

/// Spur A: Andere Uhr über Apple Health statt Band – Pulsquelle, Dopplungsregel für Workouts, Schlaf-Ersatz.
@MainActor
@Suite("Andere Uhr über Apple Health")
struct UhrTests {
    static let kalender = GeraeteZentraleTests.kalender

    static func zeit(_ tag: Int, _ h: Int, _ m: Int = 0, _ s: Int = 0) -> Date {
        kalender.date(from: DateComponents(year: 2026, month: 11, day: tag, hour: h, minute: m, second: s))!
    }

    static func lauf(_ von: Date, min: Double = 40, kennung: String = "com.huami.watch", kcal: Double? = 400) -> UhrTraining {
        UhrTraining(von: von, bis: von.addingTimeInterval(min * 60), art: "Laufen", quelle: "Zepp", quelleKennung: kennung,
                    kcal: kcal)
    }

    // MARK: Pulsquelle

    @Test("Pulsquelle: Band mit Werten geht vor, sonst Health (auch bei gekoppeltem Band), ohne beides nichts")
    func pulsHerkunft() {
        #expect(UhrRechnung.herkunft(bandHatWerte: true, healthVerbunden: true) == .band)
        #expect(UhrRechnung.herkunft(bandHatWerte: true, healthVerbunden: false) == .band)
        #expect(UhrRechnung.herkunft(bandHatWerte: false, healthVerbunden: true) == .health)
        #expect(UhrRechnung.herkunft(bandHatWerte: false, healthVerbunden: false) == nil)
    }

    @Test("Kurve aus Pulsproben: dichte Proben werden verbunden, Lücken über 150 s bleiben Lücken")
    func kurveAusProben() throws {
        let von = Self.zeit(26, 18)
        let proben = [Messwert(zeit: von.addingTimeInterval(10), wert: 100),
                      Messwert(zeit: von.addingTimeInterval(20), wert: 120),   // 10 s Abstand: verbunden
                      Messwert(zeit: von.addingTimeInterval(400), wert: 90)]   // 380 s Abstand: Lücke
        let k = try #require(UhrRechnung.kurve(proben, von: von, bis: von.addingTimeInterval(600)))
        #expect(k.sekundenJeWert == 1 && k.werte.count == 600)
        #expect(k.werte[10] == 100 && k.werte[15] == 110 && k.werte[20] == 120)
        #expect(k.werte[100] == 0 && k.werte[400] == 90 && k.werte[401] == 0)
        #expect(UhrRechnung.kurve([], von: von, bis: von.addingTimeInterval(60)) == nil)
        // Weniger als 30 gemessene Sekunden: kein Verlauf (wie beim Band).
        #expect(UhrRechnung.verlauf(proben, von: von, bis: von.addingTimeInterval(600)) == nil)
    }

    @Test("Puls je Runde aus Health-Proben (Uhr misst alle 5 s), gleiche Rechnung wie beim Band")
    func rundenAusHealth() throws {
        let beginn = Self.zeit(26, 18)
        // Zwei Sätze: Puls steigt bis zum Abhaken (18:02, 18:06) und fällt in der Pause.
        let proben = stride(from: 0.0, to: 9 * 60, by: 5).map { t -> Messwert in
            let imSatz = (60.0..<120).contains(t) || (300.0..<360).contains(t)
            return Messwert(zeit: beginn.addingTimeInterval(t), wert: imSatz ? 100 + (t.truncatingRemainder(dividingBy: 60)) : 95)
        }
        var t = TrainingsAngabe(uebung: "Latziehen", uebungQuelle: .nutzer,
                                saetze: [Satz(gewichtKg: 40, wiederholungen: 10), Satz(gewichtKg: 40, wiederholungen: 10)])
        t.saetze[0].um = beginn.addingTimeInterval(120)
        t.saetze[1].um = beginn.addingTimeInterval(360)
        let runden = UhrRechnung.pulsRunden(t, beginn: beginn, proben: proben)
        #expect(runden.count == 2)
        let erste = try #require(runden[0])
        #expect(erste.spitze > erste.start)
        #expect(runden[1]?.pauseSek != nil)
        // Ohne Uhrzeit an den Sätzen: nichts.
        let ohne = TrainingsAngabe(uebung: "Latziehen", uebungQuelle: .nutzer, saetze: [Satz(gewichtKg: 40, wiederholungen: 10)])
        #expect(UhrRechnung.pulsRunden(ohne, beginn: beginn, proben: proben).isEmpty)
    }

    @Test("Kern: ohne Band kommt der Pulsverlauf aus Health, ohne Health-Verbindung nicht", .timeLimit(.minutes(1)))
    func kernPulsOhneBand() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.uhr.\(UUID().uuidString)"))
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d),
                           gesundheitsQuelle: BeispielGesundheit(gefragt: false, mitUhr: true))
        let von = Zeitgeber.jetzt.addingTimeInterval(-3600), bis = von.addingTimeInterval(600)
        #expect(!k.band.gekoppelt)
        #expect(await k.pulsVerlauf(von: von, bis: bis) == nil)
        await k.gesundheitVerbinden()
        let werte = try #require(await k.pulsVerlauf(von: von, bis: bis))
        #expect(werte.count == 600 && werte.filter { $0 > 0 }.count > 500)
        // Schlaf: ohne Band die Nächte aus Health, mit Phasen und Nachtpuls.
        #expect(k.schlafAusHealth)
        let n = try #require(k.letzteNacht)
        #expect(n.schlafMin != nil && (n.tiefMin ?? 0) > 0 && n.pulsNacht != nil)
        #expect((k.nachtPulsKurve(n.datum)?.count ?? 0) > 2)
        #expect(k.uhrStatus()?.hasPrefix("Puls zuletzt") == true)
    }

    // MARK: Dopplung

    @Test("Workouts: Quelle Scotty (auch Watch-App) fällt weg, ebenso ein Scotty-Training ±15 min; 16 min daneben bleibt")
    func dopplungsRegel() {
        let w1 = Self.lauf(Self.zeit(26, 7))                                                   // 7:00–7:40
        let w2 = Self.lauf(Self.zeit(26, 12), kennung: "de.jopfattheicher.scotty.watchkitapp")  // von Scotty
        let w3 = Self.lauf(Self.zeit(26, 18))                                                   // 18:00–18:40
        let w4 = Self.lauf(Self.zeit(27, 18))                                                   // 18:00–18:40
        let scotty = [Self.zeit(26, 18, 50),   // 10 min nach Ende von w3 → dasselbe Training
                      Self.zeit(27, 17, 44)]   // 16 min vor Beginn von w4 → anderes Training
        let fremde = UhrRechnung.fremde([w4, w3, w2, w1], trainingsZeiten: scotty)
        #expect(fremde == [w1, w4])
        #expect(UhrRechnung.istVonScotty(w2) && !UhrRechnung.istVonScotty(w1))
        // Grenze genau 15 min vor Beginn: noch dasselbe Training.
        #expect(UhrRechnung.fremde([w1], trainingsZeiten: [Self.zeit(26, 6, 45)]).isEmpty)
    }

    @Test("Stand: fremde Workouts werden Einheit bzw. Übung ohne Sätze mit Quelle und zählen als Trainingstag")
    func standMitWorkouts() throws {
        let t = TrainingsAngabe(uebung: "Latziehen", uebungQuelle: .nutzer, saetze: [Satz(gewichtKg: 40, wiederholungen: 10)])
        let kraft = GeraeteZentraleTests.eintrag("t1", Self.zeit(25, 18), .training, training: t)
        var e = ZentraleEingabe(eintraege: [kraft])
        e.uhrTrainings = [Self.lauf(Self.zeit(25, 7)),                     // am Krafttag, morgens → dazu
                          Self.lauf(Self.zeit(25, 17, 50)),                // während des Krafttrainings → doppelt
                          Self.lauf(Self.zeit(26, 19, 5), min: 30),        // eigener Tag
                          Self.lauf(Self.zeit(24, 9), kennung: "de.jopfattheicher.scotty")]
        let s = GeraeteZentraleTests.rechne(e, Self.zeit(27, 12))
        #expect(s.training.einheiten.map(\.datum) == ["2026-11-25", "2026-11-26"])
        let krafttag = try #require(s.training.einheiten.first)
        #expect(krafttag.uebungen.map(\.uebung) == ["Latziehen", "Laufen"])
        #expect(krafttag.uebungen[1].saetze.isEmpty && krafttag.uebungen[1].dauerMin == 40
                && krafttag.uebungen[1].uhrzeit == "07:00" && krafttag.uebungen[1].quelle == "Zepp")
        #expect(krafttag.uebungen[0].quelle == nil)
        let lauftag = try #require(s.training.einheiten.last)
        #expect(lauftag.titel == "Laufen" && lauftag.uebungen.first?.dauerMin == 30 && lauftag.uebungen.first?.uhrzeit == "19:05")
        #expect(s.tage.first { $0.datum == "2026-11-26" }?.trainiert == true)
        #expect(s.tage.first { $0.datum == "2026-11-24" }?.trainiert == false)
        // `quelle` steht nur bei Workouts in der Datei.
        let json = try #require(String(data: try JSONEncoder().encode(krafttag), encoding: .utf8))
        #expect(json.components(separatedBy: "\"quelle\"").count == 2)
    }

    @Test("Zwei Läufe am selben Tag bleiben zwei Blöcke")
    func zweiLaeufe() {
        let e = UhrRechnung.einheiten([], mit: [Self.lauf(Self.zeit(26, 7)), Self.lauf(Self.zeit(26, 19))], ab: "2026-11-01",
                                      tag: { VertragsZeit.tagText($0, zone: Self.kalender.timeZone) }, uhrzeit: { _ in "07:00" })
        #expect(e.count == 1 && e.first?.uebungen.map(\.uebung) == ["Laufen", "Laufen (2)"])
    }

    @Test("Kalorien: aktive Energie und Workouts nie addiert – es gilt der größere Wert; Scotty-Workouts zählen nicht")
    func kalorien() {
        #expect(GesundheitsRechnung.aktiveKcal(500, workouts: 400) == 500)
        #expect(GesundheitsRechnung.aktiveKcal(120, workouts: 400) == 400)
        #expect(GesundheitsRechnung.aktiveKcal(nil, workouts: 400) == 400)
        #expect(GesundheitsRechnung.aktiveKcal(nil, workouts: nil) == nil)
        let k = UhrRechnung.kcalJeTag([Self.lauf(Self.zeit(26, 7)), Self.lauf(Self.zeit(26, 18), kcal: 300),
                                       Self.lauf(Self.zeit(26, 12), kennung: "de.jopfattheicher.scotty", kcal: 999)],
                                      kalender: Self.kalender)
        #expect(k == ["2026-11-26": 700])
        var roh = GesundheitsRohdaten()
        roh.aktiveKcal = ["2026-11-26": 150]
        roh.workouts = [Self.lauf(Self.zeit(26, 7))]
        let tage = GesundheitsRechnung.tage(aus: roh, jetzt: Self.zeit(26, 20), anzahl: 1, kalender: Self.kalender)
        #expect(tage.first?.aktiveKcal == 400)
    }

    // MARK: Schlaf-Ersatz

    @Test("Schlaf-Ersatz: Nacht aus Health mit Phasen, HRV und Nachtpuls in der Form des Bandes")
    func schlafErsatz() throws {
        var roh = GesundheitsRohdaten()
        roh.schlaf = [
            SchlafProbe(von: Self.zeit(25, 23, 0), bis: Self.zeit(26, 1, 0), art: .schlaf, phase: .leicht),
            SchlafProbe(von: Self.zeit(26, 1, 0), bis: Self.zeit(26, 2, 0), art: .schlaf, phase: .tief),
            SchlafProbe(von: Self.zeit(26, 2, 0), bis: Self.zeit(26, 2, 20), art: .wach, phase: .wach),
            SchlafProbe(von: Self.zeit(26, 2, 20), bis: Self.zeit(26, 3, 20), art: .schlaf, phase: .rem),
            SchlafProbe(von: Self.zeit(26, 3, 20), bis: Self.zeit(26, 6, 30), art: .schlaf, phase: .leicht),
            // iPhone misst zugleich ohne Phasen: zählt nicht doppelt.
            SchlafProbe(von: Self.zeit(26, 1, 0), bis: Self.zeit(26, 2, 0), art: .schlaf),
        ]
        roh.hrvMs = ["2026-11-26": 48.4]
        roh.puls5Min = [Messwert(zeit: Self.zeit(25, 22), wert: 80),   // vor dem Einschlafen: zählt nicht
                        Messwert(zeit: Self.zeit(26, 1), wert: 50),
                        Messwert(zeit: Self.zeit(26, 3), wert: 54),
                        Messwert(zeit: Self.zeit(26, 5), wert: 52)]
        let naechte = UhrRechnung.naechte(roh, kalender: Self.kalender)
        let n = try #require(naechte.first)
        #expect(naechte.count == 1 && n.datum == "2026-11-26")
        #expect(n.schlafMin == 120 + 60 + 60 + 190 && n.schlafVon == Self.zeit(25, 23) && n.schlafBis == Self.zeit(26, 6, 30))
        #expect(n.tiefMin == 60 && n.remMin == 60 && n.leichtMin == 310 && n.wachMin == 20)
        #expect(n.hrvMs == 48 && n.pulsNacht == 52 && n.erholung == nil)
        #expect(UhrRechnung.nachtPuls(roh, naechte: naechte)["2026-11-26"]?.map(\.puls) == [50, 54, 52])

        // Quelle ohne Phasen: Dauer ja, Phasen leer (kein leerer Balken).
        var ohne = GesundheitsRohdaten()
        ohne.schlaf = [SchlafProbe(von: Self.zeit(25, 23), bis: Self.zeit(26, 6), art: .schlaf)]
        let o = try #require(UhrRechnung.naechte(ohne, kalender: Self.kalender).first)
        #expect(o.schlafMin == 420 && o.tiefMin == nil && o.pulsNacht == nil)
    }

    @Test("Schlafseite und Erholung: mit gekoppeltem Band die Nächte des Bandes, sonst die aus Health")
    func schlafQuelle() {
        var b = BandTag(datum: "2026-11-26"); b.schlafMin = 400
        var h = BandTag(datum: "2026-11-26"); h.schlafMin = 380
        #expect(UhrRechnung.schlafTage(band: [b], bandGekoppelt: true, health: [h]) == [b])
        #expect(UhrRechnung.schlafTage(band: [], bandGekoppelt: false, health: [h]) == [h])
        #expect(UhrRechnung.schlafTage(band: [b], bandGekoppelt: false, health: []) == [])
    }

    @Test("Anzeige in der Geräte-Liste: was zuletzt aus Health ankam")
    func status() {
        var n = BandTag(datum: "2026-11-26"); n.schlafMin = 420
        let jetzt = Self.zeit(26, 22)   // Donnerstag
        let w = [Self.lauf(Self.zeit(23, 7)), Self.lauf(Self.zeit(25, 7)), Self.lauf(Self.zeit(22, 7)),   // So 22. = Vorwoche
                 Self.lauf(Self.zeit(24, 7), kennung: "de.jopfattheicher.scotty")]
        #expect(UhrRechnung.status(pulsZuletzt: Self.zeit(26, 21, 40), naechte: [n], workouts: w, jetzt: jetzt, kalender: Self.kalender)
                == "Puls zuletzt 21:40 · Schlaf letzte Nacht · 2 Workouts diese Woche")
        #expect(UhrRechnung.status(pulsZuletzt: Self.zeit(25, 8, 5), naechte: [], workouts: [], jetzt: jetzt, kalender: Self.kalender)
                == "Puls zuletzt gestern 08:05")
        #expect(UhrRechnung.status(pulsZuletzt: nil, naechte: [], workouts: [], jetzt: jetzt, kalender: Self.kalender) == nil)
    }

    @Test("Workouts: kurzes automatisches Gehen (unter 20 min) zählt nicht, langes Gehen und anderes schon")
    func kurzesGehen() {
        func art(_ a: String, min: Double) -> UhrTraining {
            var w = Self.lauf(Self.zeit(26, 12), min: min); w.art = a; return w
        }
        #expect(UhrRechnung.fremde([art("Gehen", min: 19)], trainingsZeiten: []).isEmpty)
        #expect(UhrRechnung.fremde([art("Gehen", min: 20)], trainingsZeiten: []).count == 1)
        #expect(UhrRechnung.fremde([art("Laufen", min: 10)], trainingsZeiten: []).count == 1)
    }

    @Test("Neue Freigaben: verbunden, aber nie nach Puls und Workouts gefragt – bis die Erlaubnis kommt", .timeLimit(.minutes(1)))
    func neueFreigaben() async throws {
        let d = try #require(UserDefaults(suiteName: "scotty.freigaben.\(UUID().uuidString)"))
        let e = Einstellungen(speicher: d)
        e.gesundheitGefragt = true
        let quelle = FreigabeQuelle()
        let g = Gesundheit(quelle: quelle, einstellungen: e)
        await g.zustandPruefen()
        #expect(g.zustand == .verbunden && g.neueFreigaben)
        let tmp = TempOrdner()
        await g.verbinden(ort: Ablageort(documents: tmp.url))
        #expect(!g.neueFreigaben)
        await g.zustandPruefen()
        #expect(!g.neueFreigaben)
    }

    @Test("Workouts überleben den Kaltstart; eine leere Lesung überschreibt die Datei nicht", .timeLimit(.minutes(1)))
    func workoutsMerken() async throws {
        let d = try #require(UserDefaults(suiteName: "scotty.wo.\(UUID().uuidString)"))
        let e = Einstellungen(speicher: d)
        e.gesundheitGefragt = true
        let tmp = TempOrdner()
        let datei = tmp.url.appendingPathComponent("health-workouts.json")
        let ort = Ablageort(documents: tmp.url)
        let quelle = FreigabeQuelle(gefragt: true)
        quelle.workouts = [Self.lauf(Self.zeit(26, 7))]
        let g = Gesundheit(quelle: quelle, einstellungen: e, workoutsDatei: datei)
        await g.aktualisieren(ort: ort, erzwingen: true)
        #expect(g.workouts.count == 1)

        let neu = Gesundheit(quelle: FreigabeQuelle(gefragt: true), einstellungen: e, workoutsDatei: datei)
        #expect(neu.workouts == [Self.lauf(Self.zeit(26, 7))])
        await neu.aktualisieren(ort: ort, erzwingen: true)   // Lesung ohne Workouts
        #expect(neu.workouts.isEmpty)
        let nochmal = Gesundheit(quelle: FreigabeQuelle(gefragt: true), einstellungen: e, workoutsDatei: datei)
        #expect(nochmal.workouts.count == 1)
    }
}

/// Gespielte Quelle: Erlaubnis steht aus, bis `erlaubnisAnfragen` lief.
final class FreigabeQuelle: GesundheitsQuelle, @unchecked Sendable {
    private let sperre = NSLock()
    private var gefragt: Bool
    var workouts: [UhrTraining] = []
    init(gefragt: Bool = false) { self.gefragt = gefragt }
    var verfuegbar: Bool { true }
    func schonGefragt() async -> Bool { sperre.withLock { gefragt } }
    func erlaubnisAnfragen() async throws { sperre.withLock { gefragt = true } }
    func lese(von: Date, bis: Date, kalender: Calendar) async throws -> GesundheitsRohdaten {
        var r = GesundheitsRohdaten(); r.workouts = workouts; return r
    }
}
