import Foundation
import Testing
@testable import Scotty

/// A7: Trainingsmodus, Gruppenbildung, Vorbelegung, offene Übung, JSON nach Vertrag 1.2.
@MainActor
@Suite("Trainingsmodus und Foto-Gruppen (A7)")
struct TrainingsmodusTests {
    static var berlin: Calendar {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return k
    }

    /// Mittwoch, 18.11.2026, hh:mm (Berlin).
    static func mi(_ h: Int, _ m: Int) -> Date {
        berlin.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: h, minute: m))!
    }

    func kern(_ tmp: TempOrdner) throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.a7.\(UUID().uuidString)"))
        return ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
    }

    // MARK: Regeln

    @Test("Gruppe: Fotos einer Übung zusammen; „Fertig“ lässt keinen Zustand übrig")
    func gruppen() {
        var r = TrainingsmodusRegel()
        var n = 0
        func id() -> String { n += 1; return "g\(n)" }
        #expect(r.gruppeFuerFoto(neueId: id) == "g1")
        #expect(r.gruppeFuerFoto(neueId: id) == "g1")
        r.gruppeAbschliessen()
        #expect(r.gruppeFuerFoto(neueId: id) == "g2")
        r.fertig()
        #expect(r == TrainingsmodusRegel())
    }

    @Test("Gerät oder nicht: Vision Training ja; Glas nein; ähnlich wie gemerktes Gerät ja; wie „kein Gerät“ nein; Studio nur im Zweifel")
    func geraeteerkennung() {
        #expect(Geraeteerkennung.istGeraet(visionArt: .training, trainingPunkte: 0.5, abstandGeraet: nil, abstandKeinGeraet: nil, hinweis: false))
        #expect(!Geraeteerkennung.istGeraet(visionArt: .getraenk, trainingPunkte: 0.1, abstandGeraet: 0.2, abstandKeinGeraet: nil, hinweis: true))
        #expect(Geraeteerkennung.istGeraet(visionArt: .sonstiges, trainingPunkte: 0, abstandGeraet: 0.3, abstandKeinGeraet: nil, hinweis: false))
        #expect(!Geraeteerkennung.istGeraet(visionArt: .training, trainingPunkte: 0.5, abstandGeraet: nil, abstandKeinGeraet: 0.2, hinweis: false))
        #expect(Geraeteerkennung.istGeraet(visionArt: .sonstiges, trainingPunkte: 0.1, abstandGeraet: nil, abstandKeinGeraet: nil, hinweis: true))
        // Studio/Trainingszeit allein (Vision sieht nichts Trainingsartiges) reicht nie
        #expect(!Geraeteerkennung.istGeraet(visionArt: .sonstiges, trainingPunkte: 0, abstandGeraet: nil, abstandKeinGeraet: nil, hinweis: true))
        // Studio allein macht auch in der Art-Erkennung kein Training mehr
        let k = AufnahmeKontext(zeitpunkt: Testzeit.jetzt, imStudio: true, trainingstage: [])
        #expect(ArtEntscheidung.entscheide(etiketten: [], kontext: k).art == .sonstiges)
    }

    @Test("Gerätefoto ohne offene Übung → neue Übung; Stapel gehört dazu; Sätze am ersten Foto; nächstes Gerät → neue Übung",
          .timeLimit(.minutes(1)))
    func ablauf() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        let essen = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.essen), artErsatz: .essen)
        #expect(essen.art == .essen && essen.gruppe == nil && k.training.offeneUebung() == nil)
        let geraet = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        let stapel = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.waage), artErsatz: .sonstiges)   // Stapel: unklar
        #expect(stapel.art == .training && stapel.artQuelle == .geraet)
        #expect(geraet.gruppe != nil && stapel.gruppe == geraet.gruppe)
        let u = try #require(k.training.aktuelleUebung())
        #expect(u.traeger.id == geraet.id && u.fotos.map(\.id) == [geraet.id, stapel.id])
        #expect(k.training.saetzeZiel(fuer: stapel.id) == geraet.id)
        #expect(Navigation.aufloesen(.saetzeZumLetztenTraining, eintraege: k.speicher.eintraege).blatt == .saetze(geraet.id))

        var o = try #require(k.training.offeneUebung())
        o.bestaetige(satz: 0, jetzt: Zeitgeber.jetzt)
        o.bestaetige(satz: 1, jetzt: Zeitgeber.jetzt)
        try k.training.aktualisiereUebung(o)
        #expect(SaetzeKnopf.titel(k.speicher.eintrag(geraet.id)?.training) == "Sätze ergänzen (2)")
        // Nächstes Gerätefoto (nicht über „Kamera“) → neue Übung, die alte ist zu
        let naechstes = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        #expect(naechstes.gruppe != geraet.gruppe && k.training.offeneUebung()?.traegerId == naechstes.id)

        let geloest = try k.training.ausGruppeLoesen(stapel.id)
        #expect(geloest.gruppe != geraet.gruppe && geloest.revision == 2)

        // Fertig → kein Zustand; Essen bleibt Essen
        k.training.uebungAbschliessen()
        #expect(k.training.offeneUebung() == nil && k.training.aktuelleUebung() == nil && k.training.trainingsmodus.regel == TrainingsmodusRegel())
        let essen2 = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.essen), artErsatz: .essen)
        #expect(essen2.art == .essen && essen2.gruppe == nil)
    }

    @Test("Wasser zwischen den Sätzen: eigener Getränke-Eintrag, Übung bleibt offen (auch nach „Kamera“)", .timeLimit(.minutes(1)))
    func wasserZwischendurch() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        let geraet = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        k.training.uebungMitKameraFortsetzen()
        let wasser = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.getraenk), artErsatz: .getraenk)
        #expect(wasser.art == .getraenk && wasser.gruppe == nil && wasser.training == nil)
        #expect(k.training.offeneUebung()?.traegerId == geraet.id)
        // „Kamera“ gilt weiter: der Stapel danach gehört zur Übung
        let stapel = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.waage), artErsatz: .sonstiges)
        #expect(stapel.gruppe == geraet.gruppe)
    }

    @Test("„Ist Training → Sätze“ und „Kein Training“ korrigieren und fließen in die Wiedererkennung ein", .timeLimit(.minutes(1)))
    func korrekturen() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        let unklar = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.essen))   // Vision liefert nichts → kein Gerät
        #expect(unklar.art == .sonstiges && k.training.offeneUebung() == nil)
        let traeger = try await k.training.istTraining(unklar.id)
        #expect(traeger == unklar.id && k.speicher.eintrag(unklar.id)?.art == .training)
        #expect(k.speicher.eintrag(unklar.id)?.artQuelle == .nutzer && k.training.offeneUebung()?.traegerId == unklar.id)
        // Simulator: kein Vision-Merkmal → feste Merkmale für die Wiedererkennung
        let m = Merkmal(werte: Array(repeating: 0.03, count: 768))
        k.gedaechtnis.merke(m, fuer: unklar.id)
        k.gedaechtnis.markiere(eintragId: unklar.id, keinGeraet: false)
        #expect(k.gedaechtnis.abstaende(von: m).geraet == 0)

        k.training.uebungAbschliessen()
        let falsch = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        k.gedaechtnis.merke(Merkmal(werte: Array(repeating: 0.5, count: 768)), fuer: falsch.id)
        let zurueck = try k.training.keinTraining(falsch.id)
        #expect(zurueck.art == .sonstiges && zurueck.gruppe == nil && k.training.offeneUebung() == nil)
        #expect(k.gedaechtnis.merkmale.first { $0.eintragId == falsch.id }?.keinGeraet == true)
        let ab = k.gedaechtnis.abstaende(von: Merkmal(werte: Array(repeating: 0.5, count: 768)), ausser: [unklar.id])
        #expect(ab.keinGeraet == 0 && ab.geraet == nil)
        // „Foto verwerfen“ schließt eine leere Übung
        let g2 = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        _ = try await k.verwerfen(g2.id)
        #expect(k.training.offeneUebung() == nil)
    }

    @Test("Standard-Trainingszeit 06:30; alter Standard 18:00 wird einmalig umgestellt, eigene Zeit bleibt")
    func trainingszeit() throws {
        let neu = try #require(UserDefaults(suiteName: "scotty.a7.zeit.\(UUID().uuidString)"))
        #expect(Einstellungen(speicher: neu).trainingsbeginnMinuten == 390)
        let alt = try #require(UserDefaults(suiteName: "scotty.a7.zeit.\(UUID().uuidString)"))
        alt.set(18 * 60, forKey: "trainingsbeginn")
        let e = Einstellungen(speicher: alt)
        #expect(e.trainingsbeginnMinuten == 390)
        e.trainingsbeginnMinuten = 18 * 60   // Der Nutzer stellt bewusst 18:00 ein
        #expect(Einstellungen(speicher: alt).trainingsbeginnMinuten == 18 * 60)
        let eigen = try #require(UserDefaults(suiteName: "scotty.a7.zeit.\(UUID().uuidString)"))
        eigen.set(17 * 60, forKey: "trainingsbeginn")
        #expect(Einstellungen(speicher: eigen).trainingsbeginnMinuten == 17 * 60)
    }

    // MARK: Vorbelegung, Blöcke, Vertrag 1.2

    @Test("Gewicht vorbelegen: zuletzt in dieser Einheit, sonst letztes der Übung, sonst nil")
    func vorbelegung() {
        let jetzt = Self.mi(7, 0)
        func e(_ minuten: Double, _ uebung: String?, _ g: Double?) -> Eintrag {
            Eintrag(aufgenommen: jetzt.addingTimeInterval(-minuten * 60), artVermutung: .training,
                    training: TrainingsAngabe(uebung: uebung, uebungQuelle: .nutzer, saetze: [Satz(gewichtKg: g, wiederholungen: 8)]))
        }
        let einheit = [e(10, nil, 18), e(30, "Rudern", 39)]
        #expect(Vorbelegung.gewicht(uebung: nil, eintraege: einheit, stand: nil, jetzt: jetzt) == 18)
        let gestern = [e(24 * 60, "Rudern", 39), e(24 * 60 + 5, nil, nil)]
        #expect(Vorbelegung.gewicht(uebung: "rudern", eintraege: gestern, stand: nil, jetzt: jetzt) == 39)
        #expect(Vorbelegung.gewicht(uebung: nil, eintraege: gestern, stand: nil, jetzt: jetzt) == nil)
    }

    @Test("Einträge-Liste: eine Gruppe = ein Block mit Träger + Zusatzfotos; ohne Gruppe einzeln")
    func bloecke() {
        let t = Self.mi(6, 40)
        let a = Eintrag(aufgenommen: t, artVermutung: .training, gruppe: "g")
        let b = Eintrag(aufgenommen: t.addingTimeInterval(20), artVermutung: .training,
                        training: TrainingsAngabe(uebung: nil, uebungQuelle: .offen, saetze: [Satz(gewichtKg: nil, wiederholungen: 8)]),
                        gruppe: "g")
        let c = Eintrag(aufgenommen: t.addingTimeInterval(40), artVermutung: .essen)
        let bl = Fotogruppen.bloecke([c, b, a])
        #expect(bl.count == 2)
        #expect(bl[0].haupt.id == c.id && bl[1].haupt.id == b.id && bl[1].weitere.map(\.id) == [a.id])
        #expect(Fotogruppen.traeger("g", in: [a, b])?.id == b.id)   // der mit Sätzen
        #expect(Fotogruppen.traeger("g", in: [a])?.id == a.id)
    }

    @Test("Vertrag 1.2: Übung null mit Quelle offen, Gewicht null, gruppe; alte Einträge unverändert lesbar")
    func vertrag() throws {
        let e = Eintrag(id: "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11", aufgenommen: Self.mi(6, 41), artVermutung: .training,
                        training: TrainingsAngabe(uebung: "  ", uebungQuelle: .nutzer,
                                                  saetze: [Satz(gewichtKg: nil, wiederholungen: 12), Satz(gewichtKg: 0, wiederholungen: 8)]),
                        gruppe: "AAAAAAAA-1111-2222-3333-444444444444")
        let json = try #require(try JSONSerialization.jsonObject(with: JSONFormat.kodierer(.vertrag).encode(e)) as? [String: Any])
        let t = try #require(json["training"] as? [String: Any])
        #expect(t["uebung"] is NSNull && t["uebung_quelle"] as? String == "offen")
        let s = try #require(t["saetze"] as? [[String: Any]])
        #expect(s[0]["gewicht_kg"] is NSNull && (s[1]["gewicht_kg"] as? Double) == 0)
        #expect(json["gruppe"] as? String == "aaaaaaaa-1111-2222-3333-444444444444")
        let beispiel = try PrueferTests.objekt(Data(VertragsBeispiele.eintrag.utf8))
        #expect(Set(json.keys) == Set(beispiel.keys).union(["gruppe"]))

        // Alter Eintrag (Vertrag 1.0, ohne gruppe, mit Übung) bleibt wie er war
        let alt = try JSONDecoder().decode(Eintrag.self, from: Data(VertragsBeispiele.eintrag.utf8))
        #expect(alt.gruppe == nil && alt.training?.uebung == "Bankdrücken" && alt.training?.uebungQuelle == .aehnlichkeit)
        #expect(alt.training?.saetze.first?.gewichtKg == 50)
        // Offene Übung wird gelesen
        let offen = try JSONDecoder().decode(TrainingsAngabe.self, from: Data(#"{"uebung": null, "uebung_quelle": "offen", "saetze": [{"gewicht_kg": null, "wiederholungen": 9}]}"#.utf8))
        #expect(offen.uebung == nil && offen.uebungQuelle == .offen && offen.saetze == [Satz(gewichtKg: nil, wiederholungen: 9)])
        #expect(Formate.saetze(offen.saetze) == "1 × 9 Gewicht laut Foto")
        #expect(UebersichtRechnung.kurzinfo(Eintrag(aufgenommen: Testzeit.jetzt, artVermutung: .training, training: offen)) == "Übung offen · 1 × 9 Gewicht laut Foto")
        #expect(Formate.saetze([Satz(gewichtKg: 25, wiederholungen: 12), Satz(gewichtKg: 25, wiederholungen: 11)]) == "2 Sätze: 12, 11 mit 25 kg")
    }

    @Test("Kamera-Regeln: Belichtungsgrenze je Objektiv, .quality nur bei wenig Licht, Nahbereich wartet länger")
    func kameraRegeln() {
        #expect(KameraRuhe.maxBelichtung(ultraweit: true, tele: false) == 1.0 / 120)
        #expect(KameraRuhe.maxBelichtung(ultraweit: false, tele: false) == 1.0 / 60)
        #expect(KameraRuhe.qualitaetNoetig(iso: 1250, belichtung: 1.0 / 120))
        #expect(!KameraRuhe.qualitaetNoetig(iso: 125, belichtung: 1.0 / 60))
        #expect(KameraRuhe.wartezeit(frischGestartet: false, nah: true) == 0.5)
        #expect(!KameraRuhe.bereit(justiert: false, bewegung: 0.1, seitStart: 0.4, frischGestartet: false, nah: true))
        #expect(KameraRuhe.bereit(justiert: false, bewegung: 0.1, seitStart: 0.4, frischGestartet: false, nah: false))
    }

    @Test("Zeit nach dem Auslösen (ohne Kamera): Speichern eines 12-MP-Fotos inkl. Übung öffnen", .timeLimit(.minutes(1)))
    func zeitBisSaetze() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        let gross = try BildTests.testbild(breite: 4032, hoehe: 3024)
        let uhr = ContinuousClock(), t0 = uhr.now
        let vorab = KameraAnsicht.vorabBild(gross)
        let tVorab = Double((uhr.now - t0) / .milliseconds(1)) / 1000
        let e = try await k.fotokette.neuesFoto(gross, artErsatz: .training)
        _ = k.training.starteUebung(fuer: e.id)
        let tFertig = Double((uhr.now - t0) / .milliseconds(1)) / 1000
        print("ZEITMESSUNG vorabBild \(Int(tVorab * 1000)) ms, gespeichert+Übung \(Int(tFertig * 1000)) ms")
        #expect(vorab != nil)
        #expect(tVorab < 0.5)
    }
}
