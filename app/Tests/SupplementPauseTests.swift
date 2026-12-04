import Foundation
import Testing
@testable import Scotty

/// F16 (Entscheide 2.12. und 4.12.): Supplement-Erinnerung ohne Spam. Vor 18 Uhr „Genommen“, „Heute Abend (19 Uhr)“,
/// „Aussetzen …“; ab 18 Uhr „Genommen“, „Um 21 Uhr“, „Morgen früh“, „Aussetzen …“.
/// Feste Uhr: Montag, 30.11.2026, Europe/Berlin (`Testzeit`).
@Suite("Supplement-Pause")
struct SupplementPauseTests {
    let k = Testzeit.kalender
    func um(_ text: String) -> Date { Testzeit.um(text) }

    let kreatin = ErinnerungsSupplement(name: "Kreatin", dosis: "5 g", ab: 8, stuendlich: false)
    let kreatinStuendlich = ErinnerungsSupplement(name: "Kreatin", dosis: "5 g", ab: 8, stuendlich: true)

    func lage(_ s: ErinnerungsSupplement, pause: SupplementPause = SupplementPause(), tag: String = "2026-11-30")
        -> ErinnerungsLage {
        var l = ErinnerungsLage.nurSupplements(tag: tag, [SupplementLage(s)], pause: pause)
        l.trinkenMl = 2500
        return l
    }

    func supplementZeiten(_ l: ErinnerungsLage, ab: String, zustand: ErinnerungsZustand = ErinnerungsZustand()) -> [Date] {
        ErinnerungsPlan.plane(lage: l, zustand: zustand, jetzt: um(ab), kalender: k, vorlauf: 0, mitAbendbericht: false)
            .filter { $0.art == .supplement }.map(\.zeit)
    }

    @Test("Heute Abend (19 Uhr): bis 19 Uhr nichts, dann einmal neu, auch beim einmal täglichen Supplement")
    func heuteAbend() {
        var z = ErinnerungsZustand()
        z.verbuchen(.supplement, zeit: um("2026-11-30 08:00"), kalender: k, namen: ["Kreatin"])
        // Ohne Pause kommt das tägliche heute nicht wieder.
        #expect(supplementZeiten(lage(kreatin), ab: "2026-11-30 09:10", zustand: z).isEmpty)
        // „Heute Abend“ um 9:10: um 19 Uhr genau eine.
        let abends = SupplementPause(spaeterAb: SupplementPause.heuteAbend(jetzt: um("2026-11-30 09:10"), kalender: k))
        #expect(abends.spaeterAb == um("2026-11-30 19:00"))
        #expect(supplementZeiten(lage(kreatin, pause: abends), ab: "2026-11-30 09:10", zustand: z) == [um("2026-11-30 19:00")])
        // Stündlich: ab 19 Uhr im gewohnten Takt (alle 50 Minuten bis zur Ruhezeit), vorher keine.
        var zs = ErinnerungsZustand()
        zs.verbuchen(.supplement, zeit: um("2026-11-30 09:00"), kalender: k, namen: ["Kreatin"])
        #expect(supplementZeiten(lage(kreatinStuendlich, pause: abends), ab: "2026-11-30 09:10", zustand: zs)
                == [um("2026-11-30 19:00"), um("2026-11-30 19:50"), um("2026-11-30 20:40")])
        // Genommen: dann auch abends nichts.
        var genommen = lage(kreatin, pause: abends)
        genommen.supplementGenommen = true
        #expect(supplementZeiten(genommen, ab: "2026-11-30 09:10", zustand: z).isEmpty)
        // Gilt nur für den Tag: Am nächsten Morgen wie immer um 8.
        #expect(supplementZeiten(lage(kreatin, pause: abends, tag: "2026-12-01"), ab: "2026-12-01 06:00")
                == [um("2026-12-01 08:00")])
    }

    @Test("Heute Abend: 19 Uhr wie auf dem Knopf; erst nach 19 Uhr getippt eine Stunde später, höchstens 21 Uhr")
    func abendZeit() {
        #expect(SupplementPause.heuteAbend(jetzt: um("2026-11-30 09:10"), kalender: k) == um("2026-11-30 19:00"))
        #expect(SupplementPause.heuteAbend(jetzt: um("2026-11-30 18:30"), kalender: k) == um("2026-11-30 19:00"))
        #expect(SupplementPause.heuteAbend(jetzt: um("2026-11-30 19:30"), kalender: k) == um("2026-11-30 20:30"))
        #expect(SupplementPause.heuteAbend(jetzt: um("2026-11-30 20:30"), kalender: k) == um("2026-11-30 21:00"))
    }

    @Test("Knöpfe nach Uhrzeit: 17:59 Tag, 18:00 Abend, 21:00 Nacht; beim Planen gewählt")
    func kategorien() {
        #expect(SupplementKnopf.kategorie(um: um("2026-11-30 17:59"), kalender: k) == .tag)
        #expect(SupplementKnopf.kategorie(um: um("2026-11-30 18:00"), kalender: k) == .abend)
        #expect(SupplementKnopf.kategorie(um: um("2026-11-30 20:59"), kalender: k) == .abend)
        #expect(SupplementKnopf.kategorie(um: um("2026-11-30 21:00"), kalender: k) == .nacht)
        #expect(SupplementKnopf.kategorie(um: um("2026-11-30 08:00"), kalender: k) == .tag)
        // Beim Planen: ein Supplement ab 17 Uhr, einmal 17:59, einmal 18:00 fällig.
        let ab17 = ErinnerungsSupplement(name: "Zink", ab: 17)
        func geplant(_ jetzt: String) -> [GeplanteErinnerung] {
            ErinnerungsPlan.plane(lage: lage(ab17), zustand: ErinnerungsZustand(), jetzt: um(jetzt), kalender: k, vorlauf: 0,
                                  mitAbendbericht: false)
        }
        let frueh = geplant("2026-11-30 17:58:30")
        #expect(frueh.map(\.zeit) == [um("2026-11-30 17:59")])
        #expect(frueh.map(\.knoepfe) == [.tag])
        let spaet = geplant("2026-11-30 17:59:30")
        #expect(spaet.map(\.zeit) == [um("2026-11-30 18:00")])
        #expect(spaet.map(\.knoepfe) == [.abend])
        // Andere Arten haben keine Knöpfe.
        var durstig = lage(kreatin)
        durstig.trinkenMl = 300
        let trinken = ErinnerungsPlan.plane(lage: durstig, zustand: ErinnerungsZustand(), jetzt: um("2026-11-30 14:00"),
                                            kalender: k, vorlauf: 0, mitAbendbericht: false).filter { $0.art == .trinken }
        #expect(!trinken.isEmpty && trinken.allSatisfy { $0.knoepfe == nil })
    }

    @Test("Um 21 Uhr: bis dahin nichts, um 21 Uhr genau eine (auch in der Ruhezeit), ohne „Um 21 Uhr“ darauf")
    func um21() {
        #expect(SupplementPause.um21(jetzt: um("2026-11-30 20:10"), kalender: k) == um("2026-11-30 21:00"))
        #expect(SupplementPause.um21(jetzt: um("2026-11-30 21:00"), kalender: k) == nil)
        let pause = SupplementPause(spaeterAb: um("2026-11-30 21:00"))
        var z = ErinnerungsZustand()
        z.verbuchen(.supplement, zeit: um("2026-11-30 20:00"), kalender: k, namen: ["Kreatin"])
        let p = ErinnerungsPlan.plane(lage: lage(kreatinStuendlich, pause: pause), zustand: z, jetzt: um("2026-11-30 20:10"),
                                      kalender: k, vorlauf: 0, mitAbendbericht: false)
        #expect(p.map(\.zeit) == [um("2026-11-30 21:00")])
        #expect(p.map(\.knoepfe) == [.nacht])
        #expect(!SupplementKnopf.Kategorie.nacht.knoepfe.contains(.um21))
        #expect(pause.text(jetzt: um("2026-11-30 20:10"), kalender: k) == "Heute um 21:00 wieder")
        // Ohne Bestellung bleibt es bei der Ruhezeit ab 21 Uhr: das stündliche kam um 20:00, um 20:50 noch eins.
        #expect(supplementZeiten(lage(kreatinStuendlich), ab: "2026-11-30 20:10", zustand: z) == [um("2026-11-30 20:50")])
        // Schon genommen: auch um 21 Uhr nichts.
        var genommen = lage(kreatinStuendlich, pause: pause)
        genommen.supplementGenommen = true
        #expect(ErinnerungsPlan.plane(lage: genommen, zustand: z, jetzt: um("2026-11-30 20:10"), kalender: k, vorlauf: 0,
                                      mitAbendbericht: false).isEmpty)
    }

    @Test("Morgen früh: heute ausgesetzt, morgen um 8 Uhr, auch beim Supplement, das sonst abends kommt")
    func morgenFrueh() async {
        let magnesium = ErinnerungsSupplement(name: "Magnesium", ab: 20)
        let morgen = SupplementPause.morgenFrueh(jetzt: um("2026-11-30 20:05"), kalender: k)
        #expect(morgen == um("2026-12-01 08:00"))
        let pause = SupplementPause(bisTag: "2026-11-30", frueh: morgen, fruehNamen: ["Magnesium"])
        #expect(pause.ausgesetzt(tag: "2026-11-30") && !pause.ausgesetzt(tag: "2026-12-01"))
        #expect(pause.text(jetzt: um("2026-11-30 20:05"), kalender: k) == "Ausgesetzt, morgen um 08:00 wieder")
        // Heute nichts mehr, morgen um 8 Uhr (statt 20 Uhr) genau eine.
        let p = await ErinnerungsPlan.gesamt(lage: lage(magnesium, pause: pause), zustand: ErinnerungsZustand(),
                                             voraus: [magnesium], abendbericht: nil, jetzt: um("2026-11-30 20:05"),
                                             kalender: k)
        #expect(p.filter { $0.art == .supplement }.map(\.zeit) == [um("2026-12-01 08:00"), um("2026-12-02 20:00")])
        #expect(p.first { $0.art == .supplement }?.knoepfe == .tag)
        // Nur die genannten: Ein anderes Abend-Supplement bleibt bei 20 Uhr.
        let zink = ErinnerungsSupplement(name: "Zink", ab: 20)
        #expect(pause.ab(fuer: zink, am: um("2026-12-01 09:00"), kalender: k) == 20)
        #expect(pause.ab(fuer: magnesium, am: um("2026-12-01 09:00"), kalender: k) == 8)
        #expect(pause.ab(fuer: magnesium, am: um("2026-12-02 09:00"), kalender: k) == 20)
        // Ohne Namen gilt es für alle; danach räumt `aktuell` es weg.
        #expect(SupplementPause(frueh: morgen).ab(fuer: zink, am: um("2026-12-01 09:00"), kalender: k) == 8)
        #expect(pause.aktuell(jetzt: um("2026-12-01 12:00"), kalender: k) == SupplementPause(frueh: morgen, fruehNamen: ["Magnesium"]))
        #expect(pause.aktuell(jetzt: um("2026-12-02 07:00"), kalender: k).leer)
    }

    @Test("Aussetzen: an ausgesetzten Tagen keine Erinnerung, auch nicht vorausgeplant; danach wieder")
    func aussetzen() {
        let pause = SupplementPause(bisTag: "2026-12-01")
        #expect(pause.ausgesetzt(tag: "2026-11-30") && pause.ausgesetzt(tag: "2026-12-01"))
        #expect(!pause.ausgesetzt(tag: "2026-12-02"))
        #expect(supplementZeiten(lage(kreatin, pause: pause), ab: "2026-11-30 07:00").isEmpty)
        #expect(ErinnerungsRegeln.pruefen(lage: lage(kreatin, pause: pause), zustand: ErinnerungsZustand(),
                                          jetzt: um("2026-11-30 09:00"), kalender: k).faellig.isEmpty)
        #expect(ErinnerungsRegeln.bedingungen(jetzt: um("2026-11-30 09:00"), lage: lage(kreatin, pause: pause),
                                              kalender: k)[.supplement] == nil)
        // Die Vorausplanung (morgen, übermorgen) lässt den ausgesetzten Tag aus.
        let voraus = ErinnerungsPlan.planeVoraus(supplements: [kreatin], zustand: ErinnerungsZustand(),
                                                 jetzt: um("2026-11-30 15:00"), kalender: k, pause: pause)
        #expect(voraus.map(\.datum) == ["2026-12-02"])
    }

    @Test("Aussetzen über den ganzen Plan: Abendbericht und andere Erinnerungen bleiben")
    func gesamt() async {
        var l = lage(kreatin, pause: SupplementPause(bisTag: "2026-12-06"))
        l.trinkenMl = 300
        let p = await ErinnerungsPlan.gesamt(lage: l, zustand: ErinnerungsZustand(), voraus: [kreatin], abendbericht: nil,
                                             jetzt: um("2026-11-30 07:00"), kalender: k)
        #expect(!p.contains { $0.art == .supplement })
        #expect(p.contains { $0.art == .trinken } && p.contains { $0.art == .abendbericht })
    }

    @Test("Auswahl: Nur heute, Bis Montag (Do bis Sa), 3 Tage, Eine Woche; gleiche Enden nur einmal")
    func auswahl() {
        func liste(_ tag: String) -> [String] {
            SupplementPause.auswahl(jetzt: um("\(tag) 10:00"), kalender: k).map { "\($0.titel) \($0.bisTag)" }
        }
        // Montag
        #expect(liste("2026-11-30") == ["Nur heute 2026-11-30", "3 Tage 2026-12-02", "Eine Woche 2026-12-06"])
        // Donnerstag: übers Wochenende bis einschließlich Sonntag
        #expect(liste("2026-12-03") == ["Nur heute 2026-12-03", "Bis Montag 2026-12-06", "3 Tage 2026-12-05",
                                        "Eine Woche 2026-12-09"])
        // Freitag: „3 Tage“ endet auch am Sonntag
        #expect(liste("2026-12-04") == ["Nur heute 2026-12-04", "Bis Montag 2026-12-06", "Eine Woche 2026-12-10"])
        // Samstag
        #expect(liste("2026-12-05") == ["Nur heute 2026-12-05", "Bis Montag 2026-12-06", "3 Tage 2026-12-07",
                                        "Eine Woche 2026-12-11"])
        // Sonntag: „Bis Montag“ wäre „Nur heute“
        #expect(liste("2026-12-06") == ["Nur heute 2026-12-06", "3 Tage 2026-12-08", "Eine Woche 2026-12-12"])
    }

    @Test("Zeile in der App: ab wann Scotty wieder erinnert; abgelaufene Pausen fallen weg")
    func text() {
        let jetzt = um("2026-11-30 10:00")
        #expect(SupplementPause(bisTag: "2026-11-30").text(jetzt: jetzt, kalender: k) == "Ausgesetzt, ab morgen wieder")
        #expect(SupplementPause(bisTag: "2026-12-02").text(jetzt: jetzt, kalender: k) == "Ausgesetzt, ab Donnerstag wieder")
        // Eine Woche: Der Wochentag allein wäre mehrdeutig (heute ist auch Montag), darum mit Datum.
        #expect(SupplementPause(bisTag: "2026-12-06").text(jetzt: jetzt, kalender: k)
                == "Ausgesetzt, ab \(Formate.tagKurz(um("2026-12-07 00:00"))) wieder")
        #expect(SupplementPause(spaeterAb: um("2026-11-30 19:00")).text(jetzt: jetzt, kalender: k) == "Heute ab 19:00 wieder")
        #expect(SupplementPause(spaeterAb: um("2026-11-30 19:00")).text(jetzt: um("2026-11-30 19:00"), kalender: k) == nil)
        #expect(SupplementPause(bisTag: "2026-11-29").text(jetzt: jetzt, kalender: k) == nil)
        #expect(SupplementPause().text(jetzt: jetzt, kalender: k) == nil)
        // Aufräumen: Gestriges und Vergangenes weg, Laufendes bleibt.
        let alt = SupplementPause(bisTag: "2026-11-29", spaeterAb: um("2026-11-29 19:00"))
        #expect(alt.aktuell(jetzt: jetzt, kalender: k).leer)
        let laeuft = SupplementPause(bisTag: "2026-12-01", spaeterAb: um("2026-11-30 19:00"))
        #expect(laeuft.aktuell(jetzt: jetzt, kalender: k) == laeuft)
    }

    @Test("Knöpfe der Mitteilung: vor 18 Uhr drei, ab 18 Uhr vier; nur „Aussetzen …“ öffnet Scotty")
    func knoepfe() {
        func titel(_ k: SupplementKnopf.Kategorie) -> [String] { k.knoepfe.map(\.titel) }
        #expect(titel(.tag) == ["Genommen", "Heute Abend (19 Uhr)", "Aussetzen …"])
        #expect(titel(.abend) == ["Genommen", "Um 21 Uhr", "Morgen früh", "Aussetzen …"])
        #expect(titel(.nacht) == ["Genommen", "Morgen früh", "Aussetzen …"])
        #expect(SupplementKnopf.allCases.filter(\.oeffnetApp) == [.aussetzen])
        #expect(Set(SupplementKnopf.allCases.map(\.rawValue)).count == SupplementKnopf.allCases.count)
        #expect(Set(SupplementKnopf.Kategorie.allCases.map(\.rawValue)).count == 3)
    }
}

@MainActor
@Suite("Supplement-Pause im Kern")
struct SupplementPauseKernTests {
    func kern(_ tmp: TempOrdner, _ d: UserDefaults) -> ScottyKern {
        let e = Einstellungen(speicher: d)
        e.betriebsart = .allein
        e.supplements = [ErinnerungsSupplement(name: "Kreatin", dosis: "5 g", ab: 8, stuendlich: true),
                         ErinnerungsSupplement(name: "Magnesium", ab: 20)]
        return ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: e)
    }

    @Test("Genommen hakt die Supplements der Mitteilung ab, je einmal")
    func genommen() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.pause.\(UUID().uuidString)"))
        let k = kern(tmp, d)
        let jetzt = Zeitgeber.jetzt
        await k.supplementeAbhaken(["Kreatin"], jetzt: jetzt)
        await k.supplementeAbhaken(["Kreatin"], jetzt: jetzt)
        #expect(k.speicher.eintraege.map(\.notiz) == ["Kreatin 5 g"])
        // Ohne Namen: alle offenen.
        await k.supplementeAbhaken([], jetzt: jetzt)
        #expect(Set(k.speicher.eintraege.map(\.notiz)) == ["Kreatin 5 g", "Magnesium"])
        #expect(k.speicher.eintraege.allSatisfy { $0.artVermutung == .supplement })
    }

    @Test("Heute Abend, Aussetzen und Wieder erinnern landen in den Einstellungen und bleiben nach einem Neustart")
    func einstellungen() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.pause.\(UUID().uuidString)"))
        let k = kern(tmp, d)
        let kal = Testzeit.kalender
        await k.supplementHeuteAbend(jetzt: Testzeit.um("2026-11-30 09:10"), kalender: kal)
        #expect(k.einstellungen.supplementPause == SupplementPause(spaeterAb: Testzeit.um("2026-11-30 19:00")))
        #expect(k.supplementPauseText(jetzt: Testzeit.um("2026-11-30 09:10"), kalender: kal) == "Heute ab 19:00 wieder")
        #expect(!k.supplementeHeuteAusgesetzt(jetzt: Testzeit.um("2026-11-30 09:10"), kalender: kal))

        k.supplementAussetzen(bis: "2026-12-02")
        #expect(Einstellungen(speicher: d).supplementPause == SupplementPause(bisTag: "2026-12-02"))
        #expect(k.supplementeHeuteAusgesetzt(jetzt: Testzeit.um("2026-12-02 12:00"), kalender: kal))
        #expect(!k.supplementeHeuteAusgesetzt(jetzt: Testzeit.um("2026-12-03 08:00"), kalender: kal))

        // „Um 21 Uhr“ und „Morgen früh“ (Entscheid 4.12.).
        await k.supplementUm21(jetzt: Testzeit.um("2026-12-03 20:10"), kalender: kal)
        #expect(k.einstellungen.supplementPause.spaeterAb == Testzeit.um("2026-12-03 21:00"))
        await k.supplementMorgenFrueh(["Magnesium"], jetzt: Testzeit.um("2026-12-03 20:15"), kalender: kal)
        #expect(Einstellungen(speicher: d).supplementPause
                == SupplementPause(bisTag: "2026-12-03", spaeterAb: Testzeit.um("2026-12-03 21:00"),
                                   frueh: Testzeit.um("2026-12-04 08:00"), fruehNamen: ["Magnesium"]))
        #expect(k.supplementeHeuteAusgesetzt(jetzt: Testzeit.um("2026-12-03 20:15"), kalender: kal))

        k.supplementAussetzen(bis: nil)
        #expect(k.einstellungen.supplementPause.leer)
        #expect(d.data(forKey: "supplementPause") == nil)
    }
}
