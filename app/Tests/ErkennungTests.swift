import Foundation
import Testing
@testable import Scotty

private let berlin: Calendar = {
    var k = Calendar(identifier: .gregorian)
    k.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return k
}()

/// Mittwoch, 18.11.2026, zur angegebenen Stunde (Berlin).
private func mittwoch(_ stunde: Int) -> Date {
    berlin.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: stunde, minute: 0))!
}

private func kontext(_ stunde: Int, studio: Bool? = nil, tage: Set<Int> = [2, 4, 6]) -> AufnahmeKontext {
    AufnahmeKontext(zeitpunkt: mittwoch(stunde), imStudio: studio, trainingstage: tage, kalender: berlin)
}

@Suite("Art-Erkennung (Entscheidung)")
struct ArtEntscheidungTests {
    func art(_ e: [Etikett], _ k: AufnahmeKontext) -> Art { ArtEntscheidung.entscheide(etiketten: e, kontext: k).art }

    @Test("Essen")
    func essen() {
        #expect(art([Etikett("food", 0.82), Etikett("meat", 0.4), Etikett("plate", 0.6)], kontext(12)) == .essen)
        #expect(art([Etikett("salad", 0.5), Etikett("bowl", 0.3)], kontext(19)) == .essen)
    }

    @Test("Getränk")
    func getraenk() {
        #expect(art([Etikett("coffee", 0.7), Etikett("cup", 0.6), Etikett("drink", 0.6)], kontext(9)) == .getraenk)
        #expect(art([Etikett("drinking_glass", 0.5), Etikett("liquid", 0.4)], kontext(15)) == .getraenk)
    }

    @Test("Getränk im Studio bleibt Getränk")
    func getraenkImStudio() {
        #expect(art([Etikett("bottle", 0.6), Etikett("drink", 0.5)], kontext(18, studio: true)) == .getraenk)
    }

    @Test("Training: Geräte-Etiketten")
    func training() {
        #expect(art([Etikett("dumbbell", 0.6), Etikett("sports_equipment", 0.5)], kontext(18)) == .training)
        #expect(art([Etikett("health_club", 0.4)], kontext(10, studio: false)) == .training)
    }

    @Test("Training: unklares Bild im Studio – Studio nur als Hinweis, nie allein (seit der Vereinfachung nach A7)")
    func trainingImStudio() {
        #expect(art([Etikett("machine", 0.1), Etikett("structure", 0.3)], kontext(18, studio: true)) == .training)
        #expect(art([], kontext(18, studio: true)) == .sonstiges)
    }

    @Test("Waage und Supplement")
    func waageSupplement() {
        #expect(art([Etikett("weight_scale", 0.55), Etikett("bathroom", 0.4)], kontext(7)) == .waage)
        #expect(art([Etikett("medicine", 0.45), Etikett("container", 0.3)], kontext(7)) == .supplement)
        #expect(art([Etikett("jar", 0.5)], kontext(7)) == .supplement)
    }

    @Test("Sonstiges ohne Hinweise oder bei zu schwachen Hinweisen")
    func sonstiges() {
        #expect(art([], kontext(15)) == .sonstiges)
        #expect(art([Etikett("sky", 0.9), Etikett("tree", 0.6)], kontext(15, studio: false)) == .sonstiges)
        #expect(art([Etikett("cup", 0.1)], kontext(15)) == .sonstiges)
        #expect(art([], kontext(15, studio: nil)) == .sonstiges)
    }

    @Test("Kontext gibt bei knappen Fällen den Ausschlag")
    func kontextKnapp() {
        // Becher (schwach Getränk) gegen Hantelbank (schwach Training): im Studio gewinnt Training
        let e = [Etikett("mug", 0.4), Etikett("bench", 0.35)]
        #expect(art(e, kontext(18, studio: true)) == .training)
        #expect(art(e, kontext(18, studio: false, tage: [])) == .getraenk)
    }

    @Test("Trainingstag wird erkannt")
    func trainingstag() {
        #expect(kontext(18).istTrainingstag)              // Mittwoch
        #expect(!kontext(18, tage: [3, 5]).istTrainingstag)
    }

    @Test("F47: Notiz geht vor dem Foto – „Neue majo“ auf einem vermuteten Supplement wird Essen")
    func notizVorFoto() {
        func m(_ art: Art, _ notiz: String, _ quelle: ArtQuelle = .geraet) -> Art {
            ArtEntscheidung.mitNotiz(art: art, quelle: quelle, notiz: notiz)
        }
        // Echtes Foto vom 30.11. 12:28: Becher Mayonnaise, vom iPhone als Supplement eingeordnet.
        #expect(m(.supplement, "Neue majo") == .essen)
        #expect(m(.sonstiges, "Ketchup und Senf") == .essen)
        #expect(m(.supplement, "Cola Zero") == .getraenk)
        // Bleibt: Art vom Nutzer, unsichere Notiz (F46), Supplement-Notiz, gemischte Notiz, Training, Essen-Fotos.
        #expect(m(.supplement, "Neue majo", .nutzer) == .supplement)
        #expect(m(.supplement, "Nur halber Löffel") == .supplement)
        #expect(m(.supplement, "Kreatin") == .supplement)
        #expect(m(.supplement, "Kreatin im Proteinshake") == .supplement)
        #expect(m(.training, "Danach Pizza") == .training)
        #expect(m(.waage, "Nach der Pizza") == .waage)
        #expect(m(.essen, "Kreatin") == .essen)
        #expect(m(.supplement, "  ") == .supplement)
        // „Dips“ (Übung) ist kein Dip: Die Notiz bleibt unsicher und ändert nichts.
        #expect(m(.sonstiges, "Dips 3x10") == .sonstiges)
        #expect(m(.sonstiges, "Pommes mit Dip") == .essen)
    }
}

@Suite("Supplement-Name (F46)")
struct SupplementNameTests {
    func name(_ notiz: String, _ packung: [String] = [], eigene: [String] = ["Kreatin"]) -> String? {
        SupplementName.erkennen(notiz: notiz, packung: packung, eigene: eigene)
    }

    @Test("Echte Fotos: Kreatin-Beutel ohne Notiz, Pre-Workout mit „Nur halber löffel“, Notiz nur mit Menge")
    func josFotos() {
        // 29.11. 22:13: „Creatine Monohydrate“ auf dem Beutel (Vision liest es am iPhone).
        #expect(name("", ["PROFUEL", "CREATINE", "MONOHYDRATE", "3000 MG"]) == "Kreatin")
        // 2.12. 05:59: Myprotein Pre-Workout, Notiz „Nur halber löffel“ – kein Kreatin.
        #expect(name("Nur halber löffel", ["MYPROTEIN", "PRE-WORKOUT", "HIGH POTENCY"]) == "Pre-Workout")
        // So las Vision die Dose am 16 Pro (Prüfstand 4.12.): „PRE-“ und „WORKOUT“ getrennt.
        let dose = ["ELITE SPORTS NUTRITION", "BOTENT FORMULAS ROOTED IN THẺ ORIGINS OFLIFTING", "PRE-", "HIGH POTENCY",
                    "ORANGE MANGO SODA FLAVOUR", "WORKOUT", "ETA-ALANINI", "657", "M MYPROTEIN", "SRIGW", "Se >", "3.0g"]
        #expect(name("Nur halber löffel", dose) == "Pre-Workout")
        // Und den Kreatin-Beutel vom 29.11.
        #expect(name("", ["PREMIUM GRADE CREATINE", "CREATINE", "MONOHYDRATE", "292", "APROFUEL", "CREATD", "- 3000 MG",
                          "uiaoa"]) == "Kreatin")
        // Eine lesbare Packung, die das eigene Supplement nicht nennt, ist ein anderes Produkt.
        #expect(name("", ["VITAMIN C 1000"]) == nil)
        #expect(name("", ["e 0,33"]) == "Kreatin")
        // „Workout“ zählt nur auf der Packung, nicht in der Notiz.
        #expect(name("Nach dem Workout") == nil)
        #expect(name("Kreatin nach dem Workout") == "Kreatin")
        // Ohne lesbare Aufschrift (und im Simulator): Wer nur Kreatin nimmt, hat Kreatin genommen.
        #expect(name("Nur halber löffel") == "Kreatin")
        #expect(name("") == "Kreatin")
        #expect(name("2 Messlöffel, 5 g") == "Kreatin")
    }

    @Test("Eigene vor gängigen, andere Schreibweisen, Arznei und Fremdes zählen nicht für das eigene")
    func regeln() {
        #expect(name("Creatin 5g") == "Kreatin")
        #expect(name("Magnesium") == "Magnesium")
        #expect(name("Melatonin-Spray", eigene: ["Kreatin", "Melatonin"]) == "Melatonin")
        #expect(name("", ["Omega-3 Fischöl"], eigene: ["Fischöl"]) == "Fischöl")
        #expect(name("", ["IBUPROFEN 400 mg"]) == nil)
        #expect(name("Ibuprofen") == nil)
        #expect(name("Das war der Löffel zum letzten Bild") == nil)
        #expect(name("Nur halber löffel", eigene: ["Kreatin", "Magnesium"]) == nil)
        #expect(name("Nur halber löffel", eigene: []) == nil)
    }

    @Test("Beschreibung: Name und Notiz, ohne Dopplung, ohne Namen wie bisher")
    func beschreibung() {
        #expect(SupplementName.beschreibung(name: "Kreatin", notiz: "Nur halber löffel") == "Kreatin: Nur halber löffel")
        #expect(SupplementName.beschreibung(name: "Kreatin", notiz: "Kreatin 5 g") == "Kreatin 5 g")
        #expect(SupplementName.beschreibung(name: "Kreatin", notiz: "Creatine 5 g") == "Kreatin: Creatine 5 g")
        #expect(SupplementName.beschreibung(name: "Kreatin", notiz: "") == "Kreatin")
        #expect(SupplementName.beschreibung(name: nil, notiz: "Ibuprofen") == "Supplement: Ibuprofen")
        #expect(SupplementName.beschreibung(name: nil, notiz: " ") == "Supplement")
    }
}

@Suite("Übungsvorschlag")
struct UebungsVorschlagTests {
    let bank = Merkmal(werte: [1, 0, 0, 0])
    let latzug = Merkmal(werte: [0, 1, 0, 0])
    let plan = TagesPlan(titel: "Brust", uebungen: [PlanUebung(uebung: "Bankdrücken"), PlanUebung(uebung: "Dips"),
                                                    PlanUebung(uebung: "Butterfly")])

    var gedaechtnis: [GeraeteMerkmal] {
        [GeraeteMerkmal(eintragId: "a", uebung: "Bankdrücken", merkmal: bank, datum: Testzeit.jetzt),
         GeraeteMerkmal(eintragId: "b", uebung: "Latzug", merkmal: latzug, datum: Testzeit.jetzt),
         GeraeteMerkmal(eintragId: "c", uebung: nil, merkmal: Merkmal(werte: [0, 0, 1, 0]), datum: Testzeit.jetzt)]
    }

    @Test("Nächster Nachbar unter der Schwelle")
    func aehnlichkeit() {
        let foto = Merkmal(werte: [0.1, 0.95, 0, 0.1])
        let v = Uebungsvorschlaege.vorschlag(fuer: foto, gedaechtnis: gedaechtnis, plan: plan, erledigtHeute: [])
        #expect(v?.uebung == "Latzug" && v?.quelle == .aehnlichkeit)
        #expect((v?.abstand ?? 1) < 0.2)
    }

    @Test("Über der Schwelle: erste offene Planübung")
    func ausPlan() {
        let foto = Merkmal(werte: [0, 0, 0, 1])
        let v = Uebungsvorschlaege.vorschlag(fuer: foto, gedaechtnis: gedaechtnis, plan: plan, erledigtHeute: ["bankdrücken"])
        #expect(v == UebungsVorschlag(uebung: "Dips", quelle: .plan))
    }

    @Test("Fotos ohne Übung und das Foto selbst zählen nicht")
    func ohneUebung() {
        let foto = Merkmal(werte: [0, 0, 1, 0])
        #expect(Uebungsvorschlaege.vorschlag(fuer: foto, gedaechtnis: gedaechtnis, plan: nil, erledigtHeute: []) == nil)
        let v = Uebungsvorschlaege.vorschlag(fuer: bank, gedaechtnis: gedaechtnis, plan: plan, erledigtHeute: [], ausser: "a")
        #expect(v?.quelle == .plan && v?.uebung == "Bankdrücken")
    }

    @Test("Alles erledigt oder kein Plan: kein Vorschlag")
    func nichts() {
        #expect(Uebungsvorschlaege.vorschlag(fuer: nil, gedaechtnis: [], plan: plan,
                                             erledigtHeute: ["Bankdrücken", "Dips", "Butterfly"]) == nil)
        #expect(Uebungsvorschlaege.vorschlag(fuer: nil, gedaechtnis: gedaechtnis, plan: nil, erledigtHeute: []) == nil)
    }

    @Test("Ohne Merkmal entscheidet der Plan")
    func ohneMerkmal() {
        #expect(Uebungsvorschlaege.vorschlag(fuer: nil, gedaechtnis: gedaechtnis, plan: plan, erledigtHeute: [])?.uebung == "Bankdrücken")
    }

    @Test("Abstand: euklidisch, unterschiedliche Längen = unendlich")
    func abstand() {
        #expect(abs(bank.abstand(zu: latzug) - 2.0.squareRoot()) < 1e-6)
        #expect(bank.abstand(zu: bank) == 0)
        #expect(bank.abstand(zu: Merkmal(werte: [1, 0])) == .infinity)
    }

    @Test("Erledigte Übungen: nur heute, mit Sätzen, nicht gelöscht")
    func erledigt() {
        let heute = mittwoch(18)
        func e(_ u: String, _ zeit: Date, saetze: Int = 1, geloescht: Bool = false) -> Eintrag {
            Eintrag(aufgenommen: zeit, artVermutung: .training,
                    training: TrainingsAngabe(uebung: u, uebungQuelle: .nutzer,
                                              saetze: Array(repeating: Satz(gewichtKg: 50, wiederholungen: 8), count: saetze)),
                    geloescht: geloescht)
        }
        let liste = [e("Bankdrücken", heute), e("Dips", heute, saetze: 0), e("Butterfly", heute, geloescht: true),
                     e("Kniebeuge", heute.addingTimeInterval(-86_400))]
        #expect(Uebungsvorschlaege.erledigteUebungen(in: liste, am: heute, kalender: berlin) == ["Bankdrücken"])
    }

    @Test("Bekannte Übungen ohne Doppelte")
    func bekannte() {
        let stand = Stand(training: TrainingsStand(planHeute: plan, uebungen: [UebungsStand(uebung: "bankdrücken")]))
        let e = Eintrag(aufgenommen: Testzeit.jetzt, artVermutung: .training,
                        training: TrainingsAngabe(uebung: "Klimmzüge", uebungQuelle: .nutzer, saetze: []))
        #expect(Uebungsvorschlaege.bekannteUebungen(stand: stand, eintraege: [e]) == ["Bankdrücken", "Butterfly", "Dips", "Klimmzüge"])
    }

    @MainActor
    @Test("Geräte-Gedächtnis speichert, ordnet zu und entfernt")
    func gedaechtnisDatei() async {
        let tmp = TempOrdner()
        let datei = tmp.url.appendingPathComponent("geraete.json")
        let g = GeraeteGedaechtnis(datei: datei)
        g.merke(bank, fuer: "A")
        g.ordneZu(uebung: " Bankdrücken ", eintragId: "a")
        g.merke(latzug, fuer: "b", uebung: "Latzug")
        await g.gespeichert()
        let neu = GeraeteGedaechtnis(datei: datei)
        #expect(neu.merkmale.count == 2)
        #expect(neu.merkmale.first { $0.eintragId == "a" }?.uebung == "Bankdrücken")
        neu.entferne(eintragId: "a")
        await neu.gespeichert()
        #expect(GeraeteGedaechtnis(datei: datei).merkmale.map(\.eintragId) == ["b"])
        neu.hoechstzahl = 2
        neu.merke(bank, fuer: "c", datum: Zeitgeber.jetzt.addingTimeInterval(10))
        neu.merke(bank, fuer: "d", datum: Zeitgeber.jetzt.addingTimeInterval(20))
        #expect(neu.merkmale.map(\.eintragId).sorted() == ["c", "d"])
    }
}

@Suite("Vorbelegung der Sätze")
struct VorbelegungTests {
    func eintrag(_ u: String, _ zeit: Date, _ s: [Satz], id: String = UUID().uuidString) -> Eintrag {
        Eintrag(id: id, aufgenommen: zeit, artVermutung: .training,
                training: TrainingsAngabe(uebung: u, uebungQuelle: .nutzer, saetze: s))
    }

    let standSaetze = [Satz(gewichtKg: 50, wiederholungen: 8)]
    var stand: Stand {
        Stand(training: TrainingsStand(uebungen: [
            UebungsStand(uebung: "Bankdrücken", letzte: LetzteEinheit(datum: "2026-11-16", saetze: standSaetze))]))
    }

    @Test("Eigener neuerer Eintrag gewinnt")
    func eigene() {
        let s = Array(repeating: Satz(gewichtKg: 52.5, wiederholungen: 8), count: 5)
        let liste = [eintrag("Bankdrücken", mittwoch(18), s), eintrag("bankdrücken", mittwoch(10), [Satz(gewichtKg: 40, wiederholungen: 5)])]
        #expect(Vorbelegung.saetze(fuer: "Bankdrücken", eintraege: liste, stand: stand, kalender: berlin) == s)
    }

    @Test("Stand ist neuer als eigene Einträge")
    func standNeuer() {
        let alt = eintrag("Bankdrücken", berlin.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 18))!,
                          [Satz(gewichtKg: 45, wiederholungen: 8)])
        #expect(Vorbelegung.saetze(fuer: "Bankdrücken", eintraege: [alt], stand: stand, kalender: berlin) == standSaetze)
    }

    @Test("Ohne eigene Einträge: letzte Werte aus dem Stand")
    func ausStand() {
        #expect(Vorbelegung.saetze(fuer: "bankdrücken", eintraege: [], stand: stand) == standSaetze)
    }

    @Test("Nichts bekannt: 5 leere Sätze")
    func leer() {
        let v = Vorbelegung.saetze(fuer: "Muscle-up", eintraege: [], stand: stand)
        #expect(v.count == 5 && v.allSatisfy { $0 == .leer })
        #expect(Vorbelegung.saetze(fuer: "Bankdrücken", eintraege: [], stand: nil).count == 5)
    }

    @Test("Der bearbeitete Eintrag selbst und gelöschte zählen nicht")
    func ausser() {
        var geloescht = eintrag("Dips", mittwoch(17), [Satz(gewichtKg: 10, wiederholungen: 10)])
        geloescht.geloescht = true
        let selbst = eintrag("Dips", mittwoch(18), [Satz(gewichtKg: 0, wiederholungen: 12)], id: "selbst")
        let v = Vorbelegung.saetze(fuer: "Dips", eintraege: [geloescht, selbst], stand: nil, ausser: "selbst")
        #expect(v == Vorbelegung.leer())
    }
}

@Suite("Studio-Standort")
struct StudioTests {
    let studio = StudioPunkt(breite: 48.13743, laenge: 11.57549)

    @Test("Unter 150 m: im Studio")
    func nah() {
        // ~100 m nördlich
        #expect(StudioRegel.imStudio(aktuell: (48.13743 + 0.0009, 11.57549), studio: studio) == true)
        #expect(StudioRegel.imStudio(aktuell: (48.13743, 11.57549), studio: studio) == true)
    }

    @Test("Über 150 m: nicht im Studio")
    func fern() {
        // ~200 m östlich
        #expect(StudioRegel.imStudio(aktuell: (48.13743, 11.57549 + 0.00275), studio: studio) == false)
        #expect(StudioRegel.imStudio(aktuell: (48.1, 11.5), studio: studio) == false)
    }

    @Test("Ohne Studio oder ohne Ort: unbekannt")
    func unbekannt() {
        #expect(StudioRegel.imStudio(aktuell: nil, studio: studio) == nil)
        #expect(StudioRegel.imStudio(aktuell: (49, 8), studio: nil) == nil)
    }

    @Test("Abstand stimmt (Haversine)")
    func abstand() {
        let d = StudioRegel.abstandMeter(48.1, 11.6, 48.101, 11.6)
        #expect(abs(d - 111.2) < 0.5)
    }

    @MainActor
    @Test("Einstellungen speichern Studio und Trainingstage")
    func einstellungen() throws {
        let name = "scotty.test.\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        let e = Einstellungen(speicher: d)
        #expect(e.trainingstage.isEmpty && e.studio == nil && e.trainingstageText == "Keine")
        e.trainingstage = [2, 4, 6]
        #expect(Einstellungen(speicher: d).trainingstageText == "Mo, Mi, Fr")
        e.studio = studio
        e.trainingstage = [1, 3]
        let neu = Einstellungen(speicher: d)
        #expect(neu.studio == studio && neu.trainingstage == [1, 3] && neu.trainingstageText == "Di, So")
        neu.studio = nil
        #expect(Einstellungen(speicher: d).studio == nil)
    }
}
