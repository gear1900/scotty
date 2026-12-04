import Foundation
import Testing
@testable import Scotty

/// Apple-Watch-App: Nachrichtenformat und Anlegen der Trainings auf dem iPhone.
@MainActor
@Suite("Apple Watch: Abgleich mit dem iPhone")
struct UhrAbgleichTests {
    func kern(_ tmp: TempOrdner) throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.uhr.\(UUID().uuidString)"))
        let e = Einstellungen(speicher: d)
        e.erinnerungenAn = false
        return ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: e)
    }

    static let beginn = Date(timeIntervalSince1970: 1_790_000_000)

    func beispielTraining(workoutId: String = UUID().uuidString.lowercased()) -> WatchTraining {
        let b = Self.beginn
        return WatchTraining(workoutId: workoutId, beginn: b, ende: b.addingTimeInterval(1800), kcal: 180.5,
                           pulsMittel: 112, inHealth: true, uebungen: [
            UhrUebung(id: "AAAAAAAA-1111-4AAA-8AAA-000000000001", name: "Bankdrücken", begonnen: b, saetze: [
                UhrSatz(gewichtKg: 42.5, wiederholungen: 10, um: b.addingTimeInterval(60)),
                UhrSatz(gewichtKg: 42.5, wiederholungen: 9, um: b.addingTimeInterval(240)),
            ]),
            UhrUebung(id: "aaaaaaaa-2222-4aaa-8aaa-000000000002", name: "Rudern am Kabel",
                      begonnen: b.addingTimeInterval(600), saetze: [
                UhrSatz(gewichtKg: 50, wiederholungen: 12, um: b.addingTimeInterval(700)),
            ]),
            // Übung ohne Satz: wird nicht angelegt.
            UhrUebung(id: UUID().uuidString.lowercased(), name: "Latzug", begonnen: b.addingTimeInterval(900)),
        ])
    }

    // MARK: Nachrichtenformat

    @Test("Training übersteht die Übertragung als userInfo genau")
    func trainingRundreise() throws {
        let t = beispielTraining()
        let info = t.userInfo
        #expect(info[UhrFormat.trainingSchluessel] is Data)
        let zurueck = try #require(WatchTraining(userInfo: info))
        #expect(zurueck == t)
        #expect(zurueck.satzAnzahl == 3)
    }

    @Test("Plan übersteht den applicationContext; fremde Version und Müll werden verworfen")
    func planRundreise() throws {
        let p = UhrPlan(erzeugt: Self.beginn, titel: "Oberkörper", hinweis: "Mehr Gewicht",
                        uebungen: [UhrVorgabe(name: "Bankdrücken", saetze: 3, wiederholungen: 10, gewichtKg: 42.5)],
                        gueltigBis: Self.beginn.addingTimeInterval(3600),
                        katalog: [UhrVorgabe(name: "Latzug", gewichtKg: 45, schrittKg: 5)])
        #expect(UhrPlan(kontext: p.kontext) == p)
        var alt = p; alt.version = UhrFormat.version + 1
        #expect(UhrPlan(kontext: alt.kontext) == nil)
        #expect(UhrPlan(kontext: [UhrFormat.planSchluessel: Data("kaputt".utf8)]) == nil)
        #expect(WatchTraining(userInfo: [:]) == nil)
        // Gültigkeit und Nachschlagen (Plan vor Katalog, Groß-/Kleinschreibung egal).
        #expect(p.hatPlan(jetzt: Self.beginn))
        #expect(!p.hatPlan(jetzt: Self.beginn.addingTimeInterval(7200)))
        #expect(p.vorgabe(fuer: "bankdrücken ")?.gewichtKg == 42.5)
        #expect(p.vorgabe(fuer: "LATZUG")?.schrittKg == 5)
        #expect(UhrPlan(erzeugt: Self.beginn).hatPlan(jetzt: Self.beginn) == false)
    }

    // MARK: Plan aus dem Stand

    @Test("Plan des Tages mit Vorbelegung aus dem Katalog; Ausdauer bleibt weg")
    func planAusStand() throws {
        let jetzt = Testzeit.jetzt
        let training = TrainingsStand(
            planHeute: TagesPlan(titel: "Oberkörper", hinweis: "Gut erholt", uebungen: [
                PlanUebung(uebung: "Bankdrücken", saetze: 3, wiederholungen: 8, gewichtKg: 52.5),
                PlanUebung(uebung: "Latzug", saetze: 3),
                PlanUebung(uebung: "Laufband"),
            ]),
            uebungen: [UebungsStand(uebung: "Beinpresse")],
            katalog: [
                KatalogUebung(uebung: "Latzug", muskelgruppe: "Rücken", schrittKg: 5,
                              vorschlag: .init(saetze: 4, wiederholungen: 10, gewichtKg: 45, quelle: "letztes_mal")),
                KatalogUebung(uebung: "Bankdrücken", schrittKg: 2.5),
                KatalogUebung(uebung: "Crosstrainer"),
            ])
        let stand = Stand(erzeugt: jetzt, heute: Heute(datum: VertragsZeit.tagText(jetzt)), training: training)
        let p = UhrAbgleich.plan(stand: stand, jetzt: jetzt) { name in
            name == "Beinpresse" ? Satz(gewichtKg: 80, wiederholungen: 12) : nil
        }
        #expect(p.hatPlan(jetzt: jetzt))
        #expect(p.titel == "Oberkörper" && p.hinweis == "Gut erholt")
        #expect(p.uebungen.map(\.name) == ["Bankdrücken", "Latzug"])
        #expect(p.uebungen[0] == UhrVorgabe(name: "Bankdrücken", saetze: 3, wiederholungen: 8, gewichtKg: 52.5, schrittKg: 2.5))
        // Plan sagt 3 Sätze, der Katalog ergänzt Wiederholungen und Gewicht.
        #expect(p.uebungen[1] == UhrVorgabe(name: "Latzug", saetze: 3, wiederholungen: 10, gewichtKg: 45, schrittKg: 5,
                                           muskelgruppe: "Rücken"))
        #expect(p.katalog.map(\.name) == ["Bankdrücken", "Beinpresse", "Latzug"])
        #expect(p.katalog[1].gewichtKg == 80 && p.katalog[1].wiederholungen == 12)
        #expect(UhrPlan(kontext: p.kontext) == p)
    }

    @Test("Stand von gestern oder ohne Stand: kein Plan, nur Katalog")
    func keinPlan() {
        let jetzt = Testzeit.jetzt
        let gestern = Calendar.current.date(byAdding: .day, value: -2, to: jetzt)!
        let stand = Stand(erzeugt: gestern, heute: Heute(datum: VertragsZeit.tagText(gestern)),
                          training: TrainingsStand(planHeute: TagesPlan(titel: "Beine", uebungen: [PlanUebung(uebung: "Kniebeugen")]),
                                                   katalog: [KatalogUebung(uebung: "Kniebeugen")]))
        let p = UhrAbgleich.plan(stand: stand, jetzt: jetzt)
        #expect(!p.hatPlan(jetzt: jetzt) && p.titel == nil && p.uebungen.isEmpty)
        #expect(p.katalog.map(\.name) == ["Kniebeugen"])
        #expect(UhrAbgleich.plan(stand: nil).katalog.isEmpty)
    }

    // MARK: Anlegen auf dem iPhone

    @Test("Uhr-Training wird je Übung ein Training ohne Foto, mit Uhrzeit je Satz, und nur einmal")
    func anlegen() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        let t = beispielTraining()
        let neu = try UhrAbgleich.anlegen(t, kern: k)
        #expect(neu.count == 2)
        let bank = try #require(k.speicher.eintrag("aaaaaaaa-1111-4aaa-8aaa-000000000001"))
        #expect(bank.istNurText && bank.art == .training)
        #expect(bank.aufgenommen == Self.beginn)
        #expect(bank.training?.uebung == "Bankdrücken" && bank.training?.uebungQuelle == .nutzer)
        #expect(bank.training?.saetze == [
            Satz(gewichtKg: 42.5, wiederholungen: 10, um: Self.beginn.addingTimeInterval(60)),
            Satz(gewichtKg: 42.5, wiederholungen: 9, um: Self.beginn.addingTimeInterval(240)),
        ])
        #expect(bank.notiz.contains("Apple Watch"))
        let rudern = try #require(k.speicher.eintrag("aaaaaaaa-2222-4aaa-8aaa-000000000002"))
        #expect(rudern.aufgenommen == Self.beginn.addingTimeInterval(600))
        #expect(rudern.training?.saetze.first?.um == Self.beginn.addingTimeInterval(700))
        let anzahl = k.speicher.alle.count

        // Dieselbe Übertragung noch einmal (WatchConnectivity kann doppelt zustellen): nichts Neues.
        let nochmal = WatchTraining(userInfo: t.userInfo)!
        #expect(try UhrAbgleich.anlegen(nochmal, kern: k).isEmpty)
        #expect(k.speicher.alle.count == anzahl)
        #expect(k.speicher.eintrag(bank.id)?.training?.saetze.count == 2)
    }

    @Test("Ohne Sätze oder mit kaputter Kennung entsteht kein Eintrag")
    func nichtsAnlegen() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        let vorher = k.speicher.alle.count
        let t = WatchTraining(beginn: Self.beginn, ende: Self.beginn, uebungen: [
            UhrUebung(name: "Latzug", begonnen: Self.beginn),
            UhrUebung(id: "keine-uuid", name: "Latzug", begonnen: Self.beginn,
                      saetze: [UhrSatz(gewichtKg: 40, wiederholungen: 10, um: Self.beginn)]),
        ])
        #expect(try UhrAbgleich.anlegen(t, kern: k).isEmpty)
        #expect(k.speicher.alle.count == vorher)
    }

    @Test("Teilfehler: steht der Eintrag schon da, aber ohne Sätze, werden sie beim nächsten Mal nachgetragen")
    func teilfehlerHeilt() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        let id = "aaaaaaaa-1111-4aaa-8aaa-000000000001"
        _ = try k.neuerText("halb", art: .training, zeitpunkt: Self.beginn, id: id)
        #expect(k.speicher.eintrag(id)?.training == nil)
        let neu = try UhrAbgleich.anlegen(beispielTraining(), kern: k)
        #expect(neu.count == 2)
        #expect(k.speicher.eintrag(id)?.training?.saetze.count == 2)
    }
}
