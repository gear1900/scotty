import Foundation
import Testing
@testable import Scotty

/// Spur E: Tagesstand auf dem Gerät (`GeraeteZentrale`, `GeraeteZentraleLauf`).
@Suite("Tagesstand auf dem Gerät")
struct GeraeteZentraleTests {
    static let kalender: Calendar = {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return k
    }()

    /// Zeitpunkt im November 2026 (Berlin). Der 26.11.2026 ist ein Donnerstag.
    static func zeit(_ tag: Int, _ stunde: Int, _ minute: Int = 0) -> Date {
        kalender.date(from: DateComponents(year: 2026, month: 11, day: tag, hour: stunde, minute: minute))!
    }

    static func eintrag(_ id: String, _ zeit: Date, _ art: Art, notiz: String = "", training: TrainingsAngabe? = nil,
                        revision: Int = 1, gruppe: String? = nil) -> Eintrag {
        Eintrag(id: id, revision: revision, aufgenommen: zeit, artVermutung: art, notiz: notiz, training: training,
                mitFoto: false, gruppe: gruppe)
    }

    static func auswertung(_ id: String, _ art: Art, _ posten: [GeraetPosten], beschreibung: String = "",
                           revision: Int = 1, befinden: BefindenAngabe? = nil) -> GeraetAuswertung {
        GeraetAuswertung(eintragId: id, revision: revision, erzeugt: zeit(1, 12), art: art, weg: .text, posten: posten,
                         sicherheit: "mittel", beschreibung: beschreibung, befinden: befinden, modell: "ohne Modell",
                         sekunden: 0.1)
    }

    static func essen(_ name: String, kcal: Double, eiweiss: Double, quelle: NaehrwertQuelle = .tabelle) -> GeraetPosten {
        GeraetPosten(name: name, menge: 200, kcal: kcal, eiweissG: eiweiss, kohlenhydrateG: 10, fettG: 5, quelle: quelle)
    }

    static func getraenk(_ name: String, ml: Double, kcal: Double = 0, koffein: Double? = nil) -> GeraetPosten {
        GeraetPosten(name: name, menge: ml, einheit: "ml", kcal: kcal, koffeinMg: koffein, istGetraenk: true, quelle: .tabelle)
    }

    static func rechne(_ e: ZentraleEingabe, _ jetzt: Date) -> Stand {
        GeraeteZentrale.rechne(e, jetzt: jetzt, kalender: kalender)
    }

    /// Kleiner Plan: zwei Katalogübungen, freitags Latziehen.
    static let plan = GeraetePlan(
        supplements: ["Kreatin"],
        training: PlanTraining(standardSaetze: 3, steigerungKg: 2.5, wochenplan: [
            "fr": PlanTag(titel: "Rücken", hinweis: "Ruhig atmen.",
                          uebungen: [PlanUebung(uebung: "Lat Pulldown", saetze: 3, wiederholungen: 10)]),
        ]),
        katalog: [
            "Latziehen": PlanKatalogUebung(muskelgruppe: "Rücken", synonyme: ["Lat Pulldown"], geraet: "kabel",
                                           schrittKg: 2.5, muskeln: .init(haupt: ["lat", "quatsch"], neben: ["bizeps", "lat"]),
                                           film: "latzug"),
            "Seitheben Maschine": PlanKatalogUebung(muskelgruppe: "Schulter", geraet: "maschine",
                                                    start: .init(gewichtKg: 5, wiederholungen: 12)),
        ])

    // MARK: Essen

    @Test("Essen aus der Auswertung der App zählt, ohne Auswertung nicht")
    func essenAusAuswertung() throws {
        let e1 = Self.eintrag("e1", Self.zeit(26, 12, 30), .essen)
        let e2 = Self.eintrag("e2", Self.zeit(26, 13), .essen)
        let a1 = Self.auswertung("e1", .essen, [Self.essen("Rührei mit Proteinkäse", kcal: 420, eiweiss: 32)],
                                 beschreibung: "Rührei mit Proteinkäse")
        let s = Self.rechne(ZentraleEingabe(eintraege: [e1, e2], auswertungen: ["e1": a1]), Self.zeit(26, 20))
        let h = try #require(s.heute)
        #expect(h.datum == "2026-11-26")
        #expect(h.kcal == 420 && h.eiweissG == 32 && h.kohlenhydrateG == 10 && h.fettG == 5)
        #expect(h.mahlzeiten.map(\.eintragId) == ["e1"])
        #expect(h.mahlzeiten.first?.titel == "Rührei mit Proteinkäse")
        #expect(s.verarbeitet.map(\.id) == ["e1"])
        #expect(s.verarbeitet.first?.ergebnis == "Rührei mit Proteinkäse · 420 kcal · 32 g Eiweiß · Quelle: Tabelle")
        #expect(s.status(fuer: e1) == .ausgewertet(art: .essen, ergebnis: s.verarbeitet[0].ergebnis))
        #expect(s.status(fuer: e2) == .wartet)
        #expect(s.heuteIstAktuell(jetzt: Self.zeit(26, 20), kalender: Self.kalender))
    }

    @Test("Einträge vor dem Fenster von „verarbeitet“ (30 Tage) warten nicht, der Zähler bleibt richtig (F1)")
    func alteEintraegeWartenNicht() throws {
        let k = Self.kalender
        func z(_ monat: Int, _ tag: Int, _ stunde: Int) -> Date {
            k.date(from: DateComponents(year: 2026, month: monat, day: tag, hour: stunde))!
        }
        let jetzt = z(12, 20, 14)                                   // Fenster: 21.11. bis 20.12.
        let alt = Self.eintrag("alt", z(11, 10, 12), .essen)        // 40 Tage alt
        let rand = Self.eintrag("rand", z(11, 21, 1), .essen)       // 1 Uhr nachts: Bio-Tag 20.11., vor dem Fenster
        let drin = Self.eintrag("drin", z(11, 21, 13), .essen)      // erster Tag des Fensters
        let neu = Self.eintrag("neu", z(12, 20, 12), .essen)
        let offen = Self.eintrag("offen", z(12, 20, 13), .essen)    // heute, noch ohne Auswertung
        let alle = [alt, rand, drin, neu, offen]
        var aus: [String: GeraetAuswertung] = [:]
        for e in [alt, rand, drin, neu] { aus[e.id] = Self.auswertung(e.id, .essen, [Self.essen("Brot", kcal: 200, eiweiss: 8)]) }
        let s = Self.rechne(ZentraleEingabe(eintraege: alle, auswertungen: aus), jetzt)
        #expect(Set(s.verarbeitet.map(\.id)) == ["drin", "neu"])
        #expect(s.verarbeitetAb(kalender: k) == z(11, 21, 0))

        // Bio-Tag wie die Zentrale ohne Band: vor 4 Uhr zählt der Vortag.
        let tagVon: (Date) -> Date = { d in k.startOfDay(for: k.component(.hour, from: d) < 4 ? d.addingTimeInterval(-86_400) : d) }
        let status = { (e: Eintrag) in s.status(fuer: e, tagVon: tagVon, kalender: k) }
        #expect(!status(alt).istWartend)
        #expect(!status(rand).istWartend)
        #expect(status(drin) == s.status(fuer: drin))
        #expect(status(offen) == .wartet)
        #expect(EintragsStatus.wartend(alle, status: status) == 1)
        // Gegenprobe, so zählte die Übersicht vorher: die beiden alten Einträge warteten wieder.
        #expect(EintragsStatus.wartend(alle, status: { s.status(fuer: $0) }) == 3)
        // Ohne `heute` (kein Stand des Tages) bleibt es beim einfachen Status.
        #expect(Stand().status(fuer: alt, tagVon: tagVon, kalender: k) == .wartet)
    }

    @Test("Wasser als Getränk: Trinken, Getränkeliste, Ergebnis „Wasser 0,5 l“")
    func wasser() throws {
        let e = Self.eintrag("w1", Self.zeit(26, 10), .getraenk, notiz: "Wasser 0,5 l")
        let a = Self.auswertung("w1", .getraenk, [Self.getraenk("Wasser", ml: 500)])
        let s = Self.rechne(ZentraleEingabe(eintraege: [e], auswertungen: ["w1": a]), Self.zeit(26, 20))
        let h = try #require(s.heute)
        #expect(h.trinkenMl == 500 && h.kcal == 0)
        #expect(h.getraenke.map(\.titel) == ["Wasser"] && h.getraenke.first?.eintragId == "w1")
        #expect(h.mahlzeiten.isEmpty)
        #expect(s.verarbeitet.first?.ergebnis == "Wasser 0,5 l")
    }

    @Test("Befinden und Supplement: Ergebnis-Satz und Kreatin genommen")
    func befindenUndSupplement() throws {
        let b = Self.eintrag("b1", Self.zeit(26, 15), .sonstiges, notiz: "total müde")
        let ab = Self.auswertung("b1", .sonstiges, [], befinden: BefindenAngabe(art: "muede", staerke: 2))
        // Kreatin-Knopf: Text-Eintrag „Kreatin 5 g“, noch ohne Auswertung – zählt trotzdem als genommen.
        let k = Self.eintrag("k1", Self.zeit(26, 8), .supplement, notiz: "Kreatin 5 g")
        let v = Self.eintrag("v1", Self.zeit(26, 8, 5), .supplement, notiz: "Vitamin D")
        let s = Self.rechne(ZentraleEingabe(eintraege: [b, k, v], auswertungen: ["b1": ab], plan: Self.plan), Self.zeit(26, 20))
        #expect(s.verarbeitung(fuer: "b1")?.ergebnis == "Befinden notiert: müde")
        #expect(s.heute?.supplements == [SupplementStatus(name: "Kreatin", genommen: true),
                                         SupplementStatus(name: "Vitamin D", genommen: true)])
    }

    // MARK: Rückmeldungen

    @Test("Rückmeldung schlägt die Auswertung nur mit Schalter oder Annahme, und nur bei passender Revision")
    func rueckmeldungVorrang() throws {
        let e = Self.eintrag("e1", Self.zeit(26, 12), .essen, revision: 2)
        let a = Self.auswertung("e1", .essen, [Self.essen("Nudeln", kcal: 420, eiweiss: 15)], revision: 2)
        let r = Rueckmeldung(erzeugt: Self.zeit(26, 13), quelle: "Claude", eintraege: [
            RueckmeldungEintrag(eintragId: "e1", revision: 2, art: .essen,
                                posten: [Self.essen("Nudeln mit Pesto", kcal: 610, eiweiss: 18, quelle: .schaetzung)],
                                ergebnis: "Nudeln mit Pesto · 610 kcal · 18 g Eiweiß · Quelle: Claude"),
        ])
        var ein = ZentraleEingabe(eintraege: [e], auswertungen: ["e1": a], rueckmeldungen: [r])
        #expect(Self.rechne(ein, Self.zeit(26, 20)).heute?.kcal == 420)

        ein.immerUebernehmen = true
        let mitSchalter = Self.rechne(ein, Self.zeit(26, 20))
        #expect(mitSchalter.heute?.kcal == 610)
        #expect(mitSchalter.verarbeitet.first?.ergebnis == "Nudeln mit Pesto · 610 kcal · 18 g Eiweiß · Quelle: Claude")

        ein.immerUebernehmen = false
        ein.angenommen = ["e1"]   // nur die id reicht nicht mehr (Annahme gilt je Inhalt)
        #expect(Self.rechne(ein, Self.zeit(26, 20)).heute?.kcal == 420)
        ein.angenommen = [GeraeteZentrale.annahmeSchluessel(r.eintraege[0])]
        #expect(Self.rechne(ein, Self.zeit(26, 20)).heute?.kcal == 610)
        var andere = r
        andere.eintraege[0].posten?[0].kcal = 700
        ein.rueckmeldungen = [andere]   // neue Werte der KI: wieder offener Vorschlag
        #expect(Self.rechne(ein, Self.zeit(26, 20)).heute?.kcal == 420)
        ein.rueckmeldungen = [r]

        // Eintrag seitdem geändert (Revision 3): die alte Rückmeldung gilt nicht mehr.
        ein.immerUebernehmen = true
        ein.eintraege = [Self.eintrag("e1", Self.zeit(26, 12), .essen, revision: 3)]
        #expect(Self.rechne(ein, Self.zeit(26, 20)).heute?.kcal == 420)

        // Revision `nil` = egal.
        var ohneRevision = r
        ohneRevision.eintraege[0].revision = nil
        ein.rueckmeldungen = [ohneRevision]
        #expect(Self.rechne(ein, Self.zeit(26, 20)).heute?.kcal == 610)
    }

    @Test("Offene Vorschläge und Annehmen")
    func vorschlaegeAnnehmen() throws {
        let tmp = TempOrdner()
        let ort = Ablageort(documents: tmp.url)
        let e = Self.eintrag("e1", Self.zeit(26, 12), .essen)
        let r = Rueckmeldung(erzeugt: Self.zeit(26, 13), quelle: "Claude",
                             eintraege: [RueckmeldungEintrag(eintragId: "e1", revision: 1, art: .essen, ergebnis: "Brot")])
        try Dateien.schreibeAtomar(try JSONFormat.kodierer(.geraet).encode(r),
                                   nach: ort.rueckmeldungOrdner.appendingPathComponent("2026-11-26.json"))
        #expect(GeraeteZentraleLauf.offeneVorschlaege(ort: ort, eintraege: [e]).map(\.eintragId) == ["e1"])
        try GeraeteZentraleLauf.annehmen(ids: ["E1"], ort: ort)
        #expect(GeraeteZentraleLauf.leseAngenommen(ort: ort) == [GeraeteZentrale.annahmeSchluessel(r.eintraege[0])])
        #expect(GeraeteZentraleLauf.offeneVorschlaege(ort: ort, eintraege: [e]).isEmpty)
    }

    // MARK: Bio-Tag und Koffein

    @Test("Bio-Tag: nach Mitternacht zählt bis zum Einschlafen noch der Vortag")
    func bioTag() throws {
        let snack = Self.eintrag("s1", Self.zeit(27, 0, 40), .essen)
        let a = Self.auswertung("s1", .essen, [Self.essen("Chips", kcal: 200, eiweiss: 3)])
        var ein = ZentraleEingabe(eintraege: [snack], auswertungen: ["s1": a])

        // Ohne Band vor 4 Uhr: Vortag.
        let nachts = Self.rechne(ein, Self.zeit(27, 1))
        #expect(nachts.heute?.datum == "2026-11-26")
        #expect(nachts.heute?.kcal == 200)
        // Vormittags ohne Band: Kalendertag, der Snack um 0:40 gehört zum Vortag.
        let morgens = Self.rechne(ein, Self.zeit(27, 9))
        #expect(morgens.heute?.datum == "2026-11-27")
        #expect(morgens.heute?.kcal == 0)
        #expect(morgens.tage.last?.datum == "2026-11-27")
        #expect(morgens.tage.first { $0.datum == "2026-11-26" }?.kcal == 200)

        // Mit Band: eingeschlafen um 1:30. Um 1:10 ist noch Vortag, um 9:00 der neue Tag.
        var nacht = BandTag(datum: "2026-11-27")
        nacht.schlafVon = Self.zeit(27, 1, 30)
        ein.band = [nacht]
        #expect(Self.rechne(ein, Self.zeit(27, 1, 10)).heute?.datum == "2026-11-26")
        #expect(Self.rechne(ein, Self.zeit(27, 9)).heute?.datum == "2026-11-27")
        // Noch wach um 5 Uhr ohne Nacht vom Band: Kalendertag (wie band.py).
        ein.band = []
        #expect(Self.rechne(ein, Self.zeit(27, 5)).heute?.datum == "2026-11-27")
        // Ab 12 Uhr immer der Kalendertag.
        #expect(Self.rechne(ein, Self.zeit(27, 12)).heute?.datum == "2026-11-27")
    }

    @Test("Koffein: Uhrzeiten, letztes Koffein und Übertrag vom Vortag")
    func koffein() throws {
        let gestern = Self.eintrag("k0", Self.zeit(26, 16, 50), .getraenk)
        let heute = Self.eintrag("k1", Self.zeit(27, 8), .getraenk)
        let wasser = Self.eintrag("k2", Self.zeit(27, 9), .getraenk)
        let ein = ZentraleEingabe(eintraege: [gestern, heute, wasser], auswertungen: [
            "k0": Self.auswertung("k0", .getraenk, [Self.getraenk("Kaffee", ml: 250, kcal: 5, koffein: 80)]),
            "k1": Self.auswertung("k1", .getraenk, [Self.getraenk("Espresso", ml: 30, kcal: 1, koffein: 60)]),
            "k2": Self.auswertung("k2", .getraenk, [Self.getraenk("Wasser", ml: 500)]),
        ])
        let s = Self.rechne(ein, Self.zeit(27, 10))
        let h = try #require(s.heute)
        #expect(h.datum == "2026-11-27")
        #expect(h.koffeinMg == 60 && h.trinkenMl == 530)
        #expect(h.letztesKoffein == Self.zeit(27, 8))
        #expect(h.koffeinVortag.map(\.koffeinMg) == [80])
        #expect(h.koffeinVortag.map(\.zeit) == [Self.zeit(26, 16, 50)])
        #expect(h.getraenke.map(\.titel) == ["Espresso", "Wasser"])
        #expect(s.verarbeitung(fuer: "k1")?.ergebnis == "Espresso 30 ml · 1 kcal · 60 mg Koffein · Quelle: Tabelle")
    }

    // MARK: Training

    @Test("Trainingseinheit mit Sätzen, Supersatz, Übungsstand, Katalog und Plan für heute")
    func training() throws {
        let t1 = TrainingsAngabe(uebung: "lat pulldown", uebungQuelle: .nutzer,
                                 saetze: Array(repeating: Satz(gewichtKg: 40, wiederholungen: 10), count: 3) + [Satz.leer],
                                 zweite: ZweiteUebungAngabe(art: .supersatz, uebung: "Seitheben Maschine", uebungQuelle: .nutzer,
                                                            saetze: [Satz(gewichtKg: 5, wiederholungen: 12),
                                                                     Satz(gewichtKg: 5, wiederholungen: 12)]))
        let t2 = TrainingsAngabe(uebung: "Latziehen", uebungQuelle: .plan, saetze: [Satz(gewichtKg: 42.5, wiederholungen: 8)])
        let e1 = Self.eintrag("t1", Self.zeit(25, 18), .training, training: t1, gruppe: "g1")
        let foto2 = Self.eintrag("t1b", Self.zeit(25, 18, 2), .training, gruppe: "g1")
        let e2 = Self.eintrag("t2", Self.zeit(25, 18, 20), .training, training: t2)
        let offen = Self.eintrag("t3", Self.zeit(25, 18, 30), .training,
                                 training: TrainingsAngabe(uebung: nil, uebungQuelle: .offen, saetze: [Satz(gewichtKg: 10, wiederholungen: 10)]))
        let s = Self.rechne(ZentraleEingabe(eintraege: [e2, foto2, e1, offen], plan: Self.plan), Self.zeit(27, 15))

        let einheit = try #require(s.training.einheiten.first)
        #expect(s.training.einheiten.count == 1)
        #expect(einheit.datum == "2026-11-25" && einheit.titel == "Rücken + Schulter")
        #expect(einheit.uebungen.map(\.uebung) == ["Latziehen", "Seitheben Maschine"])
        #expect(einheit.uebungen[0].saetze.count == 4 && einheit.uebungen[0].uhrzeit == "18:00")
        #expect(einheit.uebungen[0].verbund == .supersatz && einheit.uebungen[0].partner == "Seitheben Maschine")
        #expect(einheit.uebungen[1].partner == "Latziehen" && einheit.uebungen[1].saetze.count == 2)
        #expect(Tagebuch.bloecke(einheit, kalender: Self.kalender).first?.uebungen.count == 2)

        #expect(s.verarbeitung(fuer: "t1")?.ergebnis
                == "Latziehen · 3 × 10 mit 40 kg · Supersatz mit Seitheben Maschine 2 × 12 mit 5 kg")
        #expect(s.verarbeitung(fuer: "t1")?.art == .training)
        #expect(s.verarbeitung(fuer: "t2")?.ergebnis == "Latziehen · 1 × 8 mit 42,5 kg")
        #expect(s.verarbeitung(fuer: "t1b")?.ergebnis == "Latziehen · weiteres Foto")
        #expect(s.verarbeitung(fuer: "t3") == nil)
        #expect(s.tage.first { $0.datum == "2026-11-25" }?.trainiert == true)
        #expect(s.tage.first { $0.datum == "2026-11-26" }?.trainiert == false)

        let lat = try #require(s.training.uebung("Latziehen"))
        #expect(lat.muskelgruppe == "Rücken")
        #expect(lat.letzte?.datum == "2026-11-25" && lat.letzte?.saetze.count == 4)
        #expect(lat.verlauf == [VerlaufsPunkt(datum: "2026-11-25", bestesGewichtKg: 42.5, besteWiederholungen: 8, volumenKg: 1540)])

        let k = try #require(s.training.katalogEintrag("Latziehen"))
        #expect(k.vorschlag == KatalogUebung.Vorschlag(saetze: 4, wiederholungen: 10, gewichtKg: 40, quelle: "letztes_mal"))
        #expect(k.synonyme == ["Lat Pulldown"] && k.geraet == .kabel && k.film == "latzug")
        #expect(k.muskelnHaupt == ["lat"] && k.muskelnNeben == ["bizeps"])
        let sm = try #require(s.training.katalogEintrag("Seitheben Maschine"))
        #expect(sm.vorschlag?.quelle == "letztes_mal")

        // Freitag: Plan aus dem Wochenplan, Gewicht nach der letzten Einheit (40 kg × 10 geschafft? nein: 42,5 kg nur 1 Satz).
        let plan = try #require(s.training.planHeute)
        #expect(plan.titel == "Rücken")
        #expect(plan.uebungen == [PlanUebung(uebung: "Latziehen", saetze: 3, wiederholungen: 10, gewichtKg: 42.5)])
        #expect(plan.hinweis == "Ruhig atmen.")
    }

    @Test("Gewichtsvorschlag: geschafft -> Steigerung, Körpergewicht -> eine Wiederholung mehr")
    func gewichtsVorschlag() {
        let voll = Array(repeating: Satz(gewichtKg: 40, wiederholungen: 10), count: 3)
        let v = TrainingsRechnung.gewichtsVorschlag(zielSaetze: 3, zielWdh: 10, planGewicht: nil, letzte: voll, schritt: 2.5)
        #expect(v.gewichtKg == 42.5 && v.hinweis == "versuch 42,5 kg")
        let k = Array(repeating: Satz(gewichtKg: 0, wiederholungen: 12), count: 3)
        let w = TrainingsRechnung.gewichtsVorschlag(zielSaetze: 3, zielWdh: nil, planGewicht: nil, letzte: k, schritt: 2.5)
        #expect(w.gewichtKg == 0 && w.wiederholungen == 12 && w.hinweis == "versuch 1 Wdh. mehr")
        let ohne = TrainingsRechnung.gewichtsVorschlag(zielSaetze: 3, zielWdh: 8, planGewicht: 20, letzte: nil, schritt: 2.5)
        #expect(ohne.gewichtKg == 20 && ohne.hinweis == nil)
    }

    // MARK: Tage und Gewicht

    @Test("tage: 90 Tage, nicht erfasst = nil; gewicht: erste Messung je Tag, Health ergänzt")
    func tageUndGewicht() throws {
        let essen = Self.eintrag("a", Self.zeit(20, 12), .essen)
        let wasser = Self.eintrag("b", Self.zeit(21, 12), .getraenk)
        let ein = ZentraleEingabe(
            eintraege: [essen, wasser],
            auswertungen: ["a": Self.auswertung("a", .essen, [Self.essen("Brot", kcal: 300, eiweiss: 9)]),
                           "b": Self.auswertung("b", .getraenk, [Self.getraenk("Wasser", ml: 500)])],
            gesundheit: [GesundheitsTag(datum: "2026-11-21", schritte: 9000, schlafMin: 420),
                         GesundheitsTag(datum: "2026-11-23", gewichtKg: 78.24),
                         GesundheitsTag(datum: "2026-11-26", schritte: 4000, aktiveKcal: 210, schlafMin: 400, ruhepuls: 52,
                                        gewichtKg: 70)],
            gewicht: [Gewichtsmessung(datum: "2026-11-26", kg: 77.4, koerperfettProzent: 18.06),
                      Gewichtsmessung(datum: "2026-11-26", kg: 77.9),
                      Gewichtsmessung(datum: "2026-11-24", kg: 78.0)])
        let s = Self.rechne(ein, Self.zeit(26, 20))
        #expect(s.tage.count == 90)
        #expect(s.tage.first?.datum == "2026-08-29" && s.tage.last?.datum == "2026-11-26")
        let t20 = try #require(s.tage.first { $0.datum == "2026-11-20" })
        #expect(t20.kcal == 300 && t20.eiweissG == 9 && t20.trinkenMl == nil && t20.trainiert == false)
        let t21 = try #require(s.tage.first { $0.datum == "2026-11-21" })
        #expect(t21.kcal == nil && t21.trinkenMl == 500 && t21.schritte == 9000 && t21.schlafMin == 420)
        #expect(s.tage.first { $0.datum == "2026-11-22" }?.kcal == nil)

        #expect(s.gewicht.map(\.datum) == ["2026-11-23", "2026-11-24", "2026-11-26"])
        #expect(s.gewicht.map(\.kg) == [78.2, 78.0, 77.4])
        #expect(s.gewicht.last?.koerperfettProzent == 18.1)

        let h = try #require(s.heute)
        #expect(h.schritte == 4000 && h.aktiveKcal == 210 && h.schlafMin == 400 && h.ruhepuls == 52)
    }

    // MARK: Schreiben und Lesen

    @Test("Geschrieben und mit StandLeser wieder gelesen: identisch")
    func schreibenUndLesen() throws {
        let tmp = TempOrdner()
        let ort = Ablageort(documents: tmp.url)
        let jetzt = Self.zeit(27, 10, 15).addingTimeInterval(0.7)
        let eintraege = [
            Self.eintrag("e1", Self.zeit(27, 8, 0).addingTimeInterval(0.3), .essen),
            Self.eintrag("k0", Self.zeit(26, 16, 50), .getraenk),
            Self.eintrag("t1", Self.zeit(26, 18), .training,
                         training: TrainingsAngabe(uebung: "Latziehen", uebungQuelle: .plan,
                                                   saetze: [Satz(gewichtKg: 40, wiederholungen: 10, um: Self.zeit(26, 18, 1))])),
            Self.eintrag("r1", Self.zeit(27, 9), .essen),
        ]
        let auswertungen = [
            Self.auswertung("e1", .essen, [Self.essen("Haferflocken (mit Milch)", kcal: 380.4, eiweiss: 14.6)]),
            Self.auswertung("k0", .getraenk, [Self.getraenk("Kaffee", ml: 250, kcal: 5, koffein: 80)]),
        ]
        for a in auswertungen {
            try Dateien.schreibeAtomar(try JSONFormat.kodierer(.geraet).encode(a), nach: ort.geraetDatei(a.eintragId))
        }
        let r = Rueckmeldung(erzeugt: Self.zeit(27, 9, 30), quelle: "Claude",
                             eintraege: [RueckmeldungEintrag(eintragId: "r1", revision: 1, art: .essen,
                                                             posten: [Self.essen("Apfel", kcal: 80, eiweiss: 0)])],
                             scottyNotiz: "Gut gestartet.", datum: "2026-11-27")
        try Dateien.schreibeAtomar(try JSONFormat.kodierer(.geraet).encode(r), nach: ort.rueckmeldungOrdner.appendingPathComponent("r.json"))

        let stand = try GeraeteZentraleLauf.laufen(
            ort: ort, eintraege: eintraege, ziele: Ziele(kcal: 2300, eiweissG: 125, trinkenMl: 2500, koffeinMgMax: 400, schritte: 8000),
            gesundheit: [GesundheitsTag(datum: "2026-11-27", schritte: 1200)], gewicht: [Gewichtsmessung(datum: "2026-11-27", kg: 77.3)],
            immerUebernehmen: true, plan: Self.plan, jetzt: jetzt, kalender: Self.kalender)
        #expect(stand.heute?.kcal == 460)
        #expect(stand.heute?.scottyNotiz == "Gut gestartet.")
        #expect(stand.heute?.mahlzeiten.first?.titel == "Haferflocken")
        #expect(stand.heute?.koffeinVortag.count == 1)
        #expect(stand.verarbeitet.map(\.id) == ["r1", "e1", "t1", "k0"])

        guard case .daten(let daten) = StandLeser.ladeDatei(ort.standDatei) else {
            Issue.record("stand.json fehlt")
            return
        }
        let gelesen = try StandLeser.dekodiere(daten)
        #expect(gelesen == stand)
        #expect(gelesen.erzeugt == Self.zeit(27, 10, 15))

        // Unverändert am selben Tag: Datei bleibt, wie sie ist.
        let vorher = try Data(contentsOf: ort.standDatei)
        try GeraeteZentraleLauf.laufen(
            ort: ort, eintraege: eintraege, ziele: Ziele(kcal: 2300, eiweissG: 125, trinkenMl: 2500, koffeinMgMax: 400, schritte: 8000),
            gesundheit: [GesundheitsTag(datum: "2026-11-27", schritte: 1200)], gewicht: [Gewichtsmessung(datum: "2026-11-27", kg: 77.3)],
            immerUebernehmen: true, plan: Self.plan, jetzt: jetzt.addingTimeInterval(60), kalender: Self.kalender)
        #expect(try Data(contentsOf: ort.standDatei) == vorher)
    }

    @Test("Leere Daten ergeben einen gültigen Stand")
    func leer() throws {
        let s = Self.rechne(ZentraleEingabe(), Self.zeit(26, 20))
        let h = try #require(s.heute)
        #expect(h.datum == "2026-11-26" && h.kcal == 0 && h.mahlzeiten.isEmpty && h.supplements.isEmpty && h.scottyNotiz == nil)
        #expect(s.tage.count == 90 && s.tage.allSatisfy { $0.kcal == nil && $0.trainiert == false })
        #expect(s.gewicht.isEmpty && s.verarbeitet.isEmpty)
        #expect(s.training.einheiten.isEmpty && s.training.uebungen.isEmpty && s.training.planHeute == nil)
        let gelesen = try StandLeser.dekodiere(try GeraeteZentraleLauf.kodiere(s))
        #expect(gelesen == s)
    }

    // MARK: Startplan

    @Test("Startplan: Katalog mit Vorbelegung, aber kein Wochenplan (neue Nutzer starten ohne Trainingstage)")
    func startplan() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Kern/Zentrale/Startplan.json")
        let plan = FileManager.default.fileExists(atPath: url.path) ? try GeraetePlan.laden(url) : GeraetePlan.start
        #expect(plan.katalog.count > 50)
        #expect(plan.katalog["Bankdrücken"]?.muskelgruppe == "Brust")
        #expect(plan.katalog.keys.allSatisfy { !$0.hasPrefix("_") })
        #expect(plan.training.wochenplan.isEmpty)
        let s = Self.rechne(ZentraleEingabe(plan: plan), Self.zeit(23, 20)) // Montag
        #expect(s.training.katalog.count == plan.katalog.count)
        #expect(s.training.planHeute == nil)
        #expect(s.training.katalogEintrag("Bankdrücken")?.vorschlag?.quelle == "schaetzung")
    }

    // MARK: Tempo

    @Test("1000 Einträge rechnen schnell")
    func tempo() {
        var eintraege: [Eintrag] = []
        var auswertungen: [String: GeraetAuswertung] = [:]
        for i in 0..<1000 {
            let zeit = Self.zeit(26, 12).addingTimeInterval(-Double(i) * 3 * 3600)
            let id = "x\(i)"
            if i % 4 == 0 {
                eintraege.append(Self.eintrag(id, zeit, .training,
                                              training: TrainingsAngabe(uebung: i % 8 == 0 ? "Latziehen" : "Bankdrücken", uebungQuelle: .plan,
                                                                        saetze: [Satz(gewichtKg: 40, wiederholungen: 10)])))
            } else {
                eintraege.append(Self.eintrag(id, zeit, .essen))
                auswertungen[id] = Self.auswertung(id, .essen, [Self.essen("Essen \(i)", kcal: 500, eiweiss: 30)])
            }
        }
        let ein = ZentraleEingabe(eintraege: eintraege, auswertungen: auswertungen, plan: Self.plan)
        let uhr = ContinuousClock(), start = uhr.now
        let s = Self.rechne(ein, Self.zeit(26, 20))
        let dauer = Double((uhr.now - start) / .milliseconds(1)) / 1000
        #expect(s.verarbeitet.count > 100)
        // Ziel < 100 ms im Release; im Debug-Test großzügiger.
        #expect(dauer < 0.5, "Rechnung dauerte \(dauer) s")
    }

    @Test("Zwei Fotos derselben Mahlzeit binnen 20 min zählen einmal (Prüfer-Fund 6)")
    func doppelteFotos() {
        func foto(_ id: String, _ z: Date) -> Eintrag {
            Eintrag(id: id, revision: 1, aufgenommen: z, artVermutung: .essen, notiz: "", training: nil, mitFoto: true, gruppe: nil)
        }
        let riegel = GeraetPosten(name: "Proteinriegel", menge: 60, kcal: 220, quelle: .etikett)
        let a = Self.auswertung("v", .essen, [riegel])
        var b = Self.auswertung("n", .essen, [riegel]); b.posten[0].kcal = 230
        let c = Self.auswertung("s", .essen, [GeraetPosten(name: "Apfel", menge: 150, kcal: 80, quelle: .tabelle)])
        let ein = ZentraleEingabe(eintraege: [foto("v", Self.zeit(26, 12)), foto("n", Self.zeit(26, 12, 5)),
                                              foto("s", Self.zeit(26, 12, 10))],
                                  auswertungen: ["v": a, "n": b, "s": c], rueckmeldungen: [])
        #expect(Self.rechne(ein, Self.zeit(26, 20)).heute?.kcal == 310)   // 230 + 80, nicht 530
    }
}
