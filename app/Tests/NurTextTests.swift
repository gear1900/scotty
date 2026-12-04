import Foundation
import Testing
@testable import Scotty

/// „Nur Text“ (Vertrag 1.1): Eintrag ohne Foto, `foto: null`, nicht leere `notiz`.
@MainActor
@Suite("Nur Text (Eintrag ohne Foto)")
struct NurTextTests {
    func kern(_ tmp: TempOrdner) throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.nurtext.\(UUID().uuidString)"))
        return ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
    }

    func warte(_ bedingung: () async -> Bool) async -> Bool {
        for _ in 0..<100 {
            if await bedingung() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    @Test("Lesen: \"foto\": null ist ein Text-Eintrag, fehlender Schlüssel bleibt <id>.jpg")
    func lesen() throws {
        let json = #"""
        {"vertrag": 1, "id": "aaaa-bbbb", "revision": 1, "aufgenommen": "2026-11-18T06:41:12+01:00",
         "foto": null, "notiz": "zwei Bier", "art_vermutung": "getraenk", "art_quelle": "nutzer"}
        """#
        let e = try JSONDecoder().decode(Eintrag.self, from: Data(json.utf8))
        #expect(e.foto == nil && e.istNurText && e.notiz == "zwei Bier")
        let alt = try JSONDecoder().decode(Eintrag.self, from: Data(#"{"id": "cccc", "aufgenommen": "2026-11-18T06:41:12+01:00"}"#.utf8))
        #expect(alt.foto == "cccc.jpg" && !alt.istNurText)
    }

    @Test("Anlegen: automatisch → sonstiges/geraet, gewählte Art → nutzer; Zeitpunkt wie gewählt; leerer Text abgewiesen")
    func anlegen() throws {
        let tmp = TempOrdner()
        let s = EintragsSpeicher(ordner: tmp.unter("E"))
        let jetzt = Date(timeIntervalSince1970: 1_800_000_000)
        s.uhr = { jetzt }
        let auto = try s.anlegenText("  Handvoll Nüsse \n", art: nil)
        #expect(auto.foto == nil && auto.notiz == "Handvoll Nüsse")
        #expect(auto.artVermutung == .sonstiges && auto.artQuelle == .geraet)
        #expect(auto.aufgenommen == jetzt && auto.revision == 1 && auto.imStudio == nil && auto.training == nil)
        #expect(dateinamen(tmp.unter("E")) == ["\(auto.id).json"])

        let gestern = jetzt.addingTimeInterval(-20 * 3600)
        let bier = try s.anlegenText("Zwei Bier", art: .getraenk, aufgenommen: gestern)
        #expect(bier.artVermutung == .getraenk && bier.artQuelle == .nutzer)
        #expect(bier.aufgenommen == gestern && bier.geaendert == jetzt)

        #expect(throws: EintragsSpeicher.Fehler.self) { try s.anlegenText("   ", art: nil) }
        #expect(throws: EintragsSpeicher.Fehler.self) { try s.setzeNotiz("", fuer: bier.id) }
        #expect(try s.setzeNotiz("Drei Bier", fuer: bier.id).revision == 2)
    }

    @Test("Ablage: nur JSON im Eingang, Löschmarke", .timeLimit(.minutes(1)))
    func ablage() async throws {
        let tmp = TempOrdner()
        let ort = Ablageort(documents: tmp.unter("Ersatz/Documents"))
        let s = EintragsSpeicher(ordner: tmp.unter("Eintraege"))
        let a = Ablage(lokalerOrdner: tmp.unter("Eintraege"), protokollDatei: tmp.url.appendingPathComponent("p.json"), ort: ort)
        let jetzt = Zeitgeber.jetzt
        let alt = try s.anlegenText("Kreatin vergessen zu fotografieren", art: .supplement,
                                    aufgenommen: jetzt.addingTimeInterval(-9 * 86_400))
        _ = try s.setzeNotiz("Kreatin 5 g, vergessen zu fotografieren", fuer: alt.id)
        let neu = try s.anlegenText("Apfel", art: nil)
        #expect(await a.nachholen() == AblageBericht(geschrieben: 2, fehlgeschlagen: 0, ausstehend: 0))
        #expect(dateinamen(ort.eingang) == ["\(alt.id).json", "\(neu.id).json"])
        let roh = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: ort.eingang.appendingPathComponent("\(neu.id).json"))) as? [String: Any])
        #expect(roh["foto"] is NSNull)
        #expect(Set(roh.keys).count == 13)   // 12 aus Vertrag 1.0 + `gruppe` (1.2)

        try s.loesche(neu.id)
        #expect(await a.ablegen(id: neu.id))
        let geloescht = try JSONDecoder().decode(Eintrag.self, from: Data(contentsOf: ort.eingang.appendingPathComponent("\(neu.id).json")))
        #expect(geloescht.geloescht && geloescht.foto == nil)
    }

    @Test("Text-Eintrag der App passt Schlüssel für Schlüssel zum Vertragsbeispiel (foto null)", .timeLimit(.minutes(1)))
    func gegenVertrag() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        let e = try k.neuerText("Abends noch eine Handvoll Nüsse", art: .essen)
        let datei = k.ort.eingang.appendingPathComponent("\(e.id).json")
        #expect(await warte { Dateien.existiert(datei) })
        let app = try PrueferTests.objekt(Data(contentsOf: datei))
        let beispiel = try PrueferTests.objekt(Data(VertragsBeispiele.eintrag.utf8))
        #expect(Set(app.keys) == Set(beispiel.keys).union(["gruppe"]))
        #expect(app["foto"] is NSNull)
        #expect(app["notiz"] as? String == "Abends noch eine Handvoll Nüsse")
        #expect(app["art_quelle"] as? String == "nutzer" && app["art_vermutung"] as? String == "essen")
        #expect(app["training"] is NSNull && app["im_studio"] is NSNull)
        #expect((app["aufgenommen"] as? String)?.wholeMatch(of: PrueferTests.zeitMuster) != nil)
        #expect(!Dateien.existiert(k.ort.eingang.appendingPathComponent("\(e.id).jpg")))
    }

    @Test("Text-Einträge zählen nicht als „letztes Foto“; Navigation öffnet für sie immer die Notiz")
    func navigation() throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        let jetzt = Testzeit.jetzt
        let s = k.speicher
        let foto = try s.anlegen(jpeg: Beispielfotos.jpeg(.training), art: .training, imStudio: nil,
                                 aufgenommen: jetzt.addingTimeInterval(-600))
        let text = try s.anlegenText("Klimmzüge 3 × 8", art: .training, aufgenommen: jetzt.addingTimeInterval(-60))
        #expect(k.frischesFoto(jetzt: jetzt)?.id == foto.id)
        #expect(Navigation.aufloesen(.notizZumLetztenFoto, eintraege: s.eintraege, jetzt: jetzt).blatt == .notiz(foto.id))
        #expect(Navigation.aufloesen(.saetzeZumLetztenTraining, eintraege: s.eintraege, jetzt: jetzt).blatt == .saetze(foto.id))
        #expect(Navigation.aufloesen(.eingabe(text.id), eintraege: s.eintraege, jetzt: jetzt).blatt == .notiz(text.id))
        #expect(Navigation.aufloesen(.text, eintraege: s.eintraege, jetzt: jetzt) == .init(bildschirm: .kamera, blatt: .text))
        #expect(UebersichtRechnung.anzahlText([foto, text]) == "2 Einträge")
        #expect(UebersichtRechnung.anzahlText([foto]) == "1 Foto")
    }

    @Test("Intent „Text notieren“ öffnet das Blatt über der Kamera")
    func intent() async throws {
        _ = try await TextNotierenIntent().perform()
        let n = Navigation.shared
        #expect(n.blatt == .text || n.offeneAnfrage == .text)
        n.blatt = nil
    }
}
