import Foundation
import Testing
@testable import Scotty

@Suite("Übersicht (Rechnungen)")
struct UebersichtTests {
    let k: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    func tag(_ text: String, _ h: Int = 12, _ m: Int = 0) -> Date {
        let d = VertragsZeit.tag(text, zone: k.timeZone)!
        return k.date(bySettingHour: h, minute: m, second: 0, of: d)!
    }

    @Test("Zieltexte: noch X, erreicht, über dem Ziel")
    func zieltexte() {
        #expect(UebersichtRechnung.zielText(wert: 1470, ziel: 2300, einheit: "kcal") == "noch 830 kcal bis zum Ziel")
        #expect(UebersichtRechnung.zielText(wert: 2300, ziel: 2300, einheit: "kcal") == "Ziel erreicht")
        #expect(UebersichtRechnung.zielText(wert: 2620, ziel: 2300, einheit: "kcal") == "320 kcal über dem Ziel")
        #expect(UebersichtRechnung.zielText(wert: 127, ziel: 125, einheit: "g", toleranz: 10) == "Ziel erreicht")
        #expect(UebersichtRechnung.zielText(wert: nil, ziel: 125, einheit: "g") == "noch 125 g bis zum Ziel")
        #expect(UebersichtRechnung.zielText(wert: 100, ziel: nil, einheit: "g") == "Kein Ziel festgelegt")
        #expect(UebersichtRechnung.koffeinText(wert: 160, grenze: 400) == "noch 240 mg bis zur Grenze")
        #expect(UebersichtRechnung.koffeinText(wert: 460, grenze: 400) == "60 mg über der Grenze")
        #expect(UebersichtRechnung.anteil(1470, ziel: 2300) > 0.63 && UebersichtRechnung.anteil(1470, ziel: 2300) < 0.64)
        #expect(UebersichtRechnung.anteil(3000, ziel: 2300) == 1)
        #expect(UebersichtRechnung.anteil(nil, ziel: 2300) == 0)
        #expect(UebersichtRechnung.liter(800) == "0,8")
        #expect(UebersichtRechnung.liter(2500) == "2,5")
    }

    @Test("Gleitendes 7-Tage-Mittel und Zeitraum")
    func mittel() {
        let punkte = [("2026-11-01", 80.0), ("2026-11-03", 79.0), ("2026-11-07", 78.0), ("2026-11-10", 77.0)]
            .map { UebersichtRechnung.Punkt(tag: tag($0.0, 0, 0), wert: $0.1) }
        let m = UebersichtRechnung.gleitendesMittel(punkte, tage: 7, kalender: k)
        #expect(m.map(\.wert) == [80, 79.5, 79, 77.5])
        let jetzt = tag("2026-11-18", 21, 0)
        let ab = UebersichtRechnung.beginn(.zweiWochen, jetzt: jetzt, kalender: k)
        #expect(VertragsZeit.tagText(ab, zone: k.timeZone) == "2026-11-05")
        let tage = (0..<30).map { i in
            TagesWerte(datum: VertragsZeit.tagText(k.date(byAdding: .day, value: -i, to: jetzt)!, zone: k.timeZone),
                       kcal: i == 3 ? nil : 2000)
        }
        let p = UebersichtRechnung.tageswerte(tage, wert: \.kcal, zeitraum: .zweiWochen, jetzt: jetzt, kalender: k)
        #expect(p.count == 13)
        #expect(p.first!.tag < p.last!.tag)
        #expect(UebersichtRechnung.schnitt([.init(tag: jetzt, wert: 500), .init(tag: ab, wert: 2000)], ohne: jetzt, kalender: k) == 2000)
    }

    @Test("Verlauf: Daten der Seite und Zeilen „Schnitt im Zeitraum“, Schlaf-Fußzeile (B10: seit 4.2 im Kern)")
    func verlauf() {
        let jetzt = Testzeit.jetzt   // Mo., 30.11.2026 14:30; zwei Wochen = ab 17.11.
        let k = Testzeit.kalender
        let stand = Stand(tage: [TagesWerte(datum: "2026-11-10", kcal: 9999, eiweissG: 999),
                                 TagesWerte(datum: "2026-11-28", kcal: 2400, eiweissG: 140),
                                 TagesWerte(datum: "2026-11-29", kcal: 2000, eiweissG: 120),
                                 TagesWerte(datum: "2026-11-30", kcal: 500, eiweissG: 30)])
        let schritte = [TagesWerte(datum: "2026-11-28", schritte: 6000), TagesWerte(datum: "2026-11-29", schritte: 8000),
                        TagesWerte(datum: "2026-11-30", schritte: 3000)]
        func nacht(_ datum: String, _ schlaf: Int?, hrv: Int? = nil, puls: Int? = nil) -> BandTag {
            var t = BandTag(datum: datum)
            t.schlafMin = schlaf; t.hrvMs = hrv; t.pulsNacht = puls
            return t
        }
        let band = [nacht("2026-11-29", 420, hrv: 45, puls: 52), nacht("2026-11-10", 400), nacht("2026-11-28", 480),
                    nacht("2026-11-20", 0, hrv: 0)]
        let messungen = [Gewichtsmessung(datum: "2026-11-01", kg: 85), Gewichtsmessung(datum: "2026-11-18", kg: 82),
                         Gewichtsmessung(datum: "2026-11-29", kg: 81.2)]
        let koerper = [KoerperTag(datum: "2026-11-18", gewichtKg: 82, fettProzent: 20, muskelProzent: 40),
                       KoerperTag(datum: "2026-11-29", gewichtKg: 81.2, fettProzent: 19, muskelProzent: 41)]
        let d = VerlaufRechnung.daten(zeitraum: .zweiWochen, stand: stand, schritteTage: schritte, bandTage: band,
                                      messungen: messungen, koerper: koerper,
                                      ziele: TagesZiele(kcal: 2300, eiweissG: 140, schritte: 10_000), bedarfMin: 480,
                                      jetzt: jetzt, kalender: k)
        #expect(d.hatInhalt && d.hatSchritte)
        #expect(d.kcal.map(\.wert) == [2400, 2000, 500] && d.schritte.map(\.wert) == [6000, 8000, 3000])
        // Band: ohne 0 und ohne Tage vor dem Zeitraum, älteste zuerst; die erste Nacht zählt auch davor.
        #expect(d.naechte.map(\.wert) == [480, 420] && d.hrv.map(\.wert) == [45] && d.nachtpuls.map(\.wert) == [52])
        #expect(d.ersteNacht.map { VertragsZeit.tagText($0, kalender: k) } == "2026-11-10")
        #expect(VerlaufRechnung.zeilen(d, jetzt: jetzt, kalender: k).map { "\($0.name): \($0.wert) | \($0.rechts)" } == [
            "Gewicht: −0,8 kg | seit 18. Nov.",
            "Muskeln: +0,5 kg | seit 18. Nov.",
            "Fett: −1,0 kg | seit 18. Nov.",
            "Kalorien: 2.200 kcal | Ziel 2.300",
            "Eiweiß: 130 g | Ziel 140",
            "Schritte: 7.000 | Ziel 10.000",
            "Schlaf: 7 h 30 min | Bedarf 8 h"])
        // Schlaf-Fußzeile nur, wenn das Band erst im Zeitraum beginnt.
        #expect(VerlaufRechnung.schlafFuss(ersteNacht: d.ersteNacht, zeitraum: .zweiWochen, jetzt: jetzt, kalender: k) == nil)
        #expect(VerlaufRechnung.schlafFuss(ersteNacht: tag("2026-11-20", 0, 0), zeitraum: .zweiWochen, jetzt: jetzt, kalender: k)
                == "Schlaf gibt es seit 20. Nov.")
        // Eine Messung, kein Ziel, ohne Band und Stand.
        let wenig = VerlaufRechnung.daten(zeitraum: .zweiWochen, stand: Stand(tage: [TagesWerte(datum: "2026-11-29", kcal: 1800)]),
                                          schritteTage: [], bandTage: [], messungen: [messungen[2]], koerper: [],
                                          ziele: TagesZiele(), bedarfMin: 480, jetzt: jetzt, kalender: k)
        #expect(VerlaufRechnung.zeilen(wenig, jetzt: jetzt, kalender: k).map { "\($0.name): \($0.wert) | \($0.rechts)" } == [
            "Gewicht: 81,2 kg | eine Messung", "Kalorien: 1.800 kcal | kein Ziel"])
        let leer = VerlaufRechnung.daten(zeitraum: .dreiMonate, stand: nil, schritteTage: [], bandTage: [], messungen: [],
                                         koerper: [], ziele: TagesZiele(), bedarfMin: 480, jetzt: jetzt, kalender: k)
        #expect(!leer.hatInhalt && VerlaufRechnung.zeilen(leer, jetzt: jetzt, kalender: k).isEmpty)
        #expect(VerlaufRechnung.mitVorzeichen(0.02) == "±0,0 kg")
    }

    @Test("Plan: erledigt aus heutigen Einträgen, Groß/Klein egal, Gelöschtes zählt nicht")
    func plan() {
        let jetzt = tag("2026-11-18", 19)
        let plan = TagesPlan(titel: "Brust", uebungen: [
            PlanUebung(uebung: "Bankdrücken", saetze: 5, wiederholungen: 8, gewichtKg: 52.5),
            PlanUebung(uebung: "Dips", saetze: 4, wiederholungen: 12, gewichtKg: 0),
            PlanUebung(uebung: "Schrägbankdrücken", saetze: 4, wiederholungen: 10, gewichtKg: 37.5)])
        var bank = Eintrag(aufgenommen: tag("2026-11-18", 18), artVermutung: .training)
        bank.training = TrainingsAngabe(uebung: "bankdrücken ", uebungQuelle: .nutzer, saetze: [Satz(gewichtKg: 52.5, wiederholungen: 8)])
        var dipsGestern = Eintrag(aufgenommen: tag("2026-11-17", 18), artVermutung: .training)
        dipsGestern.training = TrainingsAngabe(uebung: "Dips", uebungQuelle: .nutzer, saetze: [Satz(gewichtKg: 0, wiederholungen: 12)])
        var schraegGeloescht = Eintrag(aufgenommen: tag("2026-11-18", 18, 30), artVermutung: .training)
        schraegGeloescht.training = TrainingsAngabe(uebung: "Schrägbankdrücken", uebungQuelle: .plan, saetze: [Satz(gewichtKg: 37.5, wiederholungen: 10)])
        schraegGeloescht.geloescht = true
        let s = UebersichtRechnung.planStatus(plan, eintraege: [bank, dipsGestern, schraegGeloescht], am: jetzt, kalender: k)
        #expect(s.map { $0.erledigt != nil } == [true, false, false])
        #expect(UebersichtRechnung.planText(plan.uebungen[0]) == "5 × 8 mit 52,5 kg")
        #expect(UebersichtRechnung.planText(plan.uebungen[1]) == "4 × 12 mit Körpergewicht")
        #expect(UebersichtRechnung.planText(PlanUebung(uebung: "X")) == "ohne Vorgabe")
    }

    @Test("Echtes Training zählt statt Plan: beide Supersatz-Übungen, Vorschlag weg nach 30 Minuten")
    func echtesTraining() {
        let k = Calendar(identifier: .gregorian)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let plan = TagesPlan(titel: "Brust", uebungen: [PlanUebung(uebung: "Bankdrücken"), PlanUebung(uebung: "Butterfly")])
        var e = Eintrag(aufgenommen: start, geaendert: start, artVermutung: .training)
        e.training = TrainingsAngabe(uebung: "Bankdrücken", uebungQuelle: .plan, saetze: [Satz(gewichtKg: 40, wiederholungen: 10)],
                                     zweite: ZweiteUebungAngabe(art: .supersatz, uebung: "Fliegendekurzhantel", uebungQuelle: .nutzer,
                                                                saetze: [Satz(gewichtKg: 5, wiederholungen: 12)]))
        let name: (String?) -> String? = { $0 == "Fliegendekurzhantel" ? "Fliegende Kurzhantel" : $0 }
        let waehrend = UebersichtRechnung.tagesTraining(plan: plan, eintraege: [e], einheiten: [], name: name,
                                                        jetzt: start.addingTimeInterval(600), kalender: k)
        #expect(waehrend.gemacht.map(\.uebung) == ["Bankdrücken", "Fliegende Kurzhantel"])
        #expect(waehrend.laeuft && waehrend.offen.map(\.uebung) == ["Butterfly"])
        let danach = UebersichtRechnung.tagesTraining(plan: plan, eintraege: [e], einheiten: [], name: name,
                                                      jetzt: start.addingTimeInterval(1900), kalender: k)
        #expect(!danach.laeuft && danach.offen.isEmpty && danach.gemacht.count == 2)
    }

    @Test("Übungen: Bestwert, Körpergewicht, Volumen")
    func uebungen() {
        let u = UebungsStand(uebung: "Bankdrücken", verlauf: [
            VerlaufsPunkt(datum: "2026-11-01", bestesGewichtKg: 50, besteWiederholungen: 6, volumenKg: 1500),
            VerlaufsPunkt(datum: "2026-11-04", bestesGewichtKg: 50, besteWiederholungen: 8, volumenKg: 2000),
            VerlaufsPunkt(datum: "2026-11-06", bestesGewichtKg: 47.5, besteWiederholungen: 10, volumenKg: 2375)])
        #expect(UebersichtRechnung.bester(u)?.datum == "2026-11-04")
        #expect(UebersichtRechnung.bestText(UebersichtRechnung.bester(u)) == "50 kg × 8")
        #expect(!UebersichtRechnung.istKoerpergewicht(u))
        let klimm = UebungsStand(uebung: "Klimmzüge", verlauf: [VerlaufsPunkt(datum: "2026-11-01", bestesGewichtKg: 0, besteWiederholungen: 7, volumenKg: 0)])
        #expect(UebersichtRechnung.istKoerpergewicht(klimm))
        #expect(UebersichtRechnung.bestText(UebersichtRechnung.bester(klimm)) == "7 Wiederholungen")
        #expect([Satz(gewichtKg: 50, wiederholungen: 8), Satz(gewichtKg: 50, wiederholungen: 6)].volumenKg == 700)
    }

    @Test("Gewichtspunkte und eigene Einträge einer Übung (B10: seit 4.2 im Kern)")
    func gewichtUndEigene() {
        let m = [Gewichtsmessung(datum: "2026-11-28", kg: 81.2), Gewichtsmessung(datum: "2026-11-20", kg: 82),
                 Gewichtsmessung(datum: "2026-11-25", kg: nil), Gewichtsmessung(datum: "kein Tag", kg: 80)]
        let p = UebersichtRechnung.gewichtsPunkte(m)
        #expect(p.map(\.wert) == [82, 81.2])
        #expect(p.map { VertragsZeit.tagText($0.tag, zone: k.timeZone) } == ["2026-11-20", "2026-11-28"])

        func training(_ id: String, _ zeit: Date, _ uebung: String, saetze: Int, geloescht: Bool = false) -> Eintrag {
            var e = Eintrag(id: id, aufgenommen: zeit, artVermutung: .training)
            e.training = TrainingsAngabe(uebung: uebung, uebungQuelle: .nutzer,
                                         saetze: Array(repeating: Satz(gewichtKg: 50, wiederholungen: 8), count: saetze))
            e.geloescht = geloescht
            return e
        }
        let eintraege = [training("alt", tag("2026-11-16", 18), "Bankdrücken", saetze: 3),
                         training("neu", tag("2026-11-18", 18), "bankdrücken ", saetze: 2),
                         training("leer", tag("2026-11-19", 18), "Bankdrücken", saetze: 0),
                         training("weg", tag("2026-11-20", 18), "Bankdrücken", saetze: 1, geloescht: true),
                         training("dips", tag("2026-11-21", 18), "Dips", saetze: 3),
                         Eintrag(id: "essen", aufgenommen: tag("2026-11-22"), artVermutung: .essen)]
        #expect(UebersichtRechnung.eigeneEinheiten("Bankdrücken", eintraege: eintraege).map(\.id) == ["neu", "alt"])
    }

    @Test("Leistungen einer Übung: wartende eigene Einträge, Einheiten mit Block, letzte Einheit nur ohne Einheit (B10)")
    func leistungen() {
        let s = [Satz(gewichtKg: 50, wiederholungen: 8)]
        var wartend = Eintrag(id: "w", aufgenommen: tag("2026-11-30", 13), artVermutung: .training)
        wartend.training = TrainingsAngabe(uebung: "Bankdrücken", uebungQuelle: .nutzer, saetze: s + s)
        var fertig = Eintrag(id: "f", aufgenommen: tag("2026-11-27", 18), artVermutung: .training)
        fertig.training = TrainingsAngabe(uebung: "Bankdrücken", uebungQuelle: .nutzer, saetze: s)
        let brust = Einheit(datum: "2026-11-27", titel: "Brust", uebungen: [
            EinheitsUebung(uebung: "Bankdrücken", saetze: s, uhrzeit: "18:00", verbund: .supersatz, partner: "Butterfly"),
            EinheitsUebung(uebung: "Butterfly", saetze: s, uhrzeit: "18:00")])
        let ohneSaetze = Einheit(datum: "2026-11-25", titel: nil, uebungen: [EinheitsUebung(uebung: "bankdrücken", saetze: [])])
        let andere = Einheit(datum: "2026-11-23", titel: nil, uebungen: [EinheitsUebung(uebung: "Dips", saetze: s)])
        let l = UebersichtRechnung.leistungen("Bankdrücken", eintraege: [fertig, wartend], wartet: { $0.id == "w" },
                                              einheiten: [andere, ohneSaetze, brust],
                                              letzte: LetzteEinheit(datum: "2026-11-20", saetze: s), kalender: k)
        #expect(l.map(\.id) == ["eintrag-w", "einheit-\(brust.id)", "letzte-2026-11-20"])
        #expect(l.map(\.wartet) == [true, false, false] && l.map(\.saetze.count) == [2, 1, 1])
        #expect(l[0].ziel == .eintrag("w") && l[0].zeit == tag("2026-11-30", 13))
        #expect(l[1].ziel == .block(einheit: brust.id, block: "Bankdrücken+Butterfly"))
        #expect(l[1].zeit == VertragsZeit.tag("2026-11-27") && l[2].ziel == nil)
        // Steht die letzte Einheit schon als Einheit in der Auswertung, kommt sie nicht doppelt.
        let einmal = UebersichtRechnung.leistungen("Bankdrücken", eintraege: [], wartet: { _ in false }, einheiten: [brust],
                                                   letzte: LetzteEinheit(datum: "2026-11-27", saetze: s), kalender: k)
        #expect(einmal.map(\.id) == ["einheit-\(brust.id)"])
    }

    @Test("Nächstes Training: heute vor der Uhrzeit, sonst nächster Trainingstag")
    func naechstes() {
        let mi = tag("2026-11-18", 17)   // Mittwoch
        let a = UebersichtRechnung.naechstesTraining(tage: [2, 4, 6], beginnMinuten: 18 * 60, jetzt: mi, kalender: k)
        #expect(a == tag("2026-11-18", 18))
        let b = UebersichtRechnung.naechstesTraining(tage: [2, 4, 6], beginnMinuten: 18 * 60, jetzt: tag("2026-11-18", 19), kalender: k)
        #expect(b == tag("2026-11-20", 18))
        #expect(UebersichtRechnung.naechstesTraining(tage: [], beginnMinuten: 0, jetzt: mi, kalender: k) == nil)
    }

    @Test("Einträge nach Tagen, Überschriften, wartende Einträge")
    func eintraege() {
        let jetzt = tag("2026-11-18", 21)
        let a = Eintrag(id: "a", aufgenommen: tag("2026-11-18", 9), artVermutung: .getraenk)
        let b = Eintrag(id: "b", aufgenommen: tag("2026-11-18", 12), artVermutung: .essen)
        let c = Eintrag(id: "c", aufgenommen: tag("2026-11-16", 18), artVermutung: .training)
        var d = Eintrag(id: "d", aufgenommen: tag("2026-11-17", 8), artVermutung: .waage)
        d.geloescht = true
        let g = UebersichtRechnung.nachTagen([a, c, d, b], kalender: k)
        #expect(g.count == 2)
        #expect(g[0].eintraege.map(\.id) == ["b", "a"])
        #expect(UebersichtRechnung.tagTitel(g[0].tag, jetzt: jetzt, kalender: k) == "Heute")
        #expect(UebersichtRechnung.tagTitel(tag("2026-11-17"), jetzt: jetzt, kalender: k) == "Gestern")
        #expect(UebersichtRechnung.tagTitel(g[1].tag, jetzt: jetzt, kalender: k) == "Montag, 16. November")
        let stand = Stand(verarbeitet: [Verarbeitet(id: "a", revision: 1, art: .getraenk, ergebnis: "Kaffee")])
        #expect(EintragsStatus.wartend([a, b, c, d], status: { stand.status(fuer: $0) }) == 2)
        #expect(EintragsStatus.wartend([a, b], status: { _ in .wartet }) == 2)
        #expect(UebersichtRechnung.wartendText(0) == "Alle Fotos sind ausgewertet")
        #expect(UebersichtRechnung.wartendText(1) == "1 Foto wartet auf Auswertung")
        #expect(UebersichtRechnung.wartendText(3) == "3 Fotos warten auf Auswertung")
        var t = c
        t.training = TrainingsAngabe(uebung: "Dips", uebungQuelle: .nutzer, saetze: Array(repeating: Satz(gewichtKg: 0, wiederholungen: 10), count: 4))
        #expect(UebersichtRechnung.kurzinfo(t) == "Dips · 4 × 10 mit Körpergewicht")
        var n = a
        n.notiz = "  "
        #expect(UebersichtRechnung.kurzinfo(n) == nil)
    }

    @Test("Eintrag im Detail: Abschnittskopf „Text“ bzw. „Notiz“ ohne Klammern (F23)")
    @MainActor
    func notizKopf() {
        let foto = Eintrag(id: "f", aufgenommen: tag("2026-11-18"), artVermutung: .essen)
        let text = Eintrag(id: "t", aufgenommen: tag("2026-11-18"), artVermutung: .sonstiges, notiz: "Riegel", mitFoto: false)
        #expect(EintragDetail.notizKopf(foto) == "Notiz")
        #expect(EintragDetail.notizKopf(text) == "Text")
    }

    @Test("Demo-Stand der Übersicht: vertragsgemäß, 9 Übungen, mehrere Wochen")
    @MainActor
    func demo() throws {
        let s = UebersichtDemo.stand()
        let wieder = try JSONFormat.dekodierer(.vertrag).decode(Stand.self, from: JSONFormat.kodierer(.vertrag).encode(s))
        #expect(wieder.training.uebungen.count == 9)
        #expect(wieder.training.uebungen.allSatisfy { $0.verlauf.count >= 6 })
        #expect(wieder.training.einheiten.count == 10)
        #expect(wieder.training.planHeute?.uebungen.count == 3)
        #expect(wieder.tage.count == 90)
        #expect(wieder.verarbeitet.count == 4 + 10 + 1)   // + Text-Eintrag ohne Foto (A5)
        let ids = Set(UebersichtDemo.weitereEintraege(jetzt: Testzeit.jetzt).map(\.id))
        #expect(ids.count == 11)
        #expect(ids.allSatisfy { UUID(uuidString: $0) != nil && $0 == $0.lowercased() })
    }
}

@MainActor
@Suite("Demo-Rundgang")
struct DemoRundgangTests {
    @Test("Jedes Ziel des Bildschirm-Rundgangs ist der App bekannt, keins doppelt")
    func zieleBekannt() {
        let unbekannt = DemoModus.rundgang.filter { !DemoStart.kennt($0) }
        #expect(unbekannt.isEmpty, "unbekannt: \(unbekannt)")
        #expect(Set(DemoModus.rundgang).count == DemoModus.rundgang.count)
        #expect(!DemoStart.kennt("gibt-es-nicht") && !DemoStart.kennt("heute-unbekannt"))
    }

    @Test("-demo-zeit stellt die Uhr nur im Demo-Modus; Ortszeit, Sekunden und Zone werden gelesen")
    func demoZeit() {
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        let echt = Testzeit.um("2026-12-03 09:00")
        let v = Zeitgeber.versatz(argumente: ["Scotty", "-demo", "heute", "-demo-zeit", "2026-11-30T14:30"],
                                  umgebung: [:], echt: echt, zone: berlin)
        #expect(echt.addingTimeInterval(v) == Testzeit.um("2026-11-30 14:30"))
        #expect(Zeitgeber.versatz(argumente: ["Scotty", "-demo-zeit", "2026-11-30T14:30"], umgebung: [:], echt: echt,
                                  zone: berlin) == 0)
        #expect(DemoModus.festeZeit(argumente: ["Scotty", "-demo", "heute", "-demo-zeit", "2026-11-30T14:30"]))
        #expect(!DemoModus.festeZeit(argumente: ["Scotty", "-demo", "heute"]))
        #expect(Zeitgeber.zeitpunkt("2026-11-30T23:59:30", zone: berlin) == Testzeit.um("2026-11-30 23:59:30"))
        #expect(Zeitgeber.zeitpunkt("2026-11-30T14:30:00+01:00") == Testzeit.um("2026-11-30 14:30"))
        #expect(Zeitgeber.zeitpunkt("2026-02-30T10:00", zone: berlin) == nil)
        #expect(Zeitgeber.zeitpunkt("heute", zone: berlin) == nil)
        let k = Testzeit.kalender
        #expect(k.istHeute(Testzeit.um("2026-11-30 00:01"), jetzt: Testzeit.um("2026-11-30 23:59")))
        #expect(k.istGestern(Testzeit.um("2026-11-30 23:59"), jetzt: Testzeit.um("2026-12-01 00:01")))
        #expect(k.istMorgen(Testzeit.um("2026-12-01 00:01"), jetzt: Testzeit.um("2026-11-30 23:59")))
    }

    @Test("Uhr des Kerns im Testlauf steht fest (Schema: SCOTTY_JETZT, Mitternachtslauf: TEST_RUNNER_SCOTTY_JETZT)")
    func uhrDesTestlaufs() {
        // `pruefen.sh` zeigt diese Zeile hinter den Mitternachtsläufen: Beleg, dass die Uhr wirklich verstellt war.
        print("Uhr des Kerns im Testlauf: \(VertragsZeit.text(Zeitgeber.jetzt, zone: Testzeit.zone))")
        #expect(Zeitgeber.versatz != 0)
    }

    @Test("Bereit-Marke: Die App schreibt sie dorthin, wo der Rundgang auf sie wartet (F25)")
    func bereitMarke() throws {
        let datei = DemoModus.bereitDatei
        defer { try? FileManager.default.removeItem(at: datei) }
        try? FileManager.default.removeItem(at: datei)
        DemoModus.bereitMelden("heute")
        #expect(try String(contentsOf: datei, encoding: .utf8) == "heute")
        #expect(datei.path.hasSuffix("/Library/Application Support/Demo/demo-bereit"))
        let skript = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("werkzeuge/bildschirme.sh")
        if let text = try? String(contentsOf: skript, encoding: .utf8) {
            #expect(text.contains("/Library/Application Support/Demo/demo-bereit"))
        }
    }

    @Test("Mahlzeit-Demo: drei Fotos im Stand, Rest negativ, zwei unsichere für die Durchsicht")
    func mahlzeit() {
        let jetzt = Testzeit.jetzt
        let s = DemoMahlzeit.stand(DemoDaten.stand(jetzt: jetzt, kalender: Testzeit.kalender), jetzt: jetzt)
        let ids = s.heute?.mahlzeiten.compactMap(\.eintragId) ?? []
        #expect(DemoMahlzeit.ids.allSatisfy(ids.contains))
        #expect(s.heute?.mahlzeiten.first { $0.eintragId == DemoMahlzeit.restId }?.kcal ?? 0 < 0)
        let a = DemoMahlzeit.auswertungen(teller: jetzt)
        #expect(a.filter { $0.claude?.unsicher == true }.map(\.eintragId) == DemoMahlzeit.unsicher)
        #expect(a.first { $0.eintragId == DemoMahlzeit.nachschlagId }?.claude?.weggelassen?.isEmpty == false)
    }
}
