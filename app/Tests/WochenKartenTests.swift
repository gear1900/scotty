import Foundation
import Testing
@testable import Scotty

@Suite("Wochenrückblick (Karten)")
struct WochenKartenTests {
    let k: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    func zeit(_ text: String, _ h: Int = 12) -> Date {
        let d = VertragsZeit.tag(text, zone: k.timeZone)!
        return k.date(bySettingHour: h, minute: 0, second: 0, of: d)!
    }

    /// Drei Essenstage der Woche 16. bis 22. November 2026 (Schnitt 2.600 kcal).
    func essenStand() -> Stand {
        Stand(tage: [
            TagesWerte(datum: "2026-11-16", kcal: 2400, eiweissG: 130),
            TagesWerte(datum: "2026-11-17", kcal: 2600, eiweissG: 140),
            TagesWerte(datum: "2026-11-18", kcal: 2800, eiweissG: 120),
        ])
    }

    func karte(_ r: WochenRueckblick?, _ id: String) -> WochenKarte? { r?.karten.first { $0.id == id } }

    func satz(_ n: Int, gewicht: Double? = 0, wdh: Int = 8) -> [Satz] {
        (0..<n).map { _ in Satz(gewichtKg: gewicht, wiederholungen: wdh) }
    }

    @Test("Woche: immer die abgeschlossene Kalenderwoche davor")
    func woche() {
        let stand = essenStand()
        for tag in ["2026-11-23", "2026-11-25", "2026-11-29"] {
            let r = WochenKarten.bauen(stand: stand, band: [], profil: Profil(), ziele: TagesZiele(),
                                       jetzt: zeit(tag), kalender: k)
            #expect(r?.von == "2026-11-16")
            #expect(r?.bis == "2026-11-22")
            #expect(r?.karten.first?.art == .titel)
            #expect(r?.karten.first?.kicker == "KW 47 · 16. bis 22. November")
            #expect(r?.karten.first?.satz == "Deine Woche.")
        }
        // Sonntag, 22.11.: die laufende Woche zählt noch nicht, es ist die Woche davor (ohne Daten: nil).
        #expect(WochenKarten.bauen(stand: stand, band: [], profil: Profil(), ziele: TagesZiele(),
                                   jetzt: zeit("2026-11-22"), kalender: k) == nil)
        let davor = Stand(tage: [TagesWerte(datum: "2026-11-10", kcal: 2000)])
        let r = WochenKarten.bauen(stand: davor, band: [], profil: Profil(), ziele: TagesZiele(),
                                   jetzt: zeit("2026-11-22"), kalender: k)
        #expect(r?.von == "2026-11-09")
        #expect(r?.karten.first?.kicker == "KW 46 · 9. bis 15. November")
    }

    @Test("Essen: Satz je Art des Kalorienziels")
    func essenSatz() {
        func essen(_ ziel: Double?, _ art: TagesZiele.KcalArt) -> WochenKarte? {
            let r = WochenKarten.bauen(stand: essenStand(), band: [], profil: Profil(),
                                       ziele: TagesZiele(kcal: ziel, kcalArt: art), jetzt: zeit("2026-11-25"), kalender: k)
            return karte(r, "essen")
        }
        #expect(essen(2300, .mindestens)?.satz == "kcal am Tag. Das sind 113 % deines Ziels.")
        #expect(essen(1900, .hoechstens)?.satz == "kcal am Tag. Dein Limit liegt bei 1.900.")
        #expect(essen(2300, .bereich)?.satz == "kcal am Tag. Dein Ziel liegt bei 2.300.")
        #expect(essen(nil, .mindestens)?.satz == "kcal am Tag.")
        let e = essen(2300, .mindestens)
        #expect(e?.zahl == "2.600")
        #expect(e?.linie == 2300)
        #expect(e?.saeulen.map(\.name) == ["Mo", "Di", "Mi"])
        #expect(e?.saeulen.map(\.wert) == [2400, 2600, 2800])
        #expect(e?.text?.contains("Eiweiß im Schnitt 130 g.") == true)
        #expect(e?.text?.contains("an 3 von 3 Tagen erreicht") == true)
        #expect(essen(1900, .hoechstens)?.text?.contains("an 0 von 3 Tagen eingehalten") == true)
    }

    @Test("Training: Einzahl, Reihen absteigend, Gruppen ohne Sätze am Ende")
    func training() {
        var stand = Stand()
        stand.training = TrainingsStand(
            einheiten: [Einheit(datum: "2026-11-17", titel: nil, uebungen: [
                EinheitsUebung(uebung: "Klimmzüge", saetze: satz(3)),
                EinheitsUebung(uebung: "Kniebeugen", saetze: satz(4))])],
            katalog: [KatalogUebung(uebung: "Bankdrücken", muskelgruppe: "Brust"),
                      KatalogUebung(uebung: "Klimmzüge", muskelgruppe: "Rücken"),
                      KatalogUebung(uebung: "Kniebeugen", muskelgruppe: "Beine")])
        let r = WochenKarten.bauen(stand: stand, band: [], profil: Profil(), ziele: TagesZiele(),
                                   jetzt: zeit("2026-11-25"), kalender: k)
        let t = karte(r, "training")
        #expect(t?.zahl == "1")
        #expect(t?.satz == "Einheit, 7 Sätze.")
        #expect(t?.reihen.map(\.name) == ["Beine", "Rücken", "Brust"])
        #expect(t?.reihen.map(\.wert) == [4, 3, 0])
        #expect(t?.text == "Brust kam diese Woche nicht dran.")
    }

    @Test("Ziel: Wiederholungen der Zielübung, auch bei Teiltreffer im Namen")
    func zielUebung() {
        var stand = Stand()
        stand.training = TrainingsStand(einheiten: [Einheit(datum: "2026-11-18", titel: nil, uebungen: [
            EinheitsUebung(uebung: "Klimmzüge", saetze: [Satz(gewichtKg: 0, wiederholungen: 5),
                                                         Satz(gewichtKg: 0, wiederholungen: 7)])])])
        let profil = Profil(nebenziele: [.uebung], zieluebung: "Klimmzug")
        let r = WochenKarten.bauen(stand: stand, band: [], profil: profil, ziele: TagesZiele(),
                                   jetzt: zeit("2026-11-25"), kalender: k)
        let z = karte(r, "ziel")
        #expect(z?.betont == true)
        #expect(z?.zahl == "7")
        #expect(z?.satz == "Wiederholungen am Stück.")
        #expect(z?.kicker == "Dein Ziel: Klimmzug schaffen")
        #expect(r?.karten.filter(\.betont).count == 1)
    }

    @Test("Ziel: Hauptziel mit Gewicht der letzten zwei Wochen")
    func zielGewicht() {
        var stand = essenStand()
        stand.gewicht = [Gewichtsmessung(datum: "2026-11-09", kg: 82.0), Gewichtsmessung(datum: "2026-11-21", kg: 81.2)]
        let r = WochenKarten.bauen(stand: stand, band: [], profil: Profil(hauptziel: .abnehmen), ziele: TagesZiele(),
                                   jetzt: zeit("2026-11-25"), kalender: k)
        let z = karte(r, "ziel")
        #expect(z?.zahl == "−0,8")
        #expect(z?.satz == "kg in zwei Wochen.")
        #expect(z?.kicker == "Dein Ziel: Fett verlieren")
    }

    @Test("Schlaf: Schnitt, Reife bei weniger als drei Nächten, HRV")
    func schlaf() {
        var a = BandTag(datum: "2026-11-20"); a.schlafMin = 310; a.hrvMs = 44
        var b = BandTag(datum: "2026-11-21"); b.schlafMin = 340; b.hrvMs = 52
        let r = WochenKarten.bauen(stand: nil, band: [a, b], profil: Profil(), ziele: TagesZiele(),
                                   jetzt: zeit("2026-11-25"), kalender: k)
        let s = karte(r, "schlaf")
        #expect(s?.zahl == "5 h 25 min")
        #expect(s?.satz == "im Schnitt.")
        #expect(s?.reife == "lernt noch · 2 von 3 Nächten")
        #expect(s?.saeulen.map(\.name) == ["Fr", "Sa"])
        #expect(s?.text == "HRV im Schnitt 48 ms.")
        var c = BandTag(datum: "2026-11-19"); c.schlafMin = 400
        let r3 = WochenKarten.bauen(stand: nil, band: [a, b, c], profil: Profil(), ziele: TagesZiele(),
                                    jetzt: zeit("2026-11-25"), kalender: k)
        #expect(karte(r3, "schlaf")?.reife == nil)
    }

    @Test("Nächste Woche: genau eine Sache, in der festen Reihenfolge")
    func naechste() {
        func naechste(_ stand: Stand?, band: [BandTag] = [], profil: Profil = Profil(),
                      ziele: TagesZiele = TagesZiele()) -> WochenKarte? {
            let r = WochenKarten.bauen(stand: stand, band: band, profil: profil, ziele: ziele,
                                       jetzt: zeit("2026-11-25"), kalender: k)
            #expect(r?.karten.filter { $0.art == .naechste }.count == 1)
            #expect(r?.karten.last?.art == .naechste)
            return r?.karten.last
        }
        // Muskelgruppe ohne Sätze geht vor Essen.
        var mitTraining = essenStand()
        mitTraining.training = TrainingsStand(
            einheiten: [Einheit(datum: "2026-11-17", titel: nil, uebungen: [EinheitsUebung(uebung: "Klimmzüge", saetze: satz(3))])],
            katalog: [KatalogUebung(uebung: "Bankdrücken", muskelgruppe: "Brust"),
                      KatalogUebung(uebung: "Klimmzüge", muskelgruppe: "Rücken")])
        let zielAbnehmen = TagesZiele(kcal: 1900, kcalArt: .hoechstens)
        #expect(naechste(mitTraining, ziele: zielAbnehmen)?.satz == "Eine Sache: Brust wieder mitnehmen.")
        // Ohne Training: Kalorienziel an weniger als der Hälfte der Tage getroffen.
        #expect(naechste(essenStand(), ziele: zielAbnehmen)?.satz == "Eine Sache: dein Limit im Blick behalten.")
        #expect(naechste(essenStand(), ziele: TagesZiele(kcal: 3500, kcalArt: .mindestens))?.satz
                == "Eine Sache: ein bisschen mehr essen.")
        #expect(naechste(essenStand(), ziele: TagesZiele(kcal: 1900, kcalArt: .bereich))?.satz
                == "Eine Sache: gleichmäßiger essen.")
        // Eiweiß verfehlt (Ziel 200 g, alle Tage darunter), Kalorienziel getroffen.
        #expect(naechste(essenStand(), ziele: TagesZiele(kcal: 2000, kcalArt: .mindestens, eiweissG: 200))?.satz
                == "Eine Sache: mehr Eiweiß.")
        // Schlaf unter 7 Stunden.
        var n = (1...3).map { i -> BandTag in var b = BandTag(datum: "2026-11-1\(i + 5)"); b.schlafMin = 360; return b }
        #expect(naechste(nil, band: n)?.satz == "Eine Sache: früher ins Bett.")
        // Sonst weitermachen.
        for i in n.indices { n[i].schlafMin = 450 }
        #expect(naechste(nil, band: n)?.satz == "Eine Sache: genau so weitermachen.")
        #expect(naechste(essenStand(), ziele: TagesZiele(kcal: 2000, kcalArt: .mindestens))?.satz
                == "Eine Sache: genau so weitermachen.")
    }

    @Test("Ohne Daten für die Woche gibt es keinen Rückblick")
    func ohneDaten() {
        #expect(WochenKarten.bauen(stand: nil, band: [], profil: Profil(), ziele: TagesZiele(),
                                   jetzt: zeit("2026-11-25"), kalender: k) == nil)
        let andereWoche = Stand(tage: [TagesWerte(datum: "2026-11-03", kcal: 2200)])
        #expect(WochenKarten.bauen(stand: andereWoche, band: [], profil: Profil(), ziele: TagesZiele(),
                                   jetzt: zeit("2026-11-25"), kalender: k) == nil)
    }

    @Test("JSON: fehlende optionale Felder und Listen werden nachsichtig gelesen")
    func json() throws {
        let text = """
        {"von":"2026-11-16","bis":"2026-11-22","karten":[
          {"id":"a","art":"titel","kicker":"KW 47","satz":"Deine Woche."},
          {"kicker":"Essen","zahl":"2.611","satz":"kcal am Tag.","saeulen":[{"name":"Mo","wert":2400}],"linie":2300,"unbekannt":1},
          {"art":"ziel","kicker":"Ziel","satz":"x","betont":true}
        ]}
        """
        let r = try #require(WochenRueckblick.lies(Data(text.utf8)))
        #expect(r.von == "2026-11-16")
        #expect(r.karten.count == 3)
        #expect(r.karten[0].zahl == nil && r.karten[0].text == nil && r.karten[0].reife == nil)
        #expect(r.karten[0].saeulen.isEmpty && r.karten[0].reihen.isEmpty && r.karten[0].betont == false)
        #expect(r.karten[1].art == .zahl)
        #expect(r.karten[1].saeulen == [WochenKarte.Wert(name: "Mo", wert: 2400)])
        #expect(r.karten[1].linie == 2300)
        #expect(r.karten[1].id.isEmpty == false)
        #expect(r.karten[2].betont == true)
        #expect(WochenRueckblick.lies(Data("kein json".utf8)) == nil)
        #expect(WochenRueckblick.lies(Data("{}".utf8)) == nil)
    }

    @Test("JSON: hin und zurück")
    func rundreise() throws {
        let r = WochenRueckblick(von: "2026-11-16", bis: "2026-11-22", karten: [
            WochenKarte(id: "essen", kicker: "Essen", zahl: "2.611", satz: "kcal am Tag.",
                        saeulen: [.init(name: "Mo", wert: 2400)], linie: 2300, reihen: [.init(name: "Brust", wert: 0)])])
        let daten = try JSONEncoder().encode(r)
        #expect(WochenRueckblick.lies(daten) == r)
    }
}

@MainActor
@Suite("Wochenrückblick gesehen")
struct WochenGesehenTests {
    @Test("„Gesehen“ steht in den Einstellungen des Kerns: Die Demo markiert die Woche der echten App nicht (F26)")
    func demoMarkiertNichtDieEchteWoche() throws {
        let demo = try #require(UserDefaults(suiteName: DemoModus.suite))
        let vorher = UserDefaults.standard.string(forKey: "storyGesehen")
        defer { demo.removeObject(forKey: "storyGesehen") }

        let e = Einstellungen(speicher: demo)
        #expect(e.storyGesehen == "" || e.storyGesehen < "2026-11-23")
        e.storyGesehen = "2026-11-23"
        #expect(Einstellungen(speicher: demo).storyGesehen == "2026-11-23", "bleibt über einen Neustart")
        #expect(UserDefaults.standard.string(forKey: "storyGesehen") == vorher, "echte App unberührt")

        let eigene = try #require(UserDefaults(suiteName: "scotty.test.story.\(UUID().uuidString)"))
        #expect(Einstellungen(speicher: eigene).storyGesehen == "")
    }
}
