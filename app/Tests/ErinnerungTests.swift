import Foundation
import Testing
@testable import Scotty

/// Erinnerungen ohne Server: Regeln (1:1 aus `erinnerung.py`), Vorausplanung, Abendbericht.
/// Donnerstag, 26.11.2026, Europe/Berlin.
@Suite("Erinnerungen")
struct ErinnerungTests {
    let k: Calendar = {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return k
    }()

    func zeit(_ stunde: Int, _ minute: Int = 0, tag: Int = 26) -> Date {
        k.date(from: DateComponents(year: 2026, month: 11, day: tag, hour: stunde, minute: minute))!
    }

    /// Ein Tag, an dem schon etwas eingetragen ist und sonst nichts zu tun ist.
    func lage(_ aendern: (inout ErinnerungsLage) -> Void = { _ in }) -> ErinnerungsLage {
        var l = ErinnerungsLage(tag: "2026-11-26", trinkenMl: 2500, irgendeinEintrag: true)
        aendern(&l)
        return l
    }

    func faellig(_ l: ErinnerungsLage, _ stunde: Int, _ minute: Int = 0, zustand: ErinnerungsZustand = ErinnerungsZustand())
        -> [ErinnerungsArt] {
        ErinnerungsRegeln.pruefen(lage: l, zustand: zustand, jetzt: zeit(stunde, minute), kalender: k).faellig.map(\.art)
    }

    func gesendet(_ arten: [(ErinnerungsArt, Int, Int)]) -> ErinnerungsZustand {
        var z = ErinnerungsZustand()
        for (a, h, m) in arten { z.verbuchen(a, zeit: zeit(h, m), kalender: k) }
        return z
    }

    // MARK: Regeln

    @Test("Kreatin: ab der Uhrzeit, solange nicht genommen")
    func kreatin() {
        let offen = lage { $0.supplement = .kreatin }
        #expect(faellig(offen, 9) == [.supplement])
        #expect(faellig(offen, 7, 59).isEmpty)
        #expect(faellig(lage { $0.supplement = .kreatin; $0.supplementGenommen = true }, 9).isEmpty)
        // Ohne Stündlich kommt es nur einmal am Tag.
        #expect(faellig(offen, 12, zustand: gesendet([(.supplement, 9, 0)])).isEmpty)
        let text = ErinnerungsRegeln.pruefen(lage: offen, zustand: .init(), jetzt: zeit(9), kalender: k).faellig[0].text
        #expect(text.contains("Kreatin") && text.contains("5 g"))
    }

    @Test("Supplement stündlich: frühestens nach 50 Minuten wieder, mit anderem Text")
    func supplementStuendlich() {
        let l = lage { $0.supplement = ErinnerungsSupplement(name: "Kreatin", dosis: "5 g", ab: 8, stuendlich: true) }
        let z = gesendet([(.supplement, 9, 0)])
        #expect(faellig(l, 9, 49, zustand: z).isEmpty)
        #expect(faellig(l, 9, 50, zustand: z) == [.supplement])
        let text = ErinnerungsRegeln.pruefen(lage: l, zustand: z, jetzt: zeit(9, 50), kalender: k).faellig[0].text
        #expect(text == "Kreatin fehlt heute noch (5 g).")
    }

    @Test("Hinweis: ab 08:00, einmal am Tag, zählt nicht zum Deckel")
    func hinweis() {
        let l = lage { $0.hinweis = "Heute locker." }
        #expect(faellig(l, 8) == [.hinweis])
        #expect(faellig(l, 7, 59).isEmpty)
        #expect(faellig(l, 12, zustand: gesendet([(.hinweis, 8, 0)])).isEmpty)
        let p = ErinnerungsRegeln.pruefen(lage: l, zustand: gesendet([(.hinweis, 8, 0)]), jetzt: zeit(9), kalender: k)
        #expect(p.nochMoeglich == 3)
    }

    @Test("Trinken: 15 Uhr unter 1000 ml, 19 Uhr unter 1800 ml (Ziel 2500)")
    func trinken() {
        #expect(faellig(lage { $0.trinkenMl = 999 }, 15) == [.trinken])
        #expect(faellig(lage { $0.trinkenMl = 1000 }, 15).isEmpty)
        #expect(faellig(lage { $0.trinkenMl = 0 }, 14, 59).isEmpty)
        #expect(faellig(lage { $0.trinkenMl = 1799 }, 19) == [.trinken])
        #expect(faellig(lage { $0.trinkenMl = 1800 }, 19).isEmpty)
        let text = ErinnerungsRegeln.pruefen(lage: lage { $0.trinkenMl = 300 }, zustand: .init(), jetzt: zeit(15), kalender: k)
            .faellig[0].text
        #expect(text == "Erst 0,3 l getrunken. Ein großes Glas Wasser?")
    }

    @Test("Essen: nach 5 Stunden ohne Essen und zu wenig kcal")
    func essen() {
        let l = lage { $0.kcalZiel = 2500; $0.kcal = 400; $0.letztesEssen = zeit(9) }
        #expect(faellig(l, 14) == [.essen])
        #expect(faellig(l, 13, 59).isEmpty)
        #expect(faellig(lage { $0.kcalZiel = 2500; $0.kcal = 800; $0.letztesEssen = zeit(9) }, 14).isEmpty)
        #expect(faellig(l, 20).isEmpty)
        // Ohne Essen heute zählt der Tag ab 08:00: 13:00.
        #expect(faellig(lage { $0.kcalZiel = 2500 }, 13) == [.essen])
        // Eintrag nach 08:00 zählt, einer davor nicht.
        #expect(faellig(lage { $0.kcalZiel = 2500; $0.letztesEssen = zeit(7) }, 13) == [.essen])
    }

    @Test("Essen: beim Abnehmen (höchstens) nie")
    func essenAbnehmen() {
        let l = lage { $0.kcalZiel = 1800; $0.kcalArt = .hoechstens; $0.letztesEssen = zeit(8, 30) }
        #expect(faellig(l, 15).isEmpty)
        #expect(faellig(lage { $0.kcalZiel = 1800; $0.kcalArt = .bereich; $0.letztesEssen = zeit(8, 30) }, 15) == [.essen])
    }

    @Test("Training: Trainingstag ab 10 Uhr ohne Eintrag")
    func training() {
        let l = lage { $0.trainingstag = "Push" }
        #expect(faellig(l, 10) == [.training])
        #expect(faellig(l, 9, 59).isEmpty)
        #expect(faellig(lage { $0.trainingstag = "Push"; $0.trainingEingetragen = true }, 10).isEmpty)
        #expect(faellig(lage(), 10).isEmpty)
        let text = ErinnerungsRegeln.pruefen(lage: l, zustand: .init(), jetzt: zeit(10), kalender: k).faellig[0].text
        #expect(text.contains("Push"))
    }

    @Test("Nichts heute: ab 14 Uhr gar kein Eintrag, das deckt Essen und Trinken ab")
    func nichtsHeute() {
        var leer = ErinnerungsLage(tag: "2026-11-26")
        leer.kcalZiel = 2500
        #expect(faellig(leer, 14) == [.nichtsHeute])
        #expect(faellig(leer, 13, 59).isEmpty || faellig(leer, 13, 59) == [.essen])   // Essen 13:00 ist eine eigene Regel
        #expect(faellig(leer, 15) == [.nichtsHeute])   // ohne Essen und Trinken
        #expect(faellig(lage(), 14).isEmpty)
        // Kam „nichts heute“ schon, bleiben Essen und Trinken auch später still.
        #expect(faellig(leer, 16, zustand: gesendet([(.nichtsHeute, 14, 0)])).isEmpty)
    }

    @Test("Deckel: drei pro Tag, Reihenfolge Training, Nichts heute, Essen, Trinken")
    func deckel() {
        let l = lage { $0.trainingstag = "Pull"; $0.kcalZiel = 2500; $0.kcal = 100; $0.letztesEssen = zeit(9); $0.trinkenMl = 0 }
        #expect(faellig(l, 15, 30) == [.training, .essen, .trinken])
        let eine = gesendet([(.nichtsHeute, 14, 0)])
        #expect(faellig(l, 15, 30, zustand: eine) == [.training, .essen])
        let zwei = gesendet([(.nichtsHeute, 14, 0), (.essen, 14, 1)])
        #expect(faellig(l, 15, 30, zustand: zwei) == [.training])
        let drei = gesendet([(.nichtsHeute, 14, 0), (.essen, 14, 1), (.trinken, 14, 2)])
        #expect(faellig(l, 15, 30, zustand: drei).isEmpty)
        // Jede Art höchstens einmal am Tag.
        #expect(faellig(l, 15, 30, zustand: gesendet([(.training, 10, 0)])) == [.essen, .trinken])
    }

    @Test("Ruhezeit 21:00 bis 07:00 und gesperrter Zustand")
    func ruhezeit() {
        let l = lage { $0.supplement = .kreatin; $0.trinkenMl = 0; $0.hinweis = "x" }
        #expect(faellig(l, 21).isEmpty)
        #expect(faellig(l, 6, 59).isEmpty)
        var z = ErinnerungsZustand()
        z.gesperrtBis = "2026-11-26"
        #expect(faellig(l, 15, zustand: z).isEmpty)
        z.gesperrtBis = "2026-11-25"
        #expect(!faellig(l, 15, zustand: z).isEmpty)
    }

    // MARK: Planung

    func plan(_ l: ErinnerungsLage, _ jetzt: Date, zustand: ErinnerungsZustand = ErinnerungsZustand()) -> [GeplanteErinnerung] {
        ErinnerungsPlan.plane(lage: l, zustand: zustand, jetzt: jetzt, kalender: k)
    }

    func ohneBericht(_ p: [GeplanteErinnerung]) -> [GeplanteErinnerung] { p.filter { $0.art != .abendbericht } }

    @Test("Um 10:00 mit 300 ml wird Trinken für 15:00 geplant; mit 800 ml mehr um 14:55 gibt es keine 15-Uhr-Erinnerung")
    func trinkenPlanen() {
        let a = ohneBericht(plan(lage { $0.trinkenMl = 300 }, zeit(10)))
        #expect(a.count == 1)
        #expect(a[0].art == .trinken && a[0].zeit == zeit(15))
        #expect(a[0].kennung == "scotty.erinnerung.trinken.2026-11-26")

        // 14:55, 1100 ml: nichts mehr bei 15 Uhr, aber um 19 Uhr (unter 1800 ml).
        let b = ohneBericht(plan(lage { $0.trinkenMl = 1100 }, zeit(14, 55)))
        #expect(b.count == 1)
        #expect(b[0].art == .trinken && b[0].zeit == zeit(19))

        // Genug getrunken: nichts.
        #expect(ohneBericht(plan(lage { $0.trinkenMl = 1800 }, zeit(14, 55))).isEmpty)
    }

    @Test("Jede Regel bekommt ihre früheste künftige Zeit")
    func zeiten() {
        let l = lage { $0.supplement = .kreatin; $0.hinweis = "Locker."; $0.trainingstag = "Push"
            $0.kcalZiel = 2500; $0.kcal = 100; $0.letztesEssen = zeit(9); $0.trinkenMl = 0 }
        let p = ohneBericht(plan(l, zeit(7, 30)))
        let nachArt = Dictionary(uniqueKeysWithValues: p.map { ($0.art, $0.zeit) })
        #expect(nachArt[.supplement] == zeit(8))
        #expect(nachArt[.hinweis] == zeit(8))
        #expect(nachArt[.training] == zeit(10))
        #expect(nachArt[.essen] == zeit(14))
        // Trinken fällt dem Deckel nicht zum Opfer (3 Sendungen: Training, Essen, Trinken), kommt um 15 Uhr.
        #expect(nachArt[.trinken] == zeit(15))
        #expect(p.map(\.zeit) == p.map(\.zeit).sorted())
    }

    @Test("Der Tagesdeckel gilt auch in der Planung")
    func deckelPlanen() {
        // Ohne Eintrag: 14:00 Nichts heute (deckt Essen/Trinken ab), dazu Training 10:00. Mehr gibt es nicht.
        var l = ErinnerungsLage(tag: "2026-11-26", trainingstag: "Push")
        l.kcalZiel = 2500
        let p = ohneBericht(plan(l, zeit(7, 30)))
        #expect(p.filter { !$0.art.ohneDeckel }.count <= 3)
        // Schon zwei vom Deckel verbraucht: nur noch eine.
        let z = gesendet([(.essen, 9, 0), (.nichtsHeute, 9, 1)])
        let q = ohneBericht(plan(lage { $0.trainingstag = "Push"; $0.trinkenMl = 0 }, zeit(9, 30), zustand: z))
        #expect(q.map(\.art) == [.training])
    }

    @Test("Abnehmen: keine Essens-Erinnerung in der Planung")
    func abnehmenPlan() {
        let l = lage { $0.kcalZiel = 1800; $0.kcalArt = .hoechstens; $0.trinkenMl = 2500 }
        #expect(ohneBericht(plan(l, zeit(8))).isEmpty)
    }

    @Test("Was schon fällig ist, kommt nach dem Vorlauf; nach 21 Uhr nichts mehr")
    func vorlauf() {
        let p = ohneBericht(plan(lage { $0.trinkenMl = 300 }, zeit(15, 10)))
        #expect(p.count == 1)
        #expect(p[0].zeit == zeit(15, 12))
        #expect(plan(lage { $0.trinkenMl = 0 }, zeit(21, 5)).isEmpty)
    }

    @Test("Wiederholung in der Planung: stündliches Supplement mit eigenen Kennungen")
    func wiederholungPlan() {
        let l = lage { $0.supplement = ErinnerungsSupplement(name: "Kreatin", dosis: "5 g", ab: 8, stuendlich: true) }
        let p = ohneBericht(plan(l, zeit(7, 30))).filter { $0.art == .supplement }
        #expect(p.first?.zeit == zeit(8))
        #expect(p.count >= 10)
        #expect(zip(p, p.dropFirst()).allSatisfy { $1.zeit.timeIntervalSince($0.zeit) >= 50 * 60 })
        #expect(Set(p.map(\.kennung)).count == p.count)
    }

    @Test("Vergangene Planung gilt als gesendet: nach 15:30 keine zweite Trinken-Erinnerung")
    func vergangenAlsGesendet() {
        var z = ErinnerungsZustand()
        let p1 = plan(lage { $0.trinkenMl = 300 }, zeit(10))
        z.geplant = p1.map { .init(art: $0.art, zeit: $0.zeit) }
        // 12:00: noch nichts zugestellt, Plan bleibt gleich.
        var z12 = z
        z12.geplantUebernehmen(jetzt: zeit(12), kalender: k)
        #expect(ohneBericht(plan(lage { $0.trinkenMl = 300 }, zeit(12), zustand: z12)).map(\.art) == [.trinken])
        // 15:30: die 15-Uhr-Mitteilung ist raus, der Abendbericht (20:30) noch nicht.
        z.geplantUebernehmen(jetzt: zeit(15, 30), kalender: k)
        #expect(z.gesendet(am: "2026-11-26") == [.trinken])
        #expect(z.geplant.isEmpty)
        let p2 = plan(lage { $0.trinkenMl = 300 }, zeit(15, 30), zustand: z)
        #expect(p2.map(\.art) == [.abendbericht])
    }

    // MARK: Abendbericht

    @Test("Abendbericht: 20:30, fester Ersatztext aus den Zahlen")
    func abendbericht() {
        let l = lage { $0.kcal = 1850; $0.kcalZiel = 2400; $0.eiweissG = 95; $0.trinkenMl = 2100; $0.trinkenZiel = 2500 }
        let p = plan(l, zeit(17))
        let b = p.filter { $0.art == .abendbericht }
        #expect(b.count == 1)
        #expect(b[0].zeit == zeit(20, 30))
        // F39: eine Zahlform, mit Tausenderpunkt.
        #expect(b[0].text == "Dein Tag in Scotty: 1.850 von 2.400 kcal, 95 g Eiweiß, 2,1 l getrunken. Gute Nacht!")
        #expect(b[0].kennung == "scotty.erinnerung.abendbericht.2026-11-26")
        // Nach 20:30 oder bei schon gesendetem Bericht: keiner.
        #expect(!plan(l, zeit(20, 31)).contains { $0.art == .abendbericht })
        #expect(!plan(l, zeit(17), zustand: gesendet([(.abendbericht, 16, 0)])).contains { $0.art == .abendbericht })
        // Leerer Tag: freundlicher Text ohne Vorwurf.
        #expect(ErinnerungsPlan.abendberichtErsatztext(ErinnerungsLage(tag: "2026-11-26")).contains("noch nichts eingetragen"))
    }

    @Test("F39: Liter in Erinnerung und Abendbericht ohne „,0“, kcal mit Tausenderpunkt")
    func zahlform() {
        #expect(ErinnerungsRegeln.liter(2000) == "2")
        #expect(ErinnerungsRegeln.liter(300) == "0,3")
        #expect(ErinnerungsRegeln.liter(2100) == "2,1")
        let l = lage { $0.kcal = 1200; $0.kcalZiel = nil; $0.eiweissG = 0; $0.trinkenMl = 2000 }
        #expect(ErinnerungsPlan.abendberichtErsatztext(l) == "Dein Tag in Scotty: 1.200 kcal, 2 l getrunken. Gute Nacht!")
    }

    @Test("Abendbericht: Text aus dem Closure ersetzt den Ersatztext, leerer Text nicht")
    func abendberichtClosure() async {
        let l = lage { $0.kcal = 1000 }
        let p = plan(l, zeit(17))
        let neu = await ErinnerungsPlan.mitAbendbericht(p, lage: l) { lage in "Eintrag mit \(Int(lage.kcal)) kcal" }
        #expect(neu.first { $0.art == .abendbericht }?.text == "Eintrag mit 1000 kcal")
        let leer = await ErinnerungsPlan.mitAbendbericht(p, lage: l) { _ in "  " }
        #expect(leer == p)
        let keiner = await ErinnerungsPlan.mitAbendbericht(p, lage: l, text: nil)
        #expect(keiner == p)
    }

    @Test("F31: Abendbericht auch für die kommenden Tage, mit festem Text; heute mit Zahlen")
    func abendberichtVoraus() async {
        // Gerätetest 1.12.: Lief Scotty an einem Tag nicht vor 20:30, kam kein Abendbericht.
        let l = lage { $0.kcal = 1850; $0.kcalZiel = 2400 }
        let fest = ErinnerungsPlan.abendberichtVorausText
        // 21:00 ohne Supplements: heute keiner mehr, morgen und übermorgen um 20:30 der feste Text.
        let spaet = await ErinnerungsPlan.gesamt(lage: l, zustand: ErinnerungsZustand(), voraus: [], abendbericht: nil,
                                                 jetzt: zeit(21), kalender: k)
        #expect(spaet.map(\.art) == [.abendbericht, .abendbericht])
        #expect(spaet.map(\.zeit) == [zeit(20, 30, tag: 27), zeit(20, 30, tag: 28)])
        #expect(spaet.map(\.kennung) == ["scotty.erinnerung.abendbericht.2026-11-27", "scotty.erinnerung.abendbericht.2026-11-28"])
        #expect(spaet.allSatisfy { $0.text == fest && $0.titel == "Dein Tag" })
        // 17:00: heute der Text der Texte-Spur, die kommenden Tage behalten den festen Text.
        let frueh = await ErinnerungsPlan.gesamt(lage: l, zustand: ErinnerungsZustand(), voraus: [],
                                                 abendbericht: { _ in "Heute 1850 kcal" }, jetzt: zeit(17), kalender: k)
        let berichte = frueh.filter { $0.art == .abendbericht }
        #expect(berichte.map(\.datum) == ["2026-11-26", "2026-11-27", "2026-11-28"])
        #expect(berichte.map(\.text) == ["Heute 1850 kcal", fest, fest])
        // Der feste Text nennt keine Zahlen, die er nicht kennen kann.
        #expect(!fest.contains { $0.isNumber })
        // Supplements der kommenden Tage bleiben, alles nach Zeit sortiert.
        let mit = await ErinnerungsPlan.gesamt(lage: l, zustand: ErinnerungsZustand(),
                                               voraus: [ErinnerungsSupplement(name: "Zink", ab: 20)], abendbericht: nil,
                                               jetzt: zeit(21), kalender: k)
        #expect(mit.map(\.art) == [.supplement, .abendbericht, .supplement, .abendbericht])
        #expect(mit.map(\.zeit) == mit.map(\.zeit).sorted())
        // Am nächsten Tag gilt der vorausgeplante Bericht nach 20:30 als gesendet: kein zweiter.
        var z = ErinnerungsZustand()
        z.geplant = spaet.map { .init(art: $0.art, zeit: $0.zeit) }
        z.geplantUebernehmen(jetzt: zeit(21, tag: 27), kalender: k)
        #expect(z.gesendet(am: "2026-11-27") == [.abendbericht])
    }

    @Test("F32: Der Abendbericht wird mit dem Text der Mitteilung gemerkt; der feste Vorausbericht zählt nicht")
    func abendberichtGemerkt() async throws {
        let l = lage { $0.kcal = 1850; $0.kcalZiel = 2400 }
        let plan = await ErinnerungsPlan.gesamt(lage: l, zustand: ErinnerungsZustand(), voraus: [],
                                                abendbericht: { _ in "Heute 1.850 kcal. Gute Nacht!" }, jetzt: zeit(17), kalender: k)
        var z = ErinnerungsZustand(geplant: plan.map(ErinnerungsZustand.Geplant.init))
        // Nur der Abendbericht bekommt seinen Text mit.
        #expect(z.geplant.filter { $0.text != nil }.map(\.art) == [.abendbericht, .abendbericht, .abendbericht])
        #expect(ErinnerungsZustand.Geplant(GeplanteErinnerung(kennung: "x", art: .trinken, datum: "2026-11-26", zeit: zeit(15),
                                                              titel: "Trinken", text: "Ein Glas?")).text == nil)
        // Noch eingetragen (vor 20:30) und nach dem Zustellen: derselbe Text.
        #expect(z.abendbericht(am: "2026-11-26", kalender: k)?.text == "Heute 1.850 kcal. Gute Nacht!")
        #expect(z.abendbericht(am: "2026-11-26", kalender: k)?.zeit == zeit(20, 30))
        z.geplantUebernehmen(jetzt: zeit(21), kalender: k)
        #expect(z.geplant.isEmpty)
        #expect(z.abendbericht(am: "2026-11-26", kalender: k) == .init(tag: "2026-11-26", zeit: zeit(20, 30),
                                                                       text: "Heute 1.850 kcal. Gute Nacht!"))
        // Die kommenden Tage haben nur den festen Text: in der App kein Bericht.
        #expect(z.abendbericht(am: "2026-11-27", kalender: k) == nil)
        z.geplant = plan.filter { $0.datum == "2026-11-27" }.map(ErinnerungsZustand.Geplant.init)
        z.geplantUebernehmen(jetzt: zeit(21, tag: 27), kalender: k)
        #expect(z.abendberichte["2026-11-27"]?.text == ErinnerungsPlan.abendberichtVorausText)
        #expect(z.abendbericht(am: "2026-11-27", kalender: k) == nil)
        // Speichern und laden; nach 14 Tagen räumt der Zustand ihn weg.
        let ordner = TempOrdner()
        let datei = ordner.url.appendingPathComponent("erinnerung_stand.json")
        #expect(ErinnerungsSpeicher.speichern(z, in: datei))
        #expect(ErinnerungsSpeicher.lesen(datei) == z)
        z.aufraeumen(heute: "2026-12-11")
        #expect(z.abendberichte.keys.sorted() == ["2026-11-27"])
        z.aufraeumen(heute: "2026-12-12")
        #expect(z.abendberichte.isEmpty)
        // Alte Datei ohne Abendberichte und ohne Text bleibt lesbar; eine kaputte liest `lesen` nur nicht (kein Beiseitelegen).
        let alt = Data(#"{"version":1,"tage":{},"geplant":[{"art":"abendbericht","zeit":0}]}"#.utf8)
        try alt.write(to: datei)
        #expect(ErinnerungsSpeicher.lesen(datei)?.geplant.first?.text == nil)
        try Data("kaputt".utf8).write(to: datei)
        #expect(ErinnerungsSpeicher.lesen(datei) == nil)
        #expect(FileManager.default.fileExists(atPath: datei.path))
    }

    // MARK: Lage und Speicher

    @Test("Die Lage entsteht aus Stand und heutigen Einträgen")
    func lageBauen() {
        let stand = Stand(
            ziele: Ziele(kcal: 2500, eiweissG: 150, trinkenMl: 3000),
            heute: Heute(datum: "2026-11-26", kcal: 400, eiweissG: 30, trinkenMl: 300,
                         supplements: [SupplementStatus(name: "Kreatin", genommen: false)],
                         mahlzeiten: [Mahlzeit(zeit: zeit(8, 15), titel: "Frühstück", kcal: 400, eiweissG: 30)]),
            training: TrainingsStand(planHeute: TagesPlan(titel: "Push", hinweis: "Locker bleiben")))
        let l = ErinnerungsLage.bauen(stand: stand, eintraege: [], kcalArt: .hoechstens, jetzt: zeit(10), kalender: k)
        #expect(l.trinkenMl == 300 && l.trinkenZiel == 3000 && l.kcal == 400 && l.kcalZiel == 2500)
        #expect(l.kcalArt == .hoechstens && l.letztesEssen == zeit(8, 15))
        #expect(l.supplement?.name == "Kreatin" && !l.supplementGenommen)
        #expect(l.trainingstag == "Push" && l.hinweis == "Locker bleiben" && l.irgendeinEintrag)

        // Heutige Einträge sind frischer als der Stand: Training, Essen, Supplement.
        let essen = Eintrag(aufgenommen: zeit(9, 40), artVermutung: .essen, mitFoto: false)
        let train = Eintrag(aufgenommen: zeit(9, 50), artVermutung: .training, mitFoto: false)
        let supp = Eintrag(aufgenommen: zeit(9, 55), artVermutung: .supplement, mitFoto: false)
        let gestern = Eintrag(aufgenommen: zeit(23, tag: 25), artVermutung: .essen, mitFoto: false)
        let l2 = ErinnerungsLage.bauen(stand: stand, eintraege: [essen, train, supp, gestern], jetzt: zeit(10), kalender: k)
        #expect(l2.letztesEssen == zeit(9, 40) && l2.trainingEingetragen && l2.supplementGenommen)

        // Ohne Stand von heute, ohne Einträge: leerer Tag.
        let alt = Stand(heute: Heute(datum: "2026-11-25", kcal: 900, trinkenMl: 2000))
        let leer = ErinnerungsLage.bauen(stand: alt, eintraege: [], jetzt: zeit(10), kalender: k)
        #expect(leer.kcal == 0 && leer.trinkenMl == 0 && !leer.irgendeinEintrag && leer.trinkenZiel == 2500)
        // Nur ein Text-Eintrag: es gibt einen Eintrag heute.
        let text = ErinnerungsLage.bauen(stand: nil, eintraege: [gestern, essen], jetzt: zeit(10), kalender: k)
        #expect(text.irgendeinEintrag)
    }

    @Test("Zustand: speichern, laden, kaputte Datei sperrt den Tag")
    func speicher() throws {
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("erinnerung-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: ordner) }
        let datei = ordner.appendingPathComponent("zustand.json")
        #expect(ErinnerungsSpeicher.laden(datei, jetzt: zeit(10), kalender: k) == ErinnerungsZustand())

        var z = gesendet([(.trinken, 15, 0)])
        z.geplant = [.init(art: .abendbericht, zeit: zeit(20, 30))]
        #expect(ErinnerungsSpeicher.speichern(z, in: datei))
        #expect(ErinnerungsSpeicher.laden(datei, jetzt: zeit(16), kalender: k) == z)
        // Ordner angelegt, atomar geschrieben, Form `.datei` (B8).
        #expect(dateinamen(ordner) == ["zustand.json"])
        #expect(try Data(contentsOf: datei) == JSONFormat.kodierer(.datei).encode(z))

        try Data("{ \"tage\": 7 }".utf8).write(to: datei)
        let kaputt = ErinnerungsSpeicher.laden(datei, jetzt: zeit(10), kalender: k)
        #expect(kaputt.gesperrt(am: "2026-11-26") && kaputt.warnung != nil)
        #expect(faellig(lage { $0.trinkenMl = 0 }, 15, zustand: kaputt).isEmpty)
        #expect(!kaputt.gesperrt(am: "2026-11-27"))
    }

    @Test("Alte Tage fliegen nach 14 Tagen aus dem Zustand")
    func aufraeumen() {
        var z = ErinnerungsZustand()
        z.verbuchen(.trinken, zeit: zeit(15, tag: 5), kalender: k)
        z.verbuchen(.trinken, zeit: zeit(15, tag: 26), kalender: k)
        #expect(z.tage.keys.sorted() == ["2026-11-26"])
    }

    // MARK: Mehrere Supplements (28.11.)

    @Test("Zwei Supplements mit eigener Uhrzeit: jedes kommt zu seiner Zeit, auch wenn das andere schon erinnert wurde")
    func zweiSupplements() {
        var l = lage()
        l.supplements = [SupplementLage(ErinnerungsSupplement(name: "Kreatin", dosis: "5 g", ab: 8)),
                         SupplementLage(ErinnerungsSupplement(name: "Magnesium", ab: 20))]
        var z = ErinnerungsZustand()
        let frueh = ErinnerungsRegeln.pruefen(lage: l, zustand: z, jetzt: zeit(9), kalender: k).faellig
        #expect(frueh.map(\.namen) == [["Kreatin"]])
        z.verbuchen(.supplement, zeit: zeit(9), kalender: k, namen: ["Kreatin"])
        #expect(ErinnerungsRegeln.pruefen(lage: l, zustand: z, jetzt: zeit(12), kalender: k).faellig.isEmpty)
        let abends = ErinnerungsRegeln.pruefen(lage: l, zustand: z, jetzt: zeit(20), kalender: k).faellig
        #expect(abends.map(\.namen) == [["Magnesium"]])
        // Kreatin genommen, Magnesium offen: nur noch Magnesium.
        l.supplements[0].genommen = true
        #expect(!l.supplementGenommen)
        #expect(ErinnerungsRegeln.pruefen(lage: l, zustand: ErinnerungsZustand(), jetzt: zeit(20), kalender: k)
            .faellig.map(\.namen) == [["Magnesium"]])
    }

    @Test("Stündlich mit zwei Supplements: abends eine gemeinsame Mitteilung statt zweier Takte")
    func zweiStuendlich() {
        var l = lage()
        l.supplements = [SupplementLage(ErinnerungsSupplement(name: "Kreatin", dosis: "5 g", ab: 8, stuendlich: true)),
                         SupplementLage(ErinnerungsSupplement(name: "Magnesium", ab: 20, stuendlich: true))]
        let p = ohneBericht(plan(l, zeit(7, 30)))
        #expect(p.allSatisfy { $0.art == .supplement })
        // Bis 20 Uhr nur Kreatin (alle 50 Minuten), ab 20 Uhr beide zusammen in einer Mitteilung, nie getrennt.
        let abends = p.filter { $0.zeit >= zeit(20) }
        #expect(p.first?.zeit == zeit(8) && p.first?.namen == ["Kreatin"])
        #expect(p.filter { $0.zeit < zeit(20) }.allSatisfy { $0.namen == ["Kreatin"] })
        #expect(abends.map(\.zeit) == [zeit(20), zeit(20, 50)])
        #expect(abends.allSatisfy { $0.namen == ["Kreatin", "Magnesium"] })
        #expect(p.last?.text.contains("Magnesium") == true && p.last?.text.contains("Kreatin 5 g") == true)
        #expect(Set(p.map(\.kennung)).count == p.count)
    }

    @Test("Welches Supplement war es: Ibuprofen zählt nicht als Kreatin (Fund 26.11.)")
    func supplementStand() {
        let kreatin = ErinnerungsSupplement(name: "Kreatin", dosis: "5 g")
        func genommen(_ e: [Eintrag], stand: Stand? = nil) -> Bool {
            ErinnerungsLage.supplementStand([kreatin], stand: stand, eintraege: e, jetzt: zeit(10), kalender: k)[0].genommen
        }
        var ibu = Eintrag(aufgenommen: zeit(1, 1), artVermutung: .supplement, mitFoto: true)
        #expect(genommen([ibu]))                      // Foto ohne Notiz, noch nicht ausgewertet: im Zweifel ja
        ibu.notiz = "Ibuprofen 400"
        #expect(!genommen([ibu]))
        var text = Eintrag(aufgenommen: zeit(9), artVermutung: .supplement, mitFoto: false)
        text.notiz = "kreatin 5 g"
        #expect(genommen([ibu, text]))
        // Der Mac hat das Foto als etwas anderes erkannt.
        var foto = Eintrag(aufgenommen: zeit(1, 1), artVermutung: .supplement, mitFoto: true)
        foto.notiz = ""
        let mac = Stand(heute: Heute(datum: "2026-11-26", supplements: [
            SupplementStatus(name: "Kreatin", genommen: false), SupplementStatus(name: "Ibuprofen 400 mg", genommen: true)]),
                        verarbeitet: [Verarbeitet(id: foto.id, revision: foto.revision, art: .supplement, ergebnis: "Ibuprofen 400 mg")])
        #expect(!genommen([foto], stand: mac))
        let macJa = Stand(heute: Heute(datum: "2026-11-26", supplements: [SupplementStatus(name: "Kreatin", genommen: true)]))
        #expect(genommen([], stand: macJa))
        // Gestern genommen zählt heute nicht.
        var gestern = text
        gestern.aufgenommen = zeit(22, tag: 25)
        #expect(!genommen([gestern]))
    }

    @Test("Voraus: die nächsten zwei Tage sind schon eingetragen, ohne dass die App geöffnet wird")
    func voraus() {
        let kreatin = ErinnerungsSupplement(name: "Kreatin", dosis: "5 g", ab: 8, stuendlich: true)
        let p = ErinnerungsPlan.planeVoraus(supplements: [kreatin], zustand: ErinnerungsZustand(), jetzt: zeit(15), kalender: k)
        // Je Tag 8:00 bis 20:30 alle 50 Minuten.
        #expect(p.count == 32)
        #expect(p.first?.zeit == zeit(8, tag: 27) && p.last?.zeit == zeit(20, 30, tag: 28))
        #expect(p.first?.kennung == "scotty.erinnerung.supplement.2026-11-27")
        #expect(Set(p.map(\.kennung)).count == p.count)
        let einmal = ErinnerungsPlan.planeVoraus(supplements: [ErinnerungsSupplement(name: "Zink", ab: 20)],
                                                 zustand: ErinnerungsZustand(), jetzt: zeit(15), kalender: k)
        #expect(einmal.map(\.zeit) == [zeit(20, tag: 27), zeit(20, tag: 28)])
        #expect(ErinnerungsPlan.planeVoraus(supplements: [], zustand: ErinnerungsZustand(), jetzt: zeit(15), kalender: k).isEmpty)
        #expect(ErinnerungsPlan.begrenzt(p + p + p).count == ErinnerungsPlan.hoechstens)
    }

    @Test("Nur Supplements (kommende Tage), kein Abendbericht; Geplantes wird mit Namen verbucht")
    func nurSupplements() {
        let s = ErinnerungsSupplement(name: "Kreatin", dosis: "5 g", ab: 8, stuendlich: true)
        let l = ErinnerungsLage.nurSupplements(tag: "2026-11-26", [SupplementLage(s)])
        let p = ErinnerungsPlan.plane(lage: l, zustand: ErinnerungsZustand(), jetzt: zeit(18, 30), kalender: k,
                                      mitAbendbericht: false)
        #expect(p.map(\.art) == [.supplement, .supplement, .supplement])
        var z = ErinnerungsZustand(geplant: p.map { .init(art: $0.art, zeit: $0.zeit, namen: $0.namen) })
        z.geplantUebernehmen(jetzt: zeit(19, 45), kalender: k)
        #expect(z.letzteSupplement("Kreatin", am: "2026-11-26").anzahl == 2)
        #expect(z.letzteSupplement("Zink", am: "2026-11-26").anzahl == 0)
        // Alte Dateien ohne Namen gelten für jedes Supplement.
        var alt = ErinnerungsZustand()
        alt.verbuchen(.supplement, zeit: zeit(9), kalender: k)
        #expect(alt.letzteSupplement("Zink", am: "2026-11-26").anzahl == 1)
    }

    @Test("Vorschlagsliste: Kreatin zuerst, Uhrzeiten außerhalb der Ruhezeit, eigenes Supplement morgens")
    func katalog() {
        #expect(SupplementKatalog.vorschlaege.first?.name == "Kreatin")
        #expect(SupplementKatalog.vorschlaege.allSatisfy { SupplementKatalog.stunden.contains($0.ab) && !$0.wofuer.isEmpty })
        #expect(Set(SupplementKatalog.vorschlaege.map(\.name)).count == SupplementKatalog.vorschlaege.count)
        #expect(SupplementKatalog.neu("kreatin", stuendlich: true) == ErinnerungsSupplement(name: "Kreatin", dosis: "5 g", ab: 8, stuendlich: true))
        #expect(SupplementKatalog.neu("Curcuma", stuendlich: false).ab == 8)
        #expect(SupplementKatalog.kurz([]) == "keine")
    }
}

/// F32 (Entscheid 2.12.): Ab 20:30 ersetzt der Abendbericht die Karte „Von Scotty“ auf „Heute“, mit dem Text der Mitteilung.
@MainActor
@Suite("Abendbericht auf Heute")
struct AbendberichtHeuteTests {
    @Test("Ab der Zeit der Mitteilung steht ihr Text da; vorher, ohne Bericht oder an einem anderen Tag nicht")
    func heute() throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.abend.\(UUID().uuidString)"))
        let e = Einstellungen(speicher: d)
        e.betriebsart = .allein
        let kern = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: e)
        let k = Testzeit.kalender
        func um(_ text: String) -> Date { Testzeit.um(text) }
        let text = "Dein Tag in Scotty: 1.850 von 2.400 kcal. Gute Nacht!"

        // Ohne Erinnerungsstand: kein Bericht, „Von Scotty“ bleibt.
        kern.abendberichteLaden(jetzt: um("2026-11-30 21:00"), kalender: k)
        #expect(kern.abendberichtText(datum: "2026-11-30", jetzt: um("2026-11-30 21:00")) == nil)

        // Eingetragen für 20:30: erst ab 20:30 auf „Heute“, nur für diesen Tag.
        var z = ErinnerungsZustand(geplant: [.init(art: .abendbericht, zeit: um("2026-11-30 20:30"), text: text)])
        #expect(ErinnerungsSpeicher.speichern(z, in: kern.erinnerungZustand))
        kern.abendberichteLaden(jetzt: um("2026-11-30 17:00"), kalender: k)
        #expect(kern.abendberichtText(datum: "2026-11-30", jetzt: um("2026-11-30 20:29")) == nil)
        #expect(kern.abendberichtText(datum: "2026-11-30", jetzt: um("2026-11-30 20:30")) == text)
        #expect(kern.abendberichtText(datum: "2026-11-29", jetzt: um("2026-11-30 21:00")) == nil)

        // Nach Mitternacht, solange „Heute“ noch den Vortag zeigt (Bio-Tag): sein Bericht bleibt; der neue Tag hat noch keinen.
        z.geplantUebernehmen(jetzt: um("2026-12-01 00:30"), kalender: k)
        z.geplant = [.init(art: .abendbericht, zeit: um("2026-12-01 20:30"), text: "Später")]
        #expect(ErinnerungsSpeicher.speichern(z, in: kern.erinnerungZustand))
        kern.abendberichteLaden(jetzt: um("2026-12-01 00:30"), kalender: k)
        #expect(kern.abendberichtText(datum: "2026-11-30", jetzt: um("2026-12-01 00:30")) == text)
        #expect(kern.abendberichtText(datum: "2026-12-01", jetzt: um("2026-12-01 00:30")) == nil)
    }
}
