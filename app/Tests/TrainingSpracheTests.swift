import Foundation
import Testing
@testable import Scotty

/// Supersatz über die Kamera, Übung ohne Foto und Sprachbefehle der AirPods.
@MainActor
@Suite("Supersatz-Kamera, Übung wählen, Sprache")
struct TrainingSpracheTests {
    static let katalog: [KatalogUebung] = [
        KatalogUebung(uebung: "Bankdrücken", muskelgruppe: "Brust", geraet: .langhantel, tag: "mo", schrittKg: 2.5,
                      vorschlag: .init(saetze: 5, wiederholungen: 10, gewichtKg: 40, quelle: "letztes_mal")),
        KatalogUebung(uebung: "Schrägbankdrücken Langhantel", muskelgruppe: "Brust", geraet: .langhantel, tag: "mo", schrittKg: 2.5,
                      vorschlag: .init(saetze: 5, wiederholungen: 8, gewichtKg: 25, quelle: "letztes_mal")),
        KatalogUebung(uebung: "Seitheben Maschine", muskelgruppe: "Schultern", geraet: .maschine, tag: "mo", schrittKg: 2.5,
                      vorschlag: .init(saetze: 5, wiederholungen: 10, gewichtKg: 5, quelle: "letztes_mal")),
        KatalogUebung(uebung: "Rudern am Kabel", muskelgruppe: "Rücken", geraet: .kabel, tag: "fr", schrittKg: 7,
                      vorschlag: .init(saetze: 5, wiederholungen: 8, gewichtKg: 32, quelle: "letztes_mal")),
        KatalogUebung(uebung: "Dips sitzend", muskelgruppe: "Trizeps", geraet: .koerper, tag: "mo", schrittKg: 0),
        KatalogUebung(uebung: "Dips unterstützt", muskelgruppe: "Trizeps", geraet: .maschineUnterstuetzt, tag: "mo", schrittKg: 5),
    ]

    func lies(_ s: String) -> SprachBefehl { SprachBefehl.lese(s, katalog: Self.katalog) }

    @Test("Gewicht und Wiederholungen in allen üblichen Formen")
    func zahlen() {
        for (text, g, w) in [("39 Kilo 12", 39.0, 12), ("bei 10kg 12 Wiederholungen", 10, 12), ("40 mal 10", 40, 10),
                             ("7,5 kg, 12", 7.5, 12), ("zwölf Wiederholungen mit vierzig Kilo", 40, 12),
                             ("siebeneinhalb Kilo zehn", 7.5, 10), ("sieben Komma fünf Kilo acht", 7.5, 8),
                             ("zweiundzwanzig Kilo 8", 22, 8), ("Körpergewicht 8", 0, 8)] as [(String, Double, Int)] {
            let b = lies(text)
            #expect(!b.unklar && b.gewichtKg == g && b.wiederholungen == w, "\(text)")
        }
        let nurWdh = lies("gleich 11")
        #expect(nurWdh.gleich && nurWdh.gewichtKg == nil && nurWdh.wiederholungen == 11)
        #expect(lies("10 mal").wiederholungen == 10)
    }

    @Test("Übungen, Korrektur und Steuerwörter; Unklares wird nie gespeichert")
    func befehle() {
        #expect(lies("jetzt Bankdrücken").uebung?.uebung == "Bankdrücken")
        #expect(lies("Bank drücken").uebung?.uebung == "Bankdrücken")
        #expect(lies("Schrägbankdrücken Langhantel 25 Kilo 8").uebung?.uebung == "Schrägbankdrücken Langhantel")
        let n = lies("nein, Rudern")
        #expect(n.korrektur && n.uebung?.uebung == "Rudern am Kabel")
        let s = lies("Seitheben 5 Kilo 10")
        #expect(s.uebung?.uebung == "Seitheben Maschine" && s.gewichtKg == 5 && s.wiederholungen == 10)
        #expect(lies("fertig").fertig)
        #expect(lies("rückgängig").rueckgaengig)
        #expect(lies("falsch").rueckgaengig)
        // Mehrdeutig oder Gerede: nichts tun
        #expect(lies("Dips 8").unklar)
        #expect(lies("10 20 30").unklar)
        #expect(lies("und wie war dein Wochenende").unklar)
        #expect(lies("600 Kilo 10").unklar)
    }

    func kern(_ tmp: TempOrdner) async throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.sprache.\(UUID().uuidString)"))
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
        await k.hochfahren()
        try Dateien.schreibeAtomar(JSONFormat.kodierer(.vertrag).encode(Stand(training: TrainingsStand(katalog: Self.katalog))),
                                   nach: k.ort.standDatei)
        await k.standLeser.neuLaden()
        return k
    }

    @Test("Supersatz: Das nächste Foto wird die zweite Übung und lernt nie für die erste", .timeLimit(.minutes(1)))
    func zweitesFoto() async throws {
        let tmp = TempOrdner()
        let k = try await kern(tmp)
        let erstes = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        var o = try #require(k.training.offeneUebung())
        o.waehle(Self.katalog[0], name: nil, jetzt: Zeitgeber.jetzt)
        try k.training.aktualisiereUebung(o)

        k.training.zweitesFotoAnfordern(.supersatz)
        #expect(k.training.wartetAufZweitesFoto() == .supersatz)
        #expect(Navigation.offeneUebungOeffnen(k) == nil)
        // Auch ein Foto, das nach Essen aussieht, zählt: Der Nutzer hat gerade Supersatz getippt.
        let zweites = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.essen), artErsatz: .essen)
        o = try #require(k.training.offeneUebung())
        #expect(zweites.gruppe == erstes.gruppe && zweites.art == .training)
        #expect(o.verbund == .supersatz && o.aufZweiter && o.zweiteFotos == [zweites.id] && o.wartetAufZweite == nil)
        #expect(o.aufHaupt.uebung == "Bankdrücken")
        #expect(Navigation.offeneUebungOeffnen(k) == erstes.id)

        // Neu aufnehmen: zweite Übung fällt wieder weg, erste bleibt.
        _ = try await k.verwerfen(zweites.id)
        o = try #require(k.training.offeneUebung())
        #expect(o.verbund == nil && o.andere == nil && o.uebung == "Bankdrücken")
    }

    @Test("Abbrechen lässt die Übung offen; Foto danach ist wieder normal", .timeLimit(.minutes(1)))
    func abbrechen() async throws {
        let tmp = TempOrdner()
        let k = try await kern(tmp)
        _ = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        k.training.zweitesFotoAnfordern(.verbundsatz)
        k.training.zweitesFotoAbbrechen()
        #expect(k.training.wartetAufZweitesFoto() == nil && k.training.offeneUebung()?.verbund == nil)
        // Nach Ablauf des Fensters wartet die Kamera auch nicht mehr.
        k.training.zweitesFotoAnfordern(.supersatz)
        #expect(k.training.wartetAufZweitesFoto(jetzt: Zeitgeber.jetzt.addingTimeInterval(OffeneUebung.fortsetzenFenster + 1)) == nil)
    }

    @Test("Übung ohne Foto: Text-Eintrag trägt Übung und Sätze und öffnet die Sätze", .timeLimit(.minutes(1)))
    func ohneFoto() async throws {
        let tmp = TempOrdner()
        let k = try await kern(tmp)
        var o = try k.training.uebungOhneFoto(Self.katalog[3], name: nil)
        let e = try #require(k.speicher.eintrag(o.traegerId))
        #expect(e.istNurText && e.art == .training && e.gruppe != nil && e.notiz.contains("Rudern am Kabel"))
        #expect(e.training?.uebung == "Rudern am Kabel" && e.training?.uebungQuelle == .nutzer)
        #expect(Navigation.eingabeBlatt(e, eintraege: k.speicher.eintraege) == .saetze(e.id))
        o.bestaetige(satz: 0, jetzt: Zeitgeber.jetzt)
        try k.training.aktualisiereUebung(o)
        #expect(k.speicher.eintrag(e.id)?.training?.saetze.count == 1)
        // Normale Text-Einträge bleiben Notizen.
        let notiz = try k.neuerText("Beine waren schwer", art: .training)
        #expect(Navigation.eingabeBlatt(notiz) == .notiz(notiz.id))
    }

    @Test("Sprache: Sätze, Supersatz im Wechsel, Rückgängig, Unklares ändert nichts", .timeLimit(.minutes(1)))
    func spracheAblauf() async throws {
        let tmp = TempOrdner()
        let k = try await kern(tmp)
        _ = try k.training.uebungOhneFoto(Self.katalog[0], name: nil)
        var a = try k.training.spracheAnwenden("42,5 Kilo 9")
        #expect(a == "42,5 Kilo, 9. Satz 1 gespeichert.")
        var o = try #require(k.training.offeneUebung())
        #expect(o.saetze[0].gewichtKg == 42.5 && o.saetze[0].wiederholungen == 9 && o.saetze[0].bestaetigt)
        #expect(o.saetze[1].gewichtKg == 42.5 && !o.saetze[1].bestaetigt)

        a = try k.training.spracheAnwenden("und wie war dein Wochenende")
        #expect(a.contains("Nichts gespeichert") && k.training.offeneUebung()?.bestaetigteSaetze.count == 1)

        _ = try k.training.spracheAnwenden("gleich 8")
        o = try #require(k.training.offeneUebung())
        #expect(o.saetze[1].gewichtKg == 42.5 && o.saetze[1].wiederholungen == 8 && o.saetze[1].bestaetigt)
        _ = try k.training.spracheAnwenden("rückgängig")
        #expect(k.training.offeneUebung()?.bestaetigteSaetze.count == 1)

        // Genannte andere Übung nach geschafften Sätzen: neue Übung, die alten Sätze bleiben.
        let alt = o.traegerId
        _ = try k.training.spracheAnwenden("Rudern 32 Kilo 8")
        o = try #require(k.training.offeneUebung())
        #expect(o.traegerId != alt && o.uebung == "Rudern am Kabel" && o.bestaetigteSaetze.count == 1)
        #expect(k.speicher.eintrag(alt)?.training?.saetze.count == 1)

        // Supersatz per Sprache statt Foto, danach wechselt Scotty die Seite.
        k.training.zweitesFotoAnfordern(.supersatz)
        _ = try k.training.spracheAnwenden("Seitheben")
        o = try #require(k.training.offeneUebung())
        #expect(o.verbund == .supersatz && o.uebung == "Seitheben Maschine")
        a = try k.training.spracheAnwenden("5 Kilo 10")
        #expect(a.contains("Jetzt Rudern am Kabel") && k.training.offeneUebung()?.uebung == "Rudern am Kabel")
        _ = try k.training.spracheAnwenden("fertig")
        #expect(k.training.offeneUebung() == nil)
    }
}

@Suite("AirPods-Protokoll")
struct AirPodsProtokollTests {
    @Test("Zeilen anhängen über Dateien.schreibeAtomar, ab 40 000 Zeichen auf die letzten 20 000 gekürzt (B8)")
    func protokoll() throws {
        let tmp = TempOrdner()
        let datei = tmp.url.appendingPathComponent("airpods.log")
        AirPodsProtokoll.schreibe("eins", in: datei)
        AirPodsProtokoll.schreibe("zwei", in: datei)
        let text = try String(contentsOf: datei, encoding: .utf8)
        #expect(text.split(separator: "\n").map { $0.split(separator: " ").last.map(String.init) } == ["eins", "zwei"])
        #expect(dateinamen(tmp.url) == ["airpods.log"])

        try Dateien.schreibeAtomar(Data(String(repeating: "x", count: 40_001).utf8), nach: datei)
        AirPodsProtokoll.schreibe("drei", in: datei)
        let gekuerzt = try String(contentsOf: datei, encoding: .utf8)
        #expect(gekuerzt.hasPrefix(String(repeating: "x", count: 20_000)) && gekuerzt.hasSuffix(" drei\n"))
        #expect(gekuerzt.count < 20_100)
    }
}

/// Knöpfe auf Sperrbildschirm und Widgets.
@MainActor
@Suite("Trainings-Karte und Widgets")
struct WidgetKnoepfeTests {
    func kern(_ tmp: TempOrdner) async throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.widget.\(UUID().uuidString)"))
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
        await k.hochfahren()
        try Dateien.schreibeAtomar(JSONFormat.kodierer(.vertrag).encode(Stand(ziele: Ziele(kcal: 2300, eiweissG: 125, trinkenMl: 2500),
                                                                     training: TrainingsStand(katalog: TrainingSpracheTests.katalog))),
                                   nach: k.ort.standDatei)
        await k.standLeser.neuLaden()
        return k
    }

    @Test("Karte: „Satz fertig“ nimmt die Vorbelegung, dann die Werte des letzten Satzes; ohne Übung passiert nichts",
          .timeLimit(.minutes(1)))
    func karte() async throws {
        let tmp = TempOrdner()
        let k = try await kern(tmp)
        try k.widgetAktion(.satzGeschafft)   // keine offene Übung
        try k.widgetAktion(.naechsteUebung)
        #expect(k.training.offeneUebung() == nil)
        _ = try k.training.uebungOhneFoto(TrainingSpracheTests.katalog[0], name: nil)
        var o = try #require(k.training.offeneUebung())
        var s = k.trainingsKarte(o, pauseSeit: nil)
        let vorbelegt = o.saetze[0]
        #expect(s.uebung == "Bankdrücken" && s.satz == 1 && s.gewichtKg == vorbelegt.gewichtKg
                && s.wiederholungen == vorbelegt.wiederholungen && s.zwischen == nil)
        try k.widgetAktion(.satzGeschafft)
        // In der App korrigiert: Satz 1 war 42,5 kg × 9. Satz 2 behält seine Vorbelegung, die Karte zeigt trotzdem 42,5 × 9.
        o = try #require(k.training.offeneUebung())
        o.saetze[0].gewichtKg = 42.5
        o.saetze[0].wiederholungen = 9
        try k.training.aktualisiereUebung(o)
        s = k.trainingsKarte(try #require(k.training.offeneUebung()), pauseSeit: nil)
        #expect(s.satz == 2 && s.gewichtKg == 42.5 && s.wiederholungen == 9)
        try k.widgetAktion(.satzGeschafft)
        let saetze = try #require(k.speicher.eintrag(k.training.offeneUebung()!.traegerId)?.training?.saetze)
        #expect(saetze.count == 2 && saetze[1].gewichtKg == 42.5 && saetze[1].wiederholungen == 9)
        k.training.zweitesFotoAnfordern(.supersatz)
        try k.training.zweiteUebungOhneFoto(TrainingSpracheTests.katalog[2], name: nil, art: .supersatz)
        try k.widgetAktion(.satzGeschafft)
        #expect(k.training.offeneUebung()?.uebung == "Bankdrücken")
    }

    @Test("Karte: „Nächste Übung“ schließt ab, Zwischenkarte gilt 20 Minuten", .timeLimit(.minutes(1)))
    func naechsteUebung() async throws {
        let tmp = TempOrdner()
        let k = try await kern(tmp)
        _ = try k.training.uebungOhneFoto(TrainingSpracheTests.katalog[0], name: nil)
        try k.widgetAktion(.satzGeschafft)
        let traeger = try #require(k.training.offeneUebung()).traegerId
        try k.widgetAktion(.naechsteUebung)
        #expect(k.training.offeneUebung() == nil)
        // Der geschaffte Satz bleibt eingetragen.
        #expect(k.speicher.eintrag(traeger)?.training?.saetze.count == 1)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let z = try #require(ScottyKern.zwischenKarte(seit: t, pauseSeit: nil, jetzt: t.addingTimeInterval(60)))
        #expect(z.istZwischen && z.satz == nil && z.pauseSeit == t)
        #expect(ScottyKern.zwischenKarte(seit: t, pauseSeit: t.addingTimeInterval(-90), jetzt: t)?.pauseSeit == t.addingTimeInterval(-90))
        #expect(ScottyKern.zwischenKarte(seit: t, pauseSeit: nil, jetzt: t.addingTimeInterval(21 * 60)) == nil)
    }

    @Test("Karte: Übung ohne Sätze bietet kein „Satz fertig“, alle Sätze geschafft auch nicht")
    func ohneSatz() {
        let t = Testzeit.jetzt
        var o = OffeneUebung(traegerId: "a", uebung: "Laufband", uebungQuelle: .nutzer, geschaetzt: false, geraet: nil,
                             schritt: 2.5, saetze: [.init(gewichtKg: nil, wiederholungen: nil)], geaendert: t)
        #expect(o.istAusdauer && !o.satzVonKarteMoeglich && o.kartenWerte == nil && o.satzVonKarte(jetzt: t) == nil)
        o.uebung = "Rudern"
        o.saetze = [.init(gewichtKg: 40, wiederholungen: 10)]
        #expect(o.satzVonKarte(jetzt: t) == 1)
        #expect(o.saetze[0].bestaetigt && o.kartenWerte == nil && o.satzVonKarte(jetzt: t) == nil)
        // Ohne Vorbelegung zeigt die Karte die 10 Wiederholungen, die „Satz fertig“ auch einträgt.
        o.saetze = [.init(gewichtKg: nil, wiederholungen: nil)]
        #expect(o.kartenWerte?.wiederholungen == 10 && o.satzVonKarte(jetzt: t) == 1 && o.saetze[0].wiederholungen == 10)
    }

    @Test("Karte: im Supersatz nimmt „Satz fertig“ die Werte der angezeigten Übung")
    func verbund() {
        let t = Testzeit.jetzt
        var o = OffeneUebung(traegerId: "a", uebung: "Rudern", uebungQuelle: .nutzer, geschaetzt: false, geraet: .maschine,
                             schritt: 2.5, saetze: Array(repeating: .init(gewichtKg: 40, wiederholungen: 10), count: 3), geaendert: t)
        var b = o
        b.uebung = "Dips"
        b.geraet = .koerper
        b.saetze = Array(repeating: .init(gewichtKg: 0, wiederholungen: 8), count: 3)
        o.setzeZweite(.supersatz, vorlage: b, anzeigen: false, jetzt: t)
        #expect(o.kartenWerte?.gewichtKg == 40)
        o.satzVonKarte(jetzt: t)   // Rudern 40 × 10, danach Dips
        #expect(o.uebung == "Dips" && o.kartenWerte?.gewichtKg == 0 && o.kartenWerte?.wiederholungen == 8)
        o.satzVonKarte(jetzt: t)
        #expect(o.uebung == "Rudern" && o.bestaetigteSaetze.count == 1 && o.andere?.bestaetigt == 1)
    }

    @Test("Frische Installation: keine Trainingstage, kein Plan für heute, kein nächstes Training", .timeLimit(.minutes(1)))
    func ohnePlan() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.ohneplan.\(UUID().uuidString)"))
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
        await k.hochfahren()
        #expect(k.einstellungen.trainingstage.isEmpty)
        #expect(k.widgetStand().naechstesTraining == nil)
        #expect(GeraetePlan.start.training.wochenplan.isEmpty && !GeraetePlan.start.katalog.isEmpty)
    }

    @Test("Wasser zählt sofort, Doppeltipp einmal; Kreatin höchstens einmal am Tag", .timeLimit(.minutes(1)))
    func schnell() async throws {
        let tmp = TempOrdner()
        let k = try await kern(tmp)
        let t = Testzeit.jetzt
        try k.widgetAktion(.wasser, jetzt: t)
        try k.widgetAktion(.wasser, jetzt: t.addingTimeInterval(1))
        #expect(k.widgetStand(jetzt: t).trinkenMl == 500)
        try k.widgetAktion(.wasser, jetzt: t.addingTimeInterval(5))
        #expect(k.widgetStand(jetzt: t.addingTimeInterval(5)).trinkenMl == 1000)
        #expect(!k.kreatinHeute(jetzt: t))
        try k.widgetAktion(.kreatin, jetzt: t)
        try k.widgetAktion(.kreatin, jetzt: t.addingTimeInterval(60))
        let kreatin = k.speicher.eintraege.filter { $0.notiz == ScottyKern.kreatinText }
        #expect(kreatin.count == 1 && kreatin[0].art == .supplement && k.widgetStand(jetzt: t).kreatin)
    }

    @Test("Widget: über dem Limit nur beim Abnehmen (und Halten), wie der Essen-Ring; alter Widget-Stand bleibt lesbar (F17)")
    func widgetKcalLimit() throws {
        var h = Heute(datum: "2026-11-30")
        h.kcal = 2400
        #expect(ScottyKern.kcalDrueber(heute: h, ziele: TagesZiele(kcal: 2000, kcalArt: .hoechstens)))
        #expect(!ScottyKern.kcalDrueber(heute: h, ziele: TagesZiele(kcal: 2000, kcalArt: .mindestens)))
        #expect(ScottyKern.kcalDrueber(heute: h, ziele: TagesZiele(kcal: 2000, kcalArt: .bereich)))
        #expect(!ScottyKern.kcalDrueber(heute: h, ziele: TagesZiele(kcal: 2500, kcalArt: .hoechstens)))
        #expect(!ScottyKern.kcalDrueber(heute: nil, ziele: TagesZiele(kcal: 2000, kcalArt: .hoechstens)))
        // `widget-stand.json` einer älteren App ohne das neue Feld.
        var alt = WidgetStand.beispiel
        alt.kcalDrueber = nil
        let daten = try JSONEncoder().encode(alt)
        #expect(!String(decoding: daten, as: UTF8.self).contains("kcalDrueber"))
        #expect(try JSONDecoder().decode(WidgetStand.self, from: daten).kcalDrueber == nil)
    }

    @Test("Nächstes Training: heute vor dem Beginn, danach der nächste Trainingstag")
    func termin() throws {
        var kal = Calendar(identifier: .gregorian)
        kal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let mo = try #require(kal.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 5)))
        let frueh = try #require(ScottyKern.naechstesTraining(tage: [2, 4, 6], beginnMinuten: 390, jetzt: mo, kalender: kal))
        #expect(kal.component(.day, from: frueh) == 23 && kal.component(.minute, from: frueh) == 30)
        let spaet = try #require(kal.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 16)))
        let weiter = try #require(ScottyKern.naechstesTraining(tage: [2, 4, 6], beginnMinuten: 390, jetzt: spaet, kalender: kal))
        #expect(kal.component(.day, from: weiter) == 25)
    }
}
