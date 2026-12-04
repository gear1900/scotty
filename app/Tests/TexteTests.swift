import Foundation
import Testing
@testable import Scotty

/// Spur D „Texte“: Text-Einträge verstehen, Leitplanken, Ersatztexte. Alles ohne Gerätemodell.
@Suite("Texte (Verstehen, Leitplanken, Ersatztexte)")
struct TexteTests {
    func abends(_ stunde: Int = 20) -> Date {
        Calendar.current.date(bySettingHour: stunde, minute: 30, second: 0, of: Date(timeIntervalSince1970: 1_800_000_000))!
    }

    let ohneModell: ScottyTexte.Schreiber = { _, _ in nil }

    // MARK: Befinden

    @Test("Befinden: Beispiele aus dem Befinden-Tagebuch")
    func befinden() {
        let a = TextRegeln.einordnen("auf dem Klo mit Durchfall")
        #expect(a.art == .sonstiges && a.befinden == BefindenAngabe(art: "durchfall", staerke: nil) && a.sicher)
        #expect(TextRegeln.befinden("total müde") == BefindenAngabe(art: "muede", staerke: 3))
        #expect(TextRegeln.befinden("fühl mich top")?.art == "energie_gut")
        #expect(TextRegeln.befinden("Hals kratzt, warme Stirn")?.art == "krank")
        #expect(TextRegeln.befinden("leichte Kopfschmerzen") == BefindenAngabe(art: "kopfschmerzen", staerke: 1))
        #expect(TextRegeln.befinden("Bauchweh")?.art == "bauchschmerzen")
        #expect(TextRegeln.befinden("extreme Blähungen") == BefindenAngabe(art: "blaehungen", staerke: 3))
    }

    @Test("Befinden: Verneinung zählt nicht")
    func verneinung() {
        #expect(TextRegeln.befinden("nicht müde") == nil)
        #expect(TextRegeln.befinden("heute kein Durchfall") == nil)
    }

    // MARK: Dauer

    @Test("Dauer aus Minuten, Stunden und Wörtern")
    func dauer() {
        #expect(TextRegeln.dauerMinuten("Laufband 10 min") == 10)
        #expect(TextRegeln.dauerMinuten("eine halbe Stunde Crosstrainer") == 30)
        #expect(TextRegeln.dauerMinuten("1,5 h Radfahren") == 90)
        #expect(TextRegeln.dauerMinuten("1h30 laufen") == 90)
        #expect(TextRegeln.dauerMinuten("zwei Stunden Wandern") == 120)
        #expect(TextRegeln.dauerMinuten("eine Viertelstunde Yoga") == 15)
        #expect(TextRegeln.dauerMinuten("1 yfood Happy Banana") == nil)
        #expect(TextRegeln.dauerMinuten("Kreatin 5 g") == nil)
    }

    // MARK: Training und Essen

    @Test("Laufband 10 min ist Training mit Dauer")
    func training() {
        let e = TextRegeln.einordnen("Laufband 10 min")
        #expect(e.art == .training && e.trainingDauerMin == 10 && e.trainingUebung == "Laufband")
        #expect(e.essenText == nil && e.sicher)
    }

    @Test("1 yfood Happy Banana ist Essen, ohne Dauer")
    func essen() {
        let e = TextRegeln.einordnen("1 yfood Happy Banana")
        #expect(e.art == .essen && e.trainingDauerMin == nil && e.sicher)
        #expect(e.essenText == "1 yfood Happy Banana")
    }

    @Test("Getränk, Supplement, Waage")
    func weitere() {
        #expect(TextRegeln.einordnen("Kaffee mit Hafermilch").art == .getraenk)
        #expect(TextRegeln.einordnen("Kreatin 5 g").art == .supplement)
        #expect(TextRegeln.einordnen("Waage 82,4 kg").art == .waage)
    }

    @Test("Unklar und gemischt: nicht sicher, Vorschlag gilt")
    func unklar() {
        let u = TextRegeln.einordnen("hab Hunger", vorschlag: .sonstiges)
        #expect(!u.sicher && u.art == .sonstiges)
        let g = TextRegeln.einordnen("Pizza gegessen, danach Bauchweh")
        #expect(!g.sicher && g.befinden?.art == "bauchschmerzen" && g.essenText == "Pizza gegessen")
    }

    @Test("Ohne Modell bleibt es bei den Regeln")
    func ohneModellEinordnen() async {
        let e = await TextVerstehen.einordnen("Laufband 10 min")
        #expect(e.art == .training && e.trainingDauerMin == 10)
    }

    @Test("Modellantwort wird vorsichtig übernommen")
    func zusammenfuehren() {
        let fest = TextRegeln.einordnen("Plank")
        let t = TextVerstehen.zusammen(fest: fest, modell: .init(art: "training", dauerMin: 20, uebung: "Plank"), text: "Plank 20 Minuten")
        #expect(t.art == .training && t.trainingDauerMin == 20)
        let b = TextVerstehen.zusammen(fest: TextRegeln.einordnen("mir ist komisch"),
                                       modell: .init(art: "befinden", befindenArt: "uebelkeit", befindenStaerke: 9), text: "mir ist komisch")
        #expect(b.art == .sonstiges && b.befinden == BefindenAngabe(art: "uebelkeit", staerke: nil))
        // Umgeschriebener Essenstext vom Modell wird verworfen.
        let e = TextVerstehen.zusammen(fest: TextRegeln.einordnen("Zeug"), modell: .init(art: "essen", essenText: "Spaghetti"), text: "Zeug")
        #expect(e.art == .essen && e.essenText == "Zeug")
    }

    // MARK: Leitplanken

    @Test("Zahlen im Text werden deutsch gelesen")
    func zahlenLesen() {
        #expect(TextLeitplanken.zahlen(in: "1.850 kcal, 2,1 l und 112 g") == [1850, 2.1, 112])
        #expect(TextLeitplanken.zahlen(in: "1.234,5") == [1234.5])
    }

    @Test("Erfundene Zahl fällt durch, gerundete erlaubte Zahl besteht")
    func zahlenPruefen() {
        let erlaubt: [Double] = [1850, 2140, 2.14]
        #expect(TextLeitplanken.pruefe(text: "Bisher 1.850 kcal.", erlaubteZahlen: erlaubt))
        #expect(TextLeitplanken.pruefe(text: "Rund 1.860 kcal und 2,1 l.", erlaubteZahlen: erlaubt))
        #expect(TextLeitplanken.pruefe(text: "Etwa 2 l getrunken.", erlaubteZahlen: erlaubt))
        #expect(!TextLeitplanken.pruefe(text: "Bisher 2.400 kcal.", erlaubteZahlen: erlaubt))
        #expect(!TextLeitplanken.pruefe(text: "Du hast 3 l getrunken.", erlaubteZahlen: erlaubt))
        #expect(!TextLeitplanken.pruefe(text: "Bisher 1.850 kcal und 77 g Eiweiß.", erlaubteZahlen: erlaubt))
    }

    @Test("Diagnose, Moral, Emoji, Länge und leerer Text fallen durch")
    func verboten() {
        #expect(!TextLeitplanken.pruefe(text: "Das klingt nach einer Krankheit.", erlaubteZahlen: []))
        #expect(!TextLeitplanken.pruefe(text: "Frag nach einer Diagnose.", erlaubteZahlen: []))
        #expect(!TextLeitplanken.pruefe(text: "Nimm ein Medikament.", erlaubteZahlen: []))
        #expect(!TextLeitplanken.pruefe(text: "Das war ein Ausrutscher.", erlaubteZahlen: []))
        #expect(!TextLeitplanken.pruefe(text: "Stark gemacht 💪", erlaubteZahlen: []))
        #expect(!TextLeitplanken.pruefe(text: "", erlaubteZahlen: []))
        #expect(!TextLeitplanken.pruefe(text: String(repeating: "a", count: 300), erlaubteZahlen: [], maxLaenge: 200))
        #expect(TextLeitplanken.pruefe(text: "Sprich bei Beschwerden mit deiner Hausärztin.", erlaubteZahlen: []))
    }

    @Test("Abnehmen: kein Rat zu weniger Essen, wenn das Limit zu niedrig ist")
    func wenigerEssen() {
        let t = "Iss heute am besten weniger essen am Abend."
        #expect(!TextLeitplanken.pruefe(text: t, erlaubteZahlen: [], verbieteWenigerEssen: true))
        #expect(!TextLeitplanken.pruefe(text: "Das kannst du morgen wettmachen.", erlaubteZahlen: []))
        let z = Ziele(kcal: 1400, eiweissG: 120)
        let zuNiedrig = TagesLage(heute: Heute(datum: "2026-11-26", kcal: 1000), ziele: z, zielArt: .hoechstens, untergrenzeKcal: 1500)
        #expect(zuNiedrig.verbieteWenigerEssen)
        let ok = TagesLage(heute: Heute(datum: "2026-11-26", kcal: 1600), ziele: Ziele(kcal: 1800), zielArt: .hoechstens, untergrenzeKcal: 1500)
        #expect(!ok.verbieteWenigerEssen)
        let aufbau = TagesLage(heute: Heute(datum: "2026-11-26", kcal: 1000), ziele: z, zielArt: .mindestens, untergrenzeKcal: 1500)
        #expect(!aufbau.verbieteWenigerEssen)
    }

    // MARK: Ersatztexte

    func lage(stunde: Int = 20) -> TagesLage {
        TagesLage(heute: Heute(datum: "2026-11-26", kcal: 1850, eiweissG: 112, trinkenMl: 2140),
                  ziele: Ziele(kcal: 2200, eiweissG: 140, trinkenMl: 2500), zielArt: .mindestens, jetzt: abends(stunde))
    }

    @Test("Ersatznotiz enthält die richtigen Zahlen und besteht die Leitplanken")
    func ersatzNotiz() {
        let l = lage()
        let t = l.ersatzNotiz
        #expect(t.contains("1.850") && t.contains("112") && t.contains("2,1"))
        #expect(t.contains("nächster Schritt"))
        #expect(TextLeitplanken.pruefe(text: t, erlaubteZahlen: l.erlaubteZahlen, maxLaenge: 200))
    }

    @Test("Ersatz-Abendbericht: kurz, mit Zahlen, besteht die Leitplanken")
    func ersatzAbend() {
        let l = lage()
        let t = l.ersatzAbend
        #expect(t.count <= 220)
        #expect(t.contains("1.850") && t.contains("28 g") && t.contains("Tipp"))
        #expect(TextLeitplanken.pruefe(text: t, erlaubteZahlen: l.erlaubteZahlen, maxLaenge: 220))
    }

    @Test("Abnehmen und zu wenig erfasst: Hinweis statt Lob oder Spielraum")
    func zuWenig() {
        let l = TagesLage(heute: Heute(datum: "2026-11-26", kcal: 900, eiweissG: 60), ziele: Ziele(kcal: 1800, eiweissG: 120),
                          zielArt: .hoechstens, untergrenzeKcal: 1500, jetzt: abends())
        #expect(l.zuWenigErfasst)
        #expect(l.ersatzNotiz.contains("zu wenig") && l.ersatzNotiz.contains("900"))
        #expect(!l.ersatzAbend.contains("Spielraum"))
        #expect(TextLeitplanken.pruefe(text: l.ersatzAbend, erlaubteZahlen: l.erlaubteZahlen, maxLaenge: 220, verbieteWenigerEssen: true))
    }

    @Test("Nichts eingetragen")
    func leer() {
        let l = TagesLage(heute: nil, ziele: Ziele(kcal: 2000), zielArt: .mindestens, jetzt: abends(9))
        #expect(!l.hatEintraege && l.ersatzNotiz.contains("Frühstück"))
    }

    // MARK: Modell-Ablauf mit Attrappe

    @Test("Ohne Modell kommt der Ersatztext")
    func ohneModellNotiz() async {
        let l = lage()
        let t = await ScottyTexte.scottyNotiz(heute: Heute(datum: "2026-11-26", kcal: 1850, eiweissG: 112, trinkenMl: 2140),
                                            ziele: Ziele(kcal: 2200, eiweissG: 140, trinkenMl: 2500), zielArt: .mindestens,
                                            jetzt: abends(), schreiber: ohneModell)
        #expect(t == l.ersatzNotiz)
    }

    @Test("Modelltext mit erfundener Zahl wird durch den Ersatz ersetzt, guter Text bleibt")
    func modellGeprueft() async {
        let heute = Heute(datum: "2026-11-26", kcal: 1850, eiweissG: 112, trinkenMl: 2140)
        let ziele = Ziele(kcal: 2200, eiweissG: 140, trinkenMl: 2500)
        let l = lage()
        let schlecht = await ScottyTexte.scottyNotiz(heute: heute, ziele: ziele, zielArt: .mindestens, jetzt: abends(),
                                                   schreiber: { _, _ in "Du hast 3.000 kcal geschafft." })
        #expect(schlecht == l.ersatzNotiz)
        let diagnose = await ScottyTexte.scottyNotiz(heute: heute, ziele: ziele, zielArt: .mindestens, jetzt: abends(),
                                                   schreiber: { _, _ in "Das sieht nach einer Krankheit aus." })
        #expect(diagnose == l.ersatzNotiz)
        let gut = await ScottyTexte.scottyNotiz(heute: heute, ziele: ziele, zielArt: .mindestens, jetzt: abends(),
                                              schreiber: { _, _ in "Bisher 1.850 kcal, gönn dir noch einen Skyr." })
        #expect(gut == "Bisher 1.850 kcal, gönn dir noch einen Skyr.")
    }

    @Test("Abendbericht: zu langer Modelltext fällt durch")
    func abendLang() async {
        let heute = Heute(datum: "2026-11-26", kcal: 1850, eiweissG: 112, trinkenMl: 2140)
        let ziele = Ziele(kcal: 2200, eiweissG: 140, trinkenMl: 2500)
        let t = await ScottyTexte.abendbericht(heute: heute, ziele: ziele, zielArt: .mindestens, jetzt: abends(),
                                              schreiber: { _, _ in String(repeating: "Gut. ", count: 80) })
        #expect(t == lage().ersatzAbend && t.count <= 220)
    }

    @Test("Wochen-Aufgefallen: Ersatz mit den richtigen Zahlen, sonst nil")
    func woche() async {
        let z = WochenZahlen(tageMitEintraegen: 5, kcalZiel: 2200, eiweissZielG: 140, tageUnterEiweissZiel: 3)
        let t = await ScottyTexte.wocheAufgefallen(zahlen: z, schreiber: ohneModell)
        #expect(t == "An 3 von 5 Tagen lag das Eiweiß unter deinem Ziel von 140 g.")
        let nichts = await ScottyTexte.wocheAufgefallen(zahlen: WochenZahlen(tageMitEintraegen: 1), schreiber: ohneModell)
        #expect(nichts == nil)
        let falsch = await ScottyTexte.wocheAufgefallen(zahlen: z, schreiber: { _, _ in "An 4 von 5 Tagen zu wenig." })
        #expect(falsch == t)
    }

    @Test("Zahlformat: alle Formen an einer Stelle (B5)")
    func zahlformat() {
        #expect(Zahlformat.zahl(1234.5, stellen: 1) == "1.234,5" && Zahlformat.zahl(52) == "52")
        #expect(Zahlformat.zahl(52.25, stellen: 2) == "52,25")
        #expect(Zahlformat.fest(77) == "77,0" && Zahlformat.fest(12345.678, stellen: 2) == "12.345,68")
        #expect(Zahlformat.ganz(1850) == "1.850" && Zahlformat.ganz(2.5) == "3" && Zahlformat.ganz(-1850) == "-1.850")
        #expect(Zahlformat.gewicht(52.5) == "52,5" && Zahlformat.gewicht(50) == "50")
        #expect(Zahlformat.liter(2140) == "2,1" && Zahlformat.liter(2000) == "2" && Zahlformat.liter(330) == "0,3")
    }

    @Test("F39: eine Zahlform überall – Gewicht eine Stelle, Liter ohne „,0“, kcal mit Tausenderpunkt, gleich gerundet")
    func zahlformEinheitlich() {
        // Gewicht 52,25 kg: Ansichten, Sätze-Text und Plan gleich (vorher „52,25“ gegen „52,2“).
        #expect(Zahlformat.gewicht(52.25) == "52,3")
        let saetze = [Satz(gewichtKg: 52.25, wiederholungen: 8), Satz(gewichtKg: 52.25, wiederholungen: 8)]
        #expect(TrainingsRechnung.satzText(saetze) == "2 × 8 mit 52,3 kg")
        #expect(Formate.saetze(saetze) == "2 × 8 mit 52,3 kg")
        let punkt = VerlaufsPunkt(datum: "2026-11-30", bestesGewichtKg: 52.25, besteWiederholungen: 8, volumenKg: nil)
        #expect(UebersichtRechnung.bestText(punkt) == "52,3 kg × 8")
        // Liter: Texte, Wochenrückblick und Ansichten gleich (vorher „2,1“ gegen „2,2“).
        #expect(Zahlformat.liter(2150) == "2,2" && WochenKarten.liter(2150) == "2,2" && UebersichtRechnung.liter(2150) == "2,2")
        #expect(Zahlformat.liter(2000) == "2" && WochenKarten.liter(2000) == "2" && UebersichtRechnung.liter(2000) == "2")
        // Tausenderpunkt auch im Ergebnis-Satz des Tagesstands (vorher „1234 kcal“).
        let pizza = GeraeteZentraleTests.essen("Pizza", kcal: 1234, eiweiss: 40)
        let w = GeraeteZentrale.Wertung(art: .essen, posten: [pizza], ergebnis: nil, beschreibung: "Pizza", revision: 1,
                                        vonAussen: false)
        #expect(GeraeteZentrale.ergebnisText(w, eintrag: GeraeteZentraleTests.eintrag("p", Testzeit.jetzt, .essen))
                == "Pizza · 1.234 kcal · 40 g Eiweiß · Quelle: Tabelle")
        // Gleich gerundet: kaufmännisch an der Dezimalschreibweise, nie „-0“.
        #expect(Zahlformat.zahl(0.25, stellen: 1) == "0,3" && Zahlformat.zahl(0.35, stellen: 1) == "0,4")
        #expect(Zahlformat.fest(2.25) == "2,3" && Zahlformat.ganz(2.5) == "3")
        #expect(Zahlformat.ganz(-0.4) == "0" && Zahlformat.fest(-0.04) == "0,0" && Zahlformat.zahl(-0.4, stellen: 1) == "-0,4")
    }

    @Test("Textformen: alle an einer Stelle (B7)")
    func textformen() {
        let t = "Große Brötchen, 2,5 kg"
        #expect(Textform.glatt(t) == "grosse brotchen, 2,5 kg")
        #expect(Textform.suche(t) == "grosse brotchen, 2,5 kg")
        #expect(Textform.ascii(t) == "grosse brotchen 2 5 kg")
        #expect(Textform.kompakt(t) == "grossebroetchen25kg")
        let u = "Café-Crème Ruder-Gerät"
        #expect(Textform.glatt(u) == "cafe-creme ruder-gerat")
        #expect(Textform.suche(u) == "cafe creme ruder gerat")
        #expect(Textform.kompakt(u) == "cafécrèmerudergeraet")
        #expect(Textform.ohneAkzente(Textform.kompakt(u)) == "cafecremerudergeraet")
    }

    @Test("F40: Die Textformen schreiben Umlaute verschieden (heutige Werte festgehalten)")
    func textformenAbweichung() {
        let t = "Rudergerät"
        #expect([Textform.glatt(t), Textform.suche(t), Textform.ascii(t)] == ["rudergerat", "rudergerat", "rudergerat"])
        #expect(Textform.kompakt(t) == "rudergeraet")
        // Ausgeschrieben: nur `suche` macht aus „ae“ ein „a“.
        #expect(Textform.suche("Rudergeraet") == "rudergerat" && Textform.glatt("Rudergeraet") == "rudergeraet")
    }

    @Test("Tippfehler beim Cappuccino: der Text „Hatte einen cappuchino“ (1.12.) ist ein Getränk, nicht Essen")
    func cappuchino() {
        for t in ["Hatte einen cappuchino", "Capuccino", "Cappuccino"] {
            let e = TextRegeln.einordnen(t)
            #expect(e.art == .getraenk && e.sicher, "\(t): \(e.art)")
        }
    }

    @Test("F40: Stichwörter stehen in derselben Form wie die Eingabe (ascii: ü → u), ausgeschrieben nur zusätzlich")
    func stichwoerterInEingabeForm() {
        // Vorher standen „maessig“ und „muesli“ nur ausgeschrieben da; `Textform.ascii` macht aus „mäßig“ aber „massig“.
        #expect(TextRegeln.befinden("mäßig müde") == BefindenAngabe(art: "muede", staerke: 2))
        #expect(TextRegeln.befinden("maessig muede") == BefindenAngabe(art: "muede", staerke: 2))
        for t in ["Müsli", "Muesli"] {
            let e = TextRegeln.einordnen(t)
            #expect(e.art == .essen && e.sicher, "\(t) nicht sicher als Essen erkannt")
        }
        // Jede Liste: Wörter in ascii-Form; wer „ae/oe/ue“ ausschreibt, hat auch die Form mit „a/o/u“ daneben.
        let listen: [[String]] = TextRegeln.befindenRegeln.map(\.staemme) + [
            Array(TextRegeln.staerke1), Array(TextRegeln.staerke2), Array(TextRegeln.staerke3), Array(TextRegeln.verneinung),
            TextRegeln.trainingWoerter.map(\.stamm), Array(TextRegeln.trainingExakt.keys), TextRegeln.supplementStaemme,
            TextRegeln.getraenkStaemme, Array(TextRegeln.getraenkExakt), TextRegeln.essenStaemme,
            Array(TextRegeln.essenExakt), TextRegeln.waageStaemme,
        ]
        for liste in listen {
            for wort in liste {
                let kern = wort.trimmingCharacters(in: .whitespaces)
                #expect(Textform.ascii(kern) == kern, "nicht in ascii-Form: \(wort)")
                var schlicht = wort
                for (a, b) in [("ae", "a"), ("oe", "o"), ("ue", "u")] { schlicht = schlicht.replacingOccurrences(of: a, with: b) }
                #expect(schlicht == wort || liste.contains(schlicht), "nur ausgeschrieben: \(wort)")
            }
        }
    }
}
