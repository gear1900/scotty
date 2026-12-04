import Foundation
import Testing
@testable import Scotty

@MainActor
@Suite("Kern (Abläufe)")
struct KernTests {
    func kern(_ tmp: TempOrdner) throws -> ScottyKern {
        let name = "scotty.kerntest.\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: name))
        return ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
    }

    /// Wartet, bis `bedingung` erfüllt ist (höchstens ~3 s).
    func warte(_ bedingung: () async -> Bool) async -> Bool {
        for _ in 0..<60 {
            if await bedingung() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    @Test("profil.json: atomar, Form `.datei` (lesbar, sortiert, ISO 8601, B8)", .timeLimit(.minutes(1)))
    func profilDatei() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        k.setzeProfil(Profil(hauptziel: .aufbauen, groesseCm: 182, geburtsjahr: 1990, geschlecht: .maennlich))
        #expect(await warte { Dateien.existiert(k.ort.profilDatei) })
        #expect(dateinamen(k.ort.profilDatei.deletingLastPathComponent()) == ["profil.json"])
        let d = try Data(contentsOf: k.ort.profilDatei)
        #expect(inForm(d, .datei, als: ProfilDatei.self))
        #expect(String(decoding: d, as: UTF8.self).contains("\"geaendert\" : \"20"))
    }

    @Test("Vision-Hülle: im Simulator bewusst leer, auf dem Gerät Etiketten und 768er-Merkmal", .timeLimit(.minutes(1)))
    func vision() async throws {
        let (etiketten, merkmal) = await BildAnalyse.analysiere(Beispielfotos.jpeg(.training))
        #if targetEnvironment(simulator)
        #expect(etiketten.isEmpty && merkmal == nil)
        #else
        #expect(!etiketten.isEmpty)
        #expect(merkmal?.werte.count == 768)
        #endif
    }

    @Test("Neues Foto → Eintrag, Ablage in Eingang/, Training, Löschen", .timeLimit(.minutes(1)))
    func ablauf() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        #expect(k.bereit)

        let e = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .getraenk)
        #expect(e.revision == 1 && e.imStudio == nil)
        #if targetEnvironment(simulator)
        #expect(e.artVermutung == .getraenk && e.artQuelle == .geraet)
        #endif
        let eingang = k.ort.eingang
        #expect(await warte { dateinamen(eingang).contains("\(e.id).json") })
        #expect(dateinamen(eingang).contains("\(e.id).jpg"))

        // Art auf Training setzen → Merkmal wird nachgezogen, Vorschlag aus dem Plan bzw. leer
        let t = try await k.setzeArt(.training, fuer: e.id)
        #expect(t.artQuelle == .nutzer && t.revision == 2)
        // Im Simulator gibt es kein Vision-Merkmal: festes Merkmal einsetzen (der Ablauf dahinter ist derselbe)
        let geraet = Merkmal(werte: Array(repeating: 0.036, count: 768))
        if k.gedaechtnis.merkmal(fuer: e.id) == nil { k.gedaechtnis.merke(geraet, fuer: e.id) }
        let v = k.training.trainingsVorschlag(fuer: e.id)
        #expect(v.uebung == nil && v.saetze == Vorbelegung.leer())

        let saetze = Array(repeating: Satz(gewichtKg: 52.5, wiederholungen: 8), count: 5)
        try k.training.speichereTraining(TrainingsAngabe(uebung: "Bankdrücken", uebungQuelle: .nutzer, saetze: saetze), fuer: e.id)
        #expect(k.gedaechtnis.merkmale.first { $0.eintragId == e.id }?.uebung == "Bankdrücken")

        // Zweites Foto vom selben Gerät → Ähnlichkeit schlägt Bankdrücken mit den letzten Werten vor
        let e2 = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training))
        if k.gedaechtnis.merkmal(fuer: e2.id) == nil { k.gedaechtnis.merke(geraet, fuer: e2.id) }
        let v2 = k.training.trainingsVorschlag(fuer: e2.id)
        #expect(v2.uebung == "Bankdrücken" && v2.quelle == .aehnlichkeit && v2.saetze == saetze)

        try k.loesche(e.id)
        #expect(k.gedaechtnis.merkmal(fuer: e.id) == nil)
        #expect(k.speicher.eintraege.map(\.id) == [e2.id])
        #expect(await warte {
            (try? JSONDecoder().decode(Eintrag.self, from: Data(contentsOf: eingang.appendingPathComponent("\(e.id).json"))))?.geloescht == true
        })
        #expect(await warte { await k.ablage.anzahlAusstehend() == 0 })
    }

    @Test("Stand im Ersatzordner wird gelesen, Status und Plan-Vorschlag passen", .timeLimit(.minutes(1)))
    func stand() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        try Dateien.schreibeAtomar(JSONFormat.kodierer(.vertrag).encode(DemoDaten.stand()), nach: k.ort.standDatei)
        await k.hochfahren()
        #expect(await warte { k.standLeser.stand != nil })
        #expect(k.standLeser.zustand == .bereit)
        let e = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.training), art: .training, imStudio: true)
        let v = k.training.trainingsVorschlag(fuer: e.id)
        #expect(v.uebung == "Bankdrücken" && v.quelle == .plan)
        #expect(v.saetze.count == 5)
        #expect(k.status(fuer: e) == .wartet)
        #expect(k.frischesFoto()?.id == e.id)
        #expect(k.training.bekannteUebungen.contains("Kniebeuge"))
    }

    @Test("Demo-Modus legt Stand und Einträge an")
    func demo() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.kerntest.demo"))
        let k = ScottyKern(wurzel: tmp.url, demoZiel: "heute", einstellungen: Einstellungen(speicher: d))
        #expect(k.demoZiel == "heute")
        #expect(k.speicher.eintraege.count == 6)
        await k.hochfahren()
        #expect(await warte { k.standLeser.stand != nil })
        let ausgewertet = k.speicher.eintraege.filter { if case .ausgewertet = k.status(fuer: $0) { true } else { false } }
        #expect(ausgewertet.count == 4)
        #expect(DemoModus.ziel(argumente: ["Scotty", "-demo", "Training"]) == "training")
        #expect(DemoModus.ziel(argumente: ["Scotty", "-demo"]) == "heute")
        #expect(DemoModus.ziel(argumente: ["Scotty"]) == nil)
    }
}
