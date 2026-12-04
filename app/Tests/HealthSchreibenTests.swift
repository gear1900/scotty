import Foundation
import Testing
@testable import Scotty

/// Gespieltes Health zum Schreiben: merkt sich alles, kann bei Bedarf scheitern.
final class FakeSchreiber: HealthSchreiber, @unchecked Sendable {
    private let sperre = NSLock()
    private var _proben: [HealthProbe] = []
    private var _geloescht: [String] = []
    private var _scheitern: Bool
    init(scheitern: Bool = false) { _scheitern = scheitern }
    var verfuegbar: Bool { true }
    var proben: [HealthProbe] { sperre.withLock { _proben } }
    var geloescht: [String] { sperre.withLock { _geloescht } }
    func scheitern(_ an: Bool) { sperre.withLock { _scheitern = an } }
    func schreibErlaubnisAnfragen() async throws -> Bool { true }
    func schreibe(_ probe: HealthProbe) async throws {
        try sperre.withLock {
            if _scheitern { throw URLError(.cannotConnectToHost) }
            _proben.append(probe)
        }
    }
    func loesche(kennung: String) async throws {
        try sperre.withLock {
            if _scheitern { throw URLError(.cannotConnectToHost) }
            _geloescht.append(kennung)
        }
    }
}

/// Gespielte Quelle, die den Schreiber mitbringt und Waagenwerte anderer Apps kennt (F13).
final class SchreibQuelle: GesundheitsQuelle, @unchecked Sendable {
    let schreiber: HealthSchreiber?
    private let sperre = NSLock()
    private var _fremde = FremdeWaagenwerte()
    init(_ s: HealthSchreiber?) { schreiber = s }
    var verfuegbar: Bool { true }
    var fremde: FremdeWaagenwerte {
        get { sperre.withLock { _fremde } }
        set { sperre.withLock { _fremde = newValue } }
    }
    func schonGefragt() async -> Bool { true }
    func erlaubnisAnfragen() async throws {}
    func lese(von: Date, bis: Date, kalender: Calendar) async throws -> GesundheitsRohdaten { GesundheitsRohdaten() }
    func fremdeWaagenwerte(von: Date, bis: Date) async throws -> FremdeWaagenwerte {
        let f = fremde
        return FremdeWaagenwerte(gewicht: f.gewicht.filter { $0 >= von && $0 <= bis },
                                 koerperfett: f.koerperfett.filter { $0 >= von && $0 <= bis })
    }
}

@Suite("Apple Health schreiben: Rechnung")
struct HealthSchreibRechnungTests {
    static let jetzt = Date(timeIntervalSince1970: 1_800_000_000)

    static func auswertung(_ e: Eintrag, art: Art = .essen, posten: [GeraetPosten], revision: Int? = nil) -> GeraetAuswertung {
        GeraetAuswertung(eintragId: e.id, revision: revision ?? e.revision, art: art, weg: .text, posten: posten,
                         sicherheit: "mittel", beschreibung: "Test", modell: "test", sekunden: 1)
    }

    static let brot = GeraetPosten(name: "Brot", menge: 100, kcal: 250, eiweissG: 8, kohlenhydrateG: 48, fettG: 2, quelle: .nutzer)
    static let wasser = GeraetPosten(name: "Wasser", menge: 500, einheit: "ml", kcal: 0, istGetraenk: true, quelle: .nutzer)
    static let tee = GeraetPosten(name: "Schwarztee", menge: 250, einheit: "ml", kcal: 2, koffeinMg: 40, istGetraenk: true, quelle: .nutzer)
    static let cola = GeraetPosten(name: "Cola", menge: 330, einheit: "ml", kcal: 139, kohlenhydrateG: 35, koffeinMg: 33,
                                   istGetraenk: true, quelle: .nutzer)

    @Test("Essen: Summe der Posten, Zeitpunkt = Aufnahmezeit, Kennung und Revision stehen drin")
    func essenAbbildung() throws {
        let e = Eintrag(id: "abc", revision: 3, aufgenommen: Self.jetzt.addingTimeInterval(-600), artVermutung: .essen)
        let soll = HealthSchreibRechnung.soll(eintraege: [e], auswertungen: [e.id: Self.auswertung(e, posten: [Self.brot, Self.brot])],
                                              waage: [], jetzt: Self.jetzt)
        let w = try #require(soll.wuensche.first)
        #expect(soll.wuensche.count == 1)
        #expect(w.kennung == "scotty.essen.abc" && w.revision == 3 && w.zeit == e.aufgenommen)
        guard case .mahlzeit(let m) = w.inhalt else { Issue.record("keine Mahlzeit"); return }
        #expect(m.kcal == 500 && m.eiweissG == 16 && m.kohlenhydrateG == 96 && m.fettG == 4)
        #expect(m.koffeinMg == nil && m.wasserMl == nil)
    }

    @Test("Wasser nur aus Getränken ohne nennenswerte kcal; Koffein immer; Cola zählt nicht als Wasser")
    func wasserUndKoffein() {
        let a = Self.auswertung(Eintrag(aufgenommen: Self.jetzt, artVermutung: .getraenk), art: .getraenk,
                                posten: [Self.wasser, Self.tee, Self.cola])
        let m = HealthSchreibRechnung.mahlzeit(a)
        #expect(m?.wasserMl == 750)
        #expect(m?.koffeinMg == 73)
        #expect(m?.kcal == 141)
    }

    @Test("Training, Befinden und leere Auswertungen ergeben nichts")
    func nichts() {
        let e = Eintrag(aufgenommen: Self.jetzt, artVermutung: .training)
        #expect(HealthSchreibRechnung.mahlzeit(Self.auswertung(e, art: .training, posten: [Self.brot])) == nil)
        #expect(HealthSchreibRechnung.mahlzeit(Self.auswertung(e, posten: [])) == nil)
    }

    @Test("Auswertung für eine ältere Revision wartet: weder schreiben noch löschen")
    func alteAuswertung() {
        let e = Eintrag(id: "x", revision: 2, aufgenommen: Self.jetzt, artVermutung: .essen)
        let soll = HealthSchreibRechnung.soll(eintraege: [e], auswertungen: [e.id: Self.auswertung(e, posten: [Self.brot], revision: 1)],
                                              waage: [], jetzt: Self.jetzt)
        #expect(soll.wuensche.isEmpty && soll.entfernt.isEmpty)
    }

    @Test("Neu: schreiben; unverändert: nichts; neue Revision oder anderer Inhalt: ersetzen mit höherer Version")
    func ersetzen() throws {
        var e = Eintrag(id: "abc", revision: 1, aufgenommen: Self.jetzt, artVermutung: .essen)
        func soll(_ posten: [GeraetPosten]) -> HealthSoll {
            HealthSchreibRechnung.soll(eintraege: [e], auswertungen: [e.id: Self.auswertung(e, posten: posten)], waage: [], jetzt: Self.jetzt)
        }
        let erste = HealthSchreibRechnung.abgleich(soll: soll([Self.brot]), zuletzt: [:])
        guard case .schreiben(let p1) = try #require(erste.first) else { Issue.record("kein Schreiben"); return }
        #expect(erste.count == 1 && p1.version == 1 && !p1.ersetzt)
        var stand = [p1.kennung: HealthGeschrieben(version: p1.version, zeit: p1.zeit, inhalt: p1.inhalt)]
        #expect(HealthSchreibRechnung.abgleich(soll: soll([Self.brot]), zuletzt: stand).isEmpty)

        // Menge geändert, Revision gleich: Version zählt trotzdem hoch.
        let zweite = HealthSchreibRechnung.abgleich(soll: soll([Self.brot, Self.brot]), zuletzt: stand)
        guard case .schreiben(let p2) = try #require(zweite.first) else { Issue.record("kein Schreiben"); return }
        #expect(p2.ersetzt && p2.version == 2)

        // Neue Revision des Eintrags: Version = Revision.
        stand = [p1.kennung: HealthGeschrieben(version: 1, zeit: p1.zeit, inhalt: p1.inhalt)]
        e.revision = 5
        let dritte = HealthSchreibRechnung.abgleich(soll: soll([Self.cola]), zuletzt: stand)
        guard case .schreiben(let p3) = try #require(dritte.first) else { Issue.record("kein Schreiben"); return }
        #expect(p3.ersetzt && p3.version == 5)
    }

    @Test("Essen: älter als 30 Tage wird beim Einschalten nicht nachgeschrieben, ein gelöschtes altes wird trotzdem entfernt")
    func essenNurDreissigTage() {
        let alt = Self.jetzt.addingTimeInterval(-31 * 86_400)
        let frisch = Eintrag(id: "frisch", aufgenommen: Self.jetzt.addingTimeInterval(-29 * 86_400), artVermutung: .essen)
        let alter = Eintrag(id: "alter", aufgenommen: alt, artVermutung: .essen)
        var weg = Eintrag(id: "weg", aufgenommen: alt, artVermutung: .essen); weg.geloescht = true
        let soll = HealthSchreibRechnung.soll(
            eintraege: [frisch, alter, weg],
            auswertungen: [frisch.id: Self.auswertung(frisch, posten: [Self.brot]), alter.id: Self.auswertung(alter, posten: [Self.brot])],
            waage: [], jetzt: Self.jetzt)
        #expect(soll.wuensche.map(\.kennung) == ["scotty.essen.frisch"])
        #expect(soll.entfernt == ["scotty.essen.weg"])
    }

    @Test("Health bekommt dieselben kcal wie der Tagesstand: Rückmeldung, doppeltes Foto, später Rest (F10)")
    func wieDerTagesstand() throws {
        let k = GeraeteZentraleTests.kalender
        func z(_ h: Int, _ m: Int = 0) -> Date { GeraeteZentraleTests.zeit(26, h, m) }
        let teller = Eintrag(id: "teller", aufgenommen: z(12), artVermutung: .essen)
        let nochmal = Eintrag(id: "nochmal", aufgenommen: z(12, 5), artVermutung: .essen)   // derselbe Teller noch einmal
        var rest = Eintrag(id: "rest", aufgenommen: z(12, 40), artVermutung: .essen)
        rest.restZu = teller.id
        let kaffee = Eintrag(id: "kaffee", aufgenommen: z(15), artVermutung: .getraenk)
        let schnitzel = GeraetPosten(name: "Schnitzel", menge: 200, kcal: 500, eiweissG: 40, quelle: .tabelle)
        let pommes = GeraetPosten(name: "Pommes", menge: 150, kcal: 450, eiweissG: 5, quelle: .tabelle)
        let uebrig = GeraetPosten(name: "Rest: Pommes", menge: -50, kcal: -150, eiweissG: -2, quelle: .claude)
        let latte = GeraetPosten(name: "Latte macchiato", menge: 300, einheit: "ml", kcal: 160, koffeinMg: 80,
                                 istGetraenk: true, quelle: .nutzer)
        let eingabe = ZentraleEingabe(
            eintraege: [teller, nochmal, rest, kaffee],
            auswertungen: [teller.id: Self.auswertung(teller, posten: [schnitzel, pommes]),
                           nochmal.id: Self.auswertung(nochmal, posten: [schnitzel, pommes]),
                           rest.id: Self.auswertung(rest, posten: [uebrig]),
                           kaffee.id: Self.auswertung(kaffee, art: .getraenk, posten: [Self.tee])],
            // Eine eigene KI sagt: kein Tee, ein Latte macchiato („immer übernehmen“ ist an).
            rueckmeldungen: [Rueckmeldung(erzeugt: z(16), quelle: "KI", eintraege: [
                RueckmeldungEintrag(eintragId: kaffee.id, revision: 1, art: .getraenk, posten: [latte])])],
            immerUebernehmen: true)
        let stand = GeraeteZentrale.rechne(eingabe, jetzt: z(20), kalender: k)
        let soll = HealthSchreibRechnung.soll(eingabe: eingabe, waage: [], jetzt: z(20))

        func kcal(_ w: HealthWunsch) -> Double { if case .mahlzeit(let m) = w.inhalt { m.kcal ?? 0 } else { 0 } }
        #expect(soll.wuensche.map(\.kennung) == ["scotty.essen.kaffee", "scotty.essen.teller"])
        #expect(soll.wuensche.map(kcal) == [160, 800])   // Latte statt Tee; Teller 950 minus Rest 150
        #expect(soll.wuensche.map(kcal).reduce(0, +) == stand.heute?.kcal)
        #expect(soll.entfernt.isSuperset(of: ["scotty.essen.nochmal", "scotty.essen.rest"]))
        // Gegenprobe, so rechnete Health vorher (jede Auswertung der App für sich): 950 + 950 + 2 = 1.902 kcal.
        let vorher = [teller, nochmal, kaffee].compactMap { eingabe.auswertungen[$0.id].flatMap(HealthSchreibRechnung.mahlzeit)?.kcal }
        #expect(vorher.reduce(0, +) == 1902 && stand.heute?.kcal == 960)
    }

    @Test("Gelöschter Eintrag oder Auswertung ohne Essen löscht die Probe; unbekannte Einträge bleiben stehen")
    func loeschen() {
        let inhalt = HealthInhalt.mahlzeit(HealthMahlzeit(kcal: 100))
        let alt = HealthGeschrieben(version: 1, zeit: Self.jetzt, inhalt: inhalt)
        let stand = ["scotty.essen.weg": alt, "scotty.essen.umgedeutet": alt, "scotty.essen.altes": alt]
        var weg = Eintrag(id: "weg", aufgenommen: Self.jetzt, artVermutung: .essen); weg.geloescht = true
        let umgedeutet = Eintrag(id: "umgedeutet", aufgenommen: Self.jetzt, artVermutung: .essen)
        let soll = HealthSchreibRechnung.soll(
            eintraege: [weg, umgedeutet],
            auswertungen: [umgedeutet.id: Self.auswertung(umgedeutet, art: .training, posten: [])], waage: [], jetzt: Self.jetzt)
        let aktionen = HealthSchreibRechnung.abgleich(soll: soll, zuletzt: stand)
        #expect(aktionen == [.loeschen(kennung: "scotty.essen.umgedeutet"), .loeschen(kennung: "scotty.essen.weg")])
    }

    @Test("Waage: Gewicht und Körperfett; Werte aus Health werden nicht zurückgeschrieben")
    func waage() throws {
        let zeit = Self.jetzt.addingTimeInterval(-3600)
        let eigene = WaagenWert(zeit: zeit, gewichtKg: 76.4, koerperfettProzent: 18.5)
        let ausHealth = WaagenWert(zeit: zeit.addingTimeInterval(-86_400), gewichtKg: 77.0, koerperfettProzent: 19, ausHealth: true)
        let soll = HealthSchreibRechnung.soll(eintraege: [], auswertungen: [:], waage: [ausHealth, eigene], jetzt: Self.jetzt)
        #expect(soll.wuensche.count == 2)
        let t = Int(zeit.timeIntervalSince1970)
        let gewicht = try #require(soll.wuensche.first { $0.kennung == "scotty.gewicht.\(t)" })
        let fett = try #require(soll.wuensche.first { $0.kennung == "scotty.koerperfett.\(t)" })
        #expect(gewicht.inhalt == .gewicht(kg: 76.4))
        #expect(fett.inhalt == .koerperfett(anteil: 0.185))
        #expect(!soll.wuensche.contains { $0.zeit == ausHealth.zeit })
    }

    @Test("F13: Hat Health ±5 min schon Gewicht bzw. Körperfett aus einer anderen Quelle, schreibt Scotty keins")
    func waageFremd() {
        let zeit = Self.jetzt.addingTimeInterval(-3600)
        let w = WaagenWert(zeit: zeit, gewichtKg: 76.4, koerperfettProzent: 18.5)
        let t = Int(zeit.timeIntervalSince1970)
        func kennungen(_ f: FremdeWaagenwerte) -> [String] {
            HealthSchreibRechnung.soll(eintraege: [], auswertungen: [:], waage: [w], fremde: f, jetzt: Self.jetzt)
                .wuensche.map(\.kennung)
        }
        #expect(kennungen(FremdeWaagenwerte()) == ["scotty.gewicht.\(t)", "scotty.koerperfett.\(t)"])
        // Renpho-App schrieb Gewicht und Fett 4:59 min früher bzw. 5 min später: nichts von Scotty.
        #expect(kennungen(FremdeWaagenwerte(gewicht: [zeit.addingTimeInterval(-299)],
                                            koerperfett: [zeit.addingTimeInterval(300)])).isEmpty)
        // Nur Gewicht fremd: Scotty schreibt das Körperfett.
        #expect(kennungen(FremdeWaagenwerte(gewicht: [zeit])) == ["scotty.koerperfett.\(t)"])
        // 5:01 min daneben ist eine andere Messung.
        #expect(kennungen(FremdeWaagenwerte(gewicht: [zeit.addingTimeInterval(301)])).count == 2)
        // Schon geschrieben, und dann kommt der Wert der anderen App: Scotty nimmt seinen wieder heraus.
        let g = HealthGeschrieben(version: 1, zeit: zeit, inhalt: .gewicht(kg: 76.4))
        let soll = HealthSchreibRechnung.soll(eintraege: [], auswertungen: [:], waage: [w],
                                              fremde: FremdeWaagenwerte(gewicht: [zeit.addingTimeInterval(20)]),
                                              jetzt: Self.jetzt)
        #expect(HealthSchreibRechnung.abgleich(soll: soll, zuletzt: ["scotty.gewicht.\(t)": g])
                == [.schreiben(HealthProbe(kennung: "scotty.koerperfett.\(t)", version: 1, zeit: zeit,
                                           inhalt: .koerperfett(anteil: 0.185), ersetzt: false)),
                    .loeschen(kennung: "scotty.gewicht.\(t)")])
    }

    @Test("Waage: ältere als 30 Tage werden nicht neu geschrieben, aber auch nicht gelöscht; gelöschte Messung verschwindet")
    func waageFenster() {
        let alt = Self.jetzt.addingTimeInterval(-40 * 86_400)
        let gelöscht = Self.jetzt.addingTimeInterval(-2 * 86_400)
        let behalten = WaagenWert(zeit: alt, gewichtKg: 78)
        let kennungAlt = "scotty.gewicht.\(Int(alt.timeIntervalSince1970))"
        let kennungWeg = "scotty.gewicht.\(Int(gelöscht.timeIntervalSince1970))"
        let g = HealthGeschrieben(version: 1, zeit: alt, inhalt: .gewicht(kg: 78))
        let soll = HealthSchreibRechnung.soll(eintraege: [], auswertungen: [:], waage: [behalten], jetzt: Self.jetzt)
        let a = HealthSchreibRechnung.abgleich(soll: soll, zuletzt: [kennungAlt: g, kennungWeg: g])
        #expect(a == [.loeschen(kennung: kennungWeg)])
    }
}

@MainActor
@Suite("Apple Health schreiben: Ablauf")
struct HealthSchreibenAblaufTests {
    func kern(_ tmp: TempOrdner, schreiber: FakeSchreiber?, an: Bool) throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.health.\(UUID().uuidString)"))
        let e = Einstellungen(speicher: d)
        e.betriebsart = .allein
        e.erinnerungenAn = false
        e.healthSchreiben = an
        return ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: e, gesundheitsQuelle: SchreibQuelle(schreiber))
    }

    func essen(_ k: ScottyKern, _ posten: [GeraetPosten]) throws -> Eintrag {
        let e = try k.neuerText("Test", art: .essen)
        k.schreibeAuswertung(HealthSchreibRechnungTests.auswertung(e, posten: posten))
        return e
    }

    @Test("Standard ist aus")
    func standardAus() throws {
        let d = try #require(UserDefaults(suiteName: "scotty.health.\(UUID().uuidString)"))
        #expect(Einstellungen(speicher: d).healthSchreiben == false)
    }

    @Test("Schalter aus: nichts wird geschrieben")
    func schalterAus() async throws {
        let tmp = TempOrdner(); let s = FakeSchreiber()
        let k = try kern(tmp, schreiber: s, an: false)
        _ = try essen(k, [HealthSchreibRechnungTests.brot])
        await k.consumerLauf()
        #expect(s.proben.isEmpty && s.geloescht.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: HealthSchreibDatei(basisOrdner: k.basisOrdner).datei.path))
    }

    @Test("Eintrag wird geschrieben, bei Änderung ersetzt, beim Löschen aus Health gelöscht")
    func schreibenErsetzenLoeschen() async throws {
        let tmp = TempOrdner(); let s = FakeSchreiber()
        let k = try kern(tmp, schreiber: s, an: true)
        let e = try essen(k, [HealthSchreibRechnungTests.brot])
        await k.healthSchreiben()
        #expect(s.proben.count == 1 && s.proben[0].kennung == "scotty.essen.\(e.id)" && !s.proben[0].ersetzt)
        await k.healthSchreiben()
        #expect(s.proben.count == 1)   // nichts Neues

        let neu = try k.speicher.setzeImStudio(true, fuer: e.id)   // neue Revision
        k.schreibeAuswertung(HealthSchreibRechnungTests.auswertung(neu, posten: [HealthSchreibRechnungTests.cola]))
        await k.healthSchreiben()
        #expect(s.proben.count == 2 && s.proben[1].ersetzt && s.proben[1].version == neu.revision)

        _ = try k.loesche(e.id)
        await k.healthSchreiben()
        #expect(s.geloescht == ["scotty.essen.\(e.id)"])
        await k.healthSchreiben()
        #expect(s.geloescht.count == 1)   // schon weg
    }

    @Test("Scheitert Health, wird beim nächsten Durchgang neu versucht")
    func fehlerNeuVersuchen() async throws {
        let tmp = TempOrdner(); let s = FakeSchreiber(scheitern: true)
        let k = try kern(tmp, schreiber: s, an: true)
        _ = try essen(k, [HealthSchreibRechnungTests.brot])
        await k.healthSchreiben()
        #expect(s.proben.isEmpty)
        s.scheitern(false)
        await k.healthSchreiben()
        #expect(s.proben.count == 1)
    }

    @Test("F13: Gewicht der Waage geht nicht nach Health, wenn die gespielte Quelle dort schon eins der Renpho-App hat")
    func waageNichtDoppelt() async throws {
        let tmp = TempOrdner(); let s = FakeSchreiber()
        let d = try #require(UserDefaults(suiteName: "scotty.health.\(UUID().uuidString)"))
        let e = Einstellungen(speicher: d)
        e.betriebsart = .allein
        e.erinnerungenAn = false
        e.healthSchreiben = true
        let quelle = SchreibQuelle(s)
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: e, gesundheitsQuelle: quelle)
        let jetzt = Zeitgeber.jetzt
        let morgens = Date(timeIntervalSince1970: (jetzt.timeIntervalSince1970 - 3 * 3600).rounded(.down))
        let gestern = morgens.addingTimeInterval(-86_400)
        k.waage.aufnehmen(WaagenErgebnis(zeit: gestern, gewichtKg: 77.1))
        k.waage.aufnehmen(WaagenErgebnis(zeit: morgens, gewichtKg: 76.8))
        // Die Renpho-App hat heute früh (2 min daneben) schon gewogen, gestern nicht.
        quelle.fremde = FremdeWaagenwerte(gewicht: [morgens.addingTimeInterval(120)])
        await k.healthSchreiben(jetzt: jetzt)
        #expect(s.proben.map(\.kennung) == ["scotty.gewicht.\(Int(gestern.timeIntervalSince1970))"])
        // Kommt der Wert der Renpho-App erst später: Scotty löscht seinen eigenen wieder.
        quelle.fremde = FremdeWaagenwerte(gewicht: [morgens.addingTimeInterval(120), gestern.addingTimeInterval(-60)])
        await k.healthSchreiben(jetzt: jetzt)
        #expect(s.geloescht == ["scotty.gewicht.\(Int(gestern.timeIntervalSince1970))"])
    }

    @Test("Ohne Schreiber (kein Health) passiert nichts")
    func ohneSchreiber() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp, schreiber: nil, an: true)
        _ = try essen(k, [HealthSchreibRechnungTests.brot])
        await k.healthSchreiben()
        #expect(!k.gesundheit.kannSchreiben)
    }
}

import HealthKit

@Suite("Apple Health: Freigabe")
struct HealthFreigabeTests {
    @Test("Keine Korrelation in der Freigabe-Anfrage (HealthKit bricht sonst ab), Schritte sind dabei")
    func keineKorrelation() {
        #expect(!HealthKitSchreiber.schreibtypen.contains { $0 is HKCorrelationType })
        #expect(HealthKitSchreiber.schreibtypen.contains(HKQuantityType(.stepCount)))
    }
}
