import Foundation
import Testing
@testable import Scotty

/// A7-Präzisierung: Übungswahl aus dem Katalog, Vorbelegung, Satz für Satz, offene Übung.
@MainActor
@Suite("Offene Übung und Katalog (A7)")
struct OffeneUebungTests {
    static let katalog: [KatalogUebung] = [
        KatalogUebung(uebung: "Latziehen", muskelgruppe: "Rücken", geraet: .kabel, tag: "fr", schrittKg: 7,
                      vorschlag: .init(saetze: 5, wiederholungen: 12, gewichtKg: 39, quelle: "letztes_mal")),
        KatalogUebung(uebung: "Rudern am Kabel", muskelgruppe: "Rücken", geraet: .kabel, tag: "fr", schrittKg: 7,
                      vorschlag: .init(saetze: 5, wiederholungen: 10, gewichtKg: 32, quelle: "letztes_mal")),
        KatalogUebung(uebung: "Kurzhantelrudern", muskelgruppe: "Rücken", geraet: .kurzhantel, tag: "mi", schrittKg: 1,
                      vorschlag: .init(saetze: 5, wiederholungen: 10, gewichtKg: 12, quelle: "schaetzung")),
        KatalogUebung(uebung: "Kurzhantel-Curls", muskelgruppe: "Arme", geraet: .kurzhantel, tag: "fr", schrittKg: 1,
                      vorschlag: .init(saetze: 5, wiederholungen: 12, gewichtKg: 5, quelle: "letztes_mal")),
        KatalogUebung(uebung: "Hammer-Curls", muskelgruppe: "Arme", geraet: .kurzhantel, tag: "fr", schrittKg: 1,
                      vorschlag: .init(saetze: 5, wiederholungen: 10, gewichtKg: 7.5, quelle: "schaetzung")),
        KatalogUebung(uebung: "Klimmzüge", muskelgruppe: "Rücken", geraet: .koerper, tag: "fr", schrittKg: 0,
                      vorschlag: .init(saetze: 5, wiederholungen: 5, gewichtKg: 0, quelle: "letztes_mal")),
        KatalogUebung(uebung: "Beinpresse", muskelgruppe: "Beine", geraet: .maschine, tag: "mi", schrittKg: 5,
                      vorschlag: .init(saetze: 5, wiederholungen: 10, gewichtKg: 120, quelle: "letztes_mal")),
    ]

    func kern(_ tmp: TempOrdner, _ d: UserDefaults) -> ScottyKern {
        ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
    }

    // MARK: Rangfolge

    @Test("Kurzhantel-Foto am Freitag: Kurzhantel-Curls/Hammer-Curls/Kurzhantelrudern vor Rudern am Kabel und Latziehen")
    func kurzhantelFreitag() {
        var s = Uebungssignale()
        s.tag = "fr"
        s.geraetetyp = Geraetetyp(typ: .kurzhantel, sicherheit: 0.8)
        let namen = Uebungsrangfolge.sortiere(Self.katalog, s).map(\.uebung.uebung)
        let pos = { (n: String) in namen.firstIndex(of: n)! }
        for kh in ["Kurzhantel-Curls", "Hammer-Curls", "Kurzhantelrudern"] {
            #expect(pos(kh) < pos("Rudern am Kabel") && pos(kh) < pos("Latziehen"), "\(kh) vor Kabel: \(namen)")
        }
        #expect(Uebungsrangfolge.vorauswahl(Self.katalog, s)?.uebung.uebung == "Kurzhantel-Curls")
    }

    @Test("Bildähnlichkeit entscheidet unter Übungen des Tages (seit A9 schwach), unsicherer Gerätetyp zählt kaum, ohne Signal keine Vorauswahl")
    func signale() {
        var s = Uebungssignale()
        s.tag = "mi"
        s.abstaende = ["beinpresse": 0.12]
        let t = Uebungsrangfolge.vorauswahl(Self.katalog, s)
        #expect(t?.uebung.uebung == "Beinpresse" && t?.quelle == .aehnlichkeit)

        var unsicher = Uebungssignale()
        unsicher.tag = "fr"
        unsicher.geraetetyp = Geraetetyp(typ: .kurzhantel, sicherheit: 0.1)
        let p1 = Uebungsrangfolge.punkte(Self.katalog[0], unsicher).0
        #expect(p1 > 1.2)   // Latziehen bleibt am Freitag plausibel

        var leer = Uebungssignale()
        leer.tag = "so"
        #expect(Uebungsrangfolge.vorauswahl(Self.katalog, leer) == nil)

        var erledigt = Uebungssignale()
        erledigt.tag = "fr"
        erledigt.planHeute = ["Klimmzüge", "Latziehen"]
        erledigt.erledigt = ["Klimmzüge"]
        #expect(Uebungsrangfolge.vorauswahl(Self.katalog, erledigt)?.uebung.uebung == "Latziehen")
        #expect(Wochentage.kennung(Date(timeIntervalSince1970: 1_763_683_200), kalender: .current) == "fr")   // 21.11.2025, Freitag
    }

    @Test("Gerätetyp aus Vision-Etiketten: ganze Gruppe zählt, Konkurrenz senkt die Sicherheit")
    func geraetetyp() {
        let kh = Geraetetyp.aus([[Etikett("dumbbell", 0.9)]])
        #expect(kh?.typ == .kurzhantel && (kh?.sicherheit ?? 0) > 0.9)
        let schwach = Geraetetyp.aus([[Etikett("machine", 0.3)]])
        #expect(schwach?.typ == .maschine && (schwach?.sicherheit ?? 1) < 0.3)
        let gruppe = Geraetetyp.aus([[Etikett("machine", 0.2)], [Etikett("barbell", 0.7)]])
        #expect(gruppe?.typ == .langhantel)
        #expect(Geraetetyp.aus([[Etikett("food", 0.9)]]) == nil)
    }

    // MARK: Vorbelegung und Satz für Satz

    @Test("Vorbelegung aus dem Katalog: 5 Sätze, Gewicht/Wiederholungen, „geschätzt“; Körpergewicht ohne Gewicht")
    func vorbelegung() {
        let t = Testzeit.jetzt
        let hammer = OffeneUebung.neu(traegerId: "a", treffer: Self.katalog[4], quelle: .plan, vorhandene: nil, ersatzGewicht: nil, jetzt: t)
        #expect(hammer.saetze.count == 5 && hammer.saetze.allSatisfy { $0.gewichtKg == 7.5 && $0.wiederholungen == 10 && !$0.bestaetigt })
        #expect(hammer.geschaetzt && hammer.schritt == 1 && hammer.uebung == "Hammer-Curls" && hammer.uebungQuelle == .plan)
        #expect(hammer.angabe.saetze.isEmpty)   // nichts Vorbelegtes als gemacht
        let klimmzug = OffeneUebung.neu(traegerId: "a", treffer: Self.katalog[5], quelle: .plan, vorhandene: nil, ersatzGewicht: nil, jetzt: t)
        #expect(klimmzug.saetze.first?.gewichtKg == 0 && !klimmzug.geschaetzt)
        let offen = OffeneUebung.neu(traegerId: "a", treffer: nil, quelle: nil, vorhandene: nil, ersatzGewicht: 18, jetzt: t)
        #expect(offen.uebung == nil && offen.uebungQuelle == .offen && offen.saetze.first?.gewichtKg == 18 && offen.saetze.first?.wiederholungen == nil)
        let vorhanden = OffeneUebung.neu(traegerId: "a", treffer: Self.katalog[4], quelle: .plan,
                                         vorhandene: TrainingsAngabe(uebung: nil, uebungQuelle: .offen,
                                                                     saetze: [Satz(gewichtKg: 25, wiederholungen: 12), Satz(gewichtKg: 25, wiederholungen: 11)]),
                                         ersatzGewicht: nil, jetzt: t)
        #expect(vorhanden.saetze.prefix(2).allSatisfy(\.bestaetigt) && vorhanden.aktuellerSatz == 2 && vorhanden.saetze.count == 5)
        #expect(vorhanden.uebung == "Hammer-Curls")   // Vorschlag ergänzt die offene Übung
    }

    @Test("Satz geschafft bestätigt nur den Satz; Gewicht ab Satz n gilt für folgende offene Sätze, nicht für bestätigte")
    func satzFuerSatz() {
        let t = Testzeit.jetzt
        var u = OffeneUebung.neu(traegerId: "a", treffer: Self.katalog[0], quelle: .plan, vorhandene: nil, ersatzGewicht: nil, jetzt: t)
        u.wiederholungen(satz: 0, -1, jetzt: t)
        u.bestaetige(satz: 0, jetzt: t)
        #expect(u.angabe.saetze == [Satz(gewichtKg: 39, wiederholungen: 11, um: t)])
        #expect(u.aktuellerSatz == 1)
        u.setzeGewicht(46, abSatz: 1, jetzt: t)
        #expect(u.saetze.map(\.gewichtKg) == [39, 46, 46, 46, 46])
        u.bestaetige(satz: 1, jetzt: t)
        u.bestaetige(satz: 2, jetzt: t)
        u.gewicht(satz: 3, -1, jetzt: t)   // Schritt 7 kg: 46 → 42 (Raster)
        #expect(u.saetze.map(\.gewichtKg) == [39, 46, 46, 42, 42])
        u.oeffne(satz: 1, jetzt: t)
        u.setzeGewicht(50, abSatz: 1, jetzt: t)
        #expect(u.saetze.map(\.gewichtKg) == [39, 50, 46, 50, 50])   // bestätigter Satz 3 bleibt
        #expect(u.angabe.saetze.count == 2)
        u.waehle(Self.katalog[3], name: nil, jetzt: t)
        #expect(u.uebung == "Kurzhantel-Curls" && u.uebungQuelle == .nutzer && u.saetze[3].gewichtKg == 5 && u.saetze[2].gewichtKg == 46)
        u.waehle(nil, name: nil, jetzt: t)
        #expect(u.uebung == nil && u.angabe.uebungQuelle == .offen)
    }

    // MARK: Kern

    @Test("Gerätefoto öffnet die Übung; Stapel gehört dazu; nur bestätigte Sätze im Eingang; überlebt Neustart",
          .timeLimit(.minutes(1)))
    func ablauf() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.offen.\(UUID().uuidString)"))
        let k = kern(tmp, d)
        await k.hochfahren()
        let geraet = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        var o = try #require(k.training.offeneUebung())
        #expect(o.traegerId == geraet.id)
        #expect(Navigation.offeneUebungOeffnen(k) == geraet.id)
        // Stapel kurz danach (noch kein Satz) → selbe Übung
        let stapel = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.waage), artErsatz: .sonstiges)   // Stapel: nicht klar etwas anderes
        #expect(stapel.gruppe == geraet.gruppe && k.training.offeneUebung()?.traegerId == geraet.id)

        o.wiederholungen(satz: 0, 1, jetzt: Zeitgeber.jetzt)
        try k.training.aktualisiereUebung(o)
        #expect(k.speicher.eintrag(geraet.id)?.training == nil)   // nur vorbelegt → nichts im Eintrag
        o.bestaetige(satz: 0, jetzt: Zeitgeber.jetzt)
        try k.training.aktualisiereUebung(o)
        #expect(k.speicher.eintrag(geraet.id)?.training?.saetze.count == 1)
        let eingang = k.ort.eingang.appendingPathComponent("\(geraet.id).json")
        for _ in 0..<60 { if (try? JSONDecoder().decode(Eintrag.self, from: Data(contentsOf: eingang)))?.training != nil { break }; try? await Task.sleep(for: .milliseconds(50)) }
        let imEingang = try JSONDecoder().decode(Eintrag.self, from: Data(contentsOf: eingang))
        #expect(imEingang.training?.saetze.count == 1 && imEingang.training?.uebungQuelle == .offen)

        // Neustart: offene Übung ist wieder da
        let k2 = kern(tmp, d)
        #expect(k2.training.offeneUebung()?.traegerId == geraet.id && k2.training.offeneUebung()?.bestaetigteSaetze.count == 1)
        // nach 20 min ohne Änderung abgelaufen
        #expect(k2.training.offeneUebung(jetzt: Zeitgeber.jetzt.addingTimeInterval(21 * 60)) == nil)

        // „Kamera“: nächstes Foto gehört trotz bestätigtem Satz zur Übung, und die App zeigt die Sätze erst danach
        k.training.uebungMitKameraFortsetzen()
        #expect(Navigation.offeneUebungOeffnen(k) == nil)
        let noch = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        #expect(noch.gruppe == geraet.gruppe && k.training.offeneUebung()?.fortsetzenBis == nil)
        // Ohne „Kamera“ und mit bestätigtem Satz: nächstes Gerätefoto = neue Übung
        let neu = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        #expect(neu.gruppe != geraet.gruppe && k.training.offeneUebung()?.traegerId == neu.id)
        // Fertig
        k.training.uebungAbschliessen()
        #expect(k.training.offeneUebung() == nil)
    }

    @Test("Übung wählen merkt alle Fotos der Gruppe im Geräte-Gedächtnis", .timeLimit(.minutes(1)))
    func merken() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.offen.\(UUID().uuidString)"))
        let k = kern(tmp, d)
        await k.hochfahren()
        let a = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        let b = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.waage), artErsatz: .sonstiges)
        // Simulator: kein Vision-Merkmal → feste Merkmale einsetzen
        k.gedaechtnis.merke(Merkmal(werte: Array(repeating: 0.03, count: 768)), fuer: a.id)
        k.gedaechtnis.merke(Merkmal(werte: Array(repeating: 0.04, count: 768)), fuer: b.id)
        var o = try #require(k.training.offeneUebung())
        o.waehle(Self.katalog[6], name: nil, jetzt: Zeitgeber.jetzt)
        try k.training.aktualisiereUebung(o)
        #expect(k.gedaechtnis.merkmale.filter { [a.id, b.id].contains($0.eintragId) }.allSatisfy { $0.uebung == "Beinpresse" })
        #expect(k.speicher.eintrag(a.id)?.training?.uebung == "Beinpresse" && k.speicher.eintrag(a.id)?.training?.saetze.isEmpty == true)
    }

    @Test("Katalog im Stand (Vertrag 1.3) wird gelesen")
    func vertrag13() throws {
        let json = #"""
        {"vertrag": 1, "training": {"katalog": [{"uebung": "Latziehen", "muskelgruppe": "Rücken", "geraet": "kabel", "tag": "fr",
         "schritt_kg": 7.0, "vorschlag": {"saetze": 5, "wiederholungen": 12, "gewicht_kg": 39.0, "quelle": "letztes_mal"}},
         {"uebung": "Klimmzughilfe", "geraet": "maschine_unterstuetzt", "tag": null, "schritt_kg": null, "vorschlag": null},
         {"uebung": "Neu", "geraet": "irgendwas"}]}}
        """#
        let s = try JSONDecoder().decode(Stand.self, from: Data(json.utf8))
        #expect(s.training.katalog.count == 3)
        #expect(s.training.katalog[0] == Self.katalog[0])
        #expect(s.training.katalog[1].geraet == .maschineUnterstuetzt && s.training.katalog[1].vorschlag == nil)
        #expect(s.training.katalog[2].geraet == nil)
        #expect(s.training.katalogEintrag("latziehen")?.schrittKg == 7)
    }
}

/// Vertrag 1.9: Supersatz/Verbundsatz, Wasser in der offenen Übung, echte Übungsnamen.
@MainActor
@Suite("Supersatz, Wasser und Namen")
struct VerbundTests {
    static let katalog = [
        KatalogUebung(uebung: "Bankdrücken", muskelgruppe: "Brust", geraet: .langhantel, tag: "mo", schrittKg: 2.5),
        KatalogUebung(uebung: "Seitheben Maschine", muskelgruppe: "Schultern", geraet: .maschine, tag: "mo", schrittKg: 2.5),
        KatalogUebung(uebung: "Fliegende Kurzhantel", muskelgruppe: "Brust", geraet: .kurzhantel, tag: "mo", schrittKg: 1),
        KatalogUebung(uebung: "Dips sitzend", muskelgruppe: "Arme", geraet: .koerper, tag: "mo", schrittKg: 0),
    ]
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func verbund() -> OffeneUebung {
        var o = OffeneUebung.neu(traegerId: "a", treffer: Self.katalog[0], quelle: .plan, vorhandene: nil, ersatzGewicht: 40, jetzt: t0)
        o.saetze = Array(repeating: .init(gewichtKg: 40, wiederholungen: 10), count: 2)
        var z = OffeneUebung.neu(traegerId: "a", treffer: Self.katalog[1], quelle: .nutzer, vorhandene: nil, ersatzGewicht: 5, jetzt: t0)
        z.saetze = Array(repeating: .init(gewichtKg: 5, wiederholungen: 12), count: 2)
        o.setzeZweite(.supersatz, vorlage: z, anzeigen: false, jetzt: t0)
        return o
    }

    @Test("Nach jedem Satz kommt die andere Übung, im Eintrag bleibt die erste die Hauptübung")
    func wechselUndAngabe() throws {
        var o = verbund()
        o.bestaetigeUndWeiter(satz: 0, jetzt: t0)
        #expect(o.uebung == "Seitheben Maschine")
        o.bestaetigeUndWeiter(satz: 0, jetzt: t0)
        #expect(o.uebung == "Bankdrücken")
        o.bestaetigeUndWeiter(satz: 1, jetzt: t0)
        #expect(o.uebung == "Seitheben Maschine")
        let a = o.angabe
        #expect(a.uebung == "Bankdrücken")
        #expect(a.saetze.count == 2)
        #expect(a.zweite?.uebung == "Seitheben Maschine")
        #expect(a.zweite?.saetze.map(\.wiederholungen) == [12])
        let zurueck = try JSONDecoder().decode(TrainingsAngabe.self, from: JSONEncoder().encode(a))
        #expect(zurueck == a)
    }

    @Test("Alte Einträge ohne zweite Übung bleiben gleich")
    func abwaertskompatibel() throws {
        let a = TrainingsAngabe(uebung: "Dips", uebungQuelle: .nutzer, saetze: [Satz(gewichtKg: 0, wiederholungen: 8)])
        let json = String(decoding: try JSONEncoder().encode(a), as: UTF8.self)
        #expect(!json.contains("zweite_uebung"))
    }

    @Test("Zweite Übung lässt sich nur ohne geschafften Satz entfernen")
    func entfernen() {
        var o = verbund()
        o.wechsleSeite(jetzt: t0)
        o.bestaetige(satz: 0, jetzt: t0)
        o.entferneZweite(jetzt: t0)
        #expect(o.andere != nil)
        var leer = verbund()
        leer.entferneZweite(jetzt: t0)
        #expect(leer.andere == nil && leer.verbund == nil && leer.uebung == "Bankdrücken")
    }

    @Test("Getippte Namen werden zum echten Namen, Unbekanntes wird nicht geraten")
    func namen() {
        #expect(Uebungsname.echterName("Fliegendekurzhantel", katalog: Self.katalog, gelernt: [:])?.uebung == "Fliegende Kurzhantel")
        #expect(Uebungsname.echterName("bankdruecken", katalog: Self.katalog, gelernt: [:])?.uebung == "Bankdrücken")
        #expect(Uebungsname.echterName("Dips sitzend eigengewicht", katalog: Self.katalog, gelernt: [:]) == nil)
        let gelernt = [Textform.kompakt("Dips sitzend eigengewicht"): "Dips sitzend"]
        #expect(Uebungsname.echterName("Dips sitzend eigengewicht", katalog: Self.katalog, gelernt: gelernt)?.uebung == "Dips sitzend")
    }

    @Test("Deine Eingaben von Hand landen über die Schreibweisen bei der echten Übung")
    func synonyme() throws {
        let k = [KatalogUebung(uebung: "Latziehen", synonyme: ["Lattzug"]),
                 KatalogUebung(uebung: "Klimmzüge", synonyme: ["Klimmzug"]),
                 KatalogUebung(uebung: "Rudern am Kabel", synonyme: ["Rudern"]),
                 KatalogUebung(uebung: "Dips sitzend", synonyme: ["Dips sitzend eigengewicht"])]
        for (getippt, echt) in [("Lattzug", "Latziehen"), ("klimmzug", "Klimmzüge"), ("Rudern", "Rudern am Kabel"),
                                ("Dips sitzend eigengewicht", "Dips sitzend")] {
            #expect(Uebungsname.echterName(getippt, katalog: k, gelernt: [:])?.uebung == echt)
        }
        let json = #"{"uebung":"Latziehen","synonyme":["Lattzug"]}"#
        #expect(try JSONDecoder().decode(KatalogUebung.self, from: Data(json.utf8)).synonyme == ["Lattzug"])
    }

    @Test("Tippfehler werden vorgeschlagen, Fremdes nicht")
    func meintestDu() {
        let k = [KatalogUebung(uebung: "Latziehen"), KatalogUebung(uebung: "Beinpresse"), KatalogUebung(uebung: "Bankdrücken")]
        #expect(Uebungsname.aehnliche("Latzihen", katalog: k).first?.uebung == "Latziehen")
        #expect(Uebungsname.aehnliche("Beinprese", katalog: k).first?.uebung == "Beinpresse")
        #expect(Uebungsname.aehnliche("Kniebeuge", katalog: k).isEmpty)
    }

    @Test("Pulslücke: gestrichelt mit Schätzung, echte Werte bleiben echt, sehr lange Lücken bleiben leer")
    func pulsLuecke() {
        let p = [BandPulsPunkt(minute: 360, puls: 110), BandPulsPunkt(minute: 365, puls: 113),
                 BandPulsPunkt(minute: 515, puls: 109), BandPulsPunkt(minute: 1000, puls: 80)]
        #expect(BandRechnung.pulsLuecken(p).map(\.von.minute) == [365])
        let mitte = BandRechnung.pulsAn(minute: 440, p)
        #expect(mitte?.geschaetzt == true && mitte?.punkt.puls == 111)
        #expect(BandRechnung.pulsAn(minute: 361, p)?.geschaetzt == false)
        #expect(BandRechnung.pulsAn(minute: 760, p)?.geschaetzt == false)
    }

    @Test("Wasser lässt die offene Übung offen, auch nach dem Zurücknehmen")
    func wasser() throws {
        let tmp = try TempOrdner()
        let d = UserDefaults(suiteName: "wasser-\(UUID().uuidString)")!
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
        let foto = try k.neuerText("Gerät", art: .training)
        let o = k.training.starteUebung(fuer: foto.id)
        let w = try k.wasserEintragen()
        #expect(w.artVermutung == .getraenk && w.notiz == "Wasser 0,5 l")
        _ = try k.loesche(w.id)
        #expect(k.training.offeneUebung()?.traegerId == o.traegerId)
    }
}
