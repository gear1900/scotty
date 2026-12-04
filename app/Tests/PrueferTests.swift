import Foundation
import ImageIO
import Testing
@testable import Scotty

/// Prüfungen der Stufe A4: ein von der App erzeugter Eintrag gegen das Vertragsbeispiel, Datenverlust
/// (App direkt nach dem Auslösen beendet, zwei Änderungen kurz hintereinander) und große Fotos.
@MainActor
@Suite("Prüfer A4")
struct PrueferTests {
    func kern(_ tmp: TempOrdner) throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.a4.\(UUID().uuidString)"))
        return ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
    }

    func warte(_ bedingung: () async -> Bool) async -> Bool {
        for _ in 0..<100 {
            if await bedingung() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    /// JSON-Typ eines Werts aus `JSONSerialization` (Bool und Zahl getrennt).
    static func typ(_ wert: Any) -> String {
        if wert is NSNull { return "null" }
        if let n = wert as? NSNumber {
            return CFGetTypeID(n) == CFBooleanGetTypeID() ? "bool" : "zahl"
        }
        if wert is String { return "text" }
        if wert is [Any] { return "liste" }
        if wert is [String: Any] { return "objekt" }
        return "?"
    }

    static func objekt(_ daten: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: daten) as? [String: Any])
    }

    static let zeitMuster = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}[+-]\d{2}:\d{2}$/
    static let idMuster = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/

    @Test("Von der App erzeugter Eintrag passt Schlüssel für Schlüssel zum Vertragsbeispiel", .timeLimit(.minutes(1)))
    func eintragGegenVertrag() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()

        let e1 = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.training), artErsatz: .training)
        let eingangJSON = k.ort.eingang.appendingPathComponent("\(e1.id).json")
        #expect(await warte { (try? Self.objekt(Data(contentsOf: eingangJSON)))?["revision"] as? Int == 1 })

        try k.setzeNotiz("ging leicht", fuer: e1.id)
        try k.training.speichereTraining(TrainingsAngabe(uebung: "Bankdrücken", uebungQuelle: .nutzer,
                                                saetze: [Satz(gewichtKg: 50, wiederholungen: 8),
                                                         Satz(gewichtKg: 52.5, wiederholungen: 8)]), fuer: e1.id)
        #expect(await warte { (try? Self.objekt(Data(contentsOf: eingangJSON)))?["revision"] as? Int == 3 })

        let app = try Self.objekt(Data(contentsOf: eingangJSON))
        let beispiel = try Self.objekt(Data(VertragsBeispiele.eintrag.utf8))

        // Gleicher Schlüsselsatz, gleiche Typen (im_studio darf null sein: im Simulator ist kein Studio bekannt).
        // Vertrag 1.2: zusätzlich `gruppe`.
        #expect(Set(app.keys) == Set(beispiel.keys).union(["gruppe"]))
        for (schluessel, wert) in beispiel {
            let a = Self.typ(app[schluessel] as Any), b = Self.typ(wert)
            #expect(a == b || (schluessel == "im_studio" && a == "null"), "Typ von \(schluessel): App \(a), Vertrag \(b)")
        }
        let tApp = try #require(app["training"] as? [String: Any])
        let tBsp = try #require(beispiel["training"] as? [String: Any])
        #expect(Set(tApp.keys) == Set(tBsp.keys))
        let sApp = try #require((tApp["saetze"] as? [[String: Any]])?.last)
        let sBsp = try #require((tBsp["saetze"] as? [[String: Any]])?.first)
        #expect(Set(sApp.keys) == Set(sBsp.keys))
        #expect(Self.typ(sApp["gewicht_kg"] as Any) == "zahl" && Self.typ(sApp["wiederholungen"] as Any) == "zahl")
        #expect((sApp["gewicht_kg"] as? Double) == 52.5)

        // Werte nach Vertrag
        let id = try #require(app["id"] as? String)
        #expect(id.wholeMatch(of: Self.idMuster) != nil, "id klein geschrieben: \(id)")
        #expect(app["foto"] as? String == "\(id).jpg")
        #expect(app["vertrag"] as? Int == 1)
        for feld in ["aufgenommen", "geaendert"] {
            let text = try #require(app[feld] as? String)
            #expect(text.wholeMatch(of: Self.zeitMuster) != nil, "\(feld) mit Offset: \(text)")
        }
        #expect(["essen", "getraenk", "training", "waage", "supplement", "sonstiges"].contains(app["art_vermutung"] as? String ?? ""))
        #expect(["geraet", "nutzer"].contains(app["art_quelle"] as? String ?? ""))
        #expect(["aehnlichkeit", "plan", "nutzer"].contains(tApp["uebung_quelle"] as? String ?? ""))
        #expect(app["notiz"] as? String == "ging leicht")
        #expect(app["geloescht"] as? Bool == false)
        let auf = try #require(VertragsZeit.datum(app["aufgenommen"] as? String ?? ""))
        let geaendert = try #require(VertragsZeit.datum(app["geaendert"] as? String ?? ""))
        #expect(geaendert >= auf)

        // Foto im Eingang: JPEG, längste Kante ≤ 2048
        let foto = try Data(contentsOf: k.ort.eingang.appendingPathComponent("\(id).jpg"))
        let groesse = try #require(Bildverkleinerung.groesse(von: foto))
        #expect(max(groesse.breite, groesse.hoehe) <= 2048)
        #expect(foto.prefix(2) == Data([0xFF, 0xD8]))

        // Löschen: revision steigt weiter, geloescht = true
        try k.loesche(id)
        #expect(await warte { (try? Self.objekt(Data(contentsOf: eingangJSON)))?["geloescht"] as? Bool == true })
        #expect(try Self.objekt(Data(contentsOf: eingangJSON))["revision"] as? Int == 4)
    }

    @Test("Zwei Änderungen kurz hintereinander: Eingang hat am Ende die höchste Revision", .timeLimit(.minutes(1)))
    func zweiAenderungen() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        let e = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.essen), artErsatz: .essen)
        try k.setzeNotiz("erste", fuer: e.id)
        try k.setzeNotiz("zweite", fuer: e.id)
        _ = try await k.setzeArt(.getraenk, fuer: e.id)
        let url = k.ort.eingang.appendingPathComponent("\(e.id).json")
        #expect(await warte {
            let o = try? Self.objekt(Data(contentsOf: url))
            return o?["revision"] as? Int == 4 && o?["notiz"] as? String == "zweite" && o?["art_quelle"] as? String == "nutzer"
        })
        #expect(await warte { await k.ablage.anzahlAusstehend() == 0 })
    }

    @Test("Rohaufnahme: Name trägt Zeit, Ersatz-Art und id")
    func rohaufnahmeName() throws {
        let zeit = Date(timeIntervalSince1970: 1_763_448_072.345)
        let r = Rohaufnahme(id: "3F0C1C2E-6A53-4A0E-9D0B-0F6F0A4F2B11", zeitpunkt: zeit, artErsatz: .waage)
        #expect(r.dateiname == "1763448072345_waage_3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11.roh")
        let zurueck = try #require(Rohaufnahme(dateiname: r.dateiname))
        #expect(zurueck.id == r.id && zurueck.artErsatz == .waage)
        #expect(abs(zurueck.zeitpunkt.timeIntervalSince(zeit)) < 0.001)
        #expect(Rohaufnahme(dateiname: "1763448072345_-_3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11.roh")?.artErsatz == nil)
        #expect(Rohaufnahme(dateiname: "kaputt.roh") == nil)
        #expect(Rohaufnahme(dateiname: "1_x_y.jpg") == nil)
    }

    @Test("App direkt nach dem Auslösen beendet: Rohaufnahme wird beim nächsten Start Eintrag", .timeLimit(.minutes(1)))
    func rohaufnahmeNachholen() async throws {
        let tmp = TempOrdner()
        // „Erster Lauf“: Rohdaten sind gesichert, dann wird die App beendet (kein Eintrag entstanden).
        let zeit = Date(timeIntervalSince1970: (Zeitgeber.jetzt.timeIntervalSince1970 - 600).rounded())
        let roh = Rohaufnahme(id: UUID().uuidString, zeitpunkt: zeit, artErsatz: .essen)
        let ordner = tmp.url.appendingPathComponent("Aufnahmen", isDirectory: true)
        try Dateien.schreibeAtomar(Beispielfotos.jpeg(.essen), nach: ordner.appendingPathComponent(roh.dateiname))
        // Zweite Rohaufnahme, deren Eintrag schon angelegt war (beendet zwischen Anlegen und Aufräumen): keine Dublette.
        let k0 = try kern(tmp)
        let schon = try k0.speicher.anlegen(jpeg: Beispielfotos.jpeg(.waage), art: .waage, imStudio: nil, aufgenommen: zeit)
        let roh2 = Rohaufnahme(id: schon.id, zeitpunkt: zeit, artErsatz: .waage)
        try Dateien.schreibeAtomar(Beispielfotos.jpeg(.waage), nach: ordner.appendingPathComponent(roh2.dateiname))
        // Unlesbare Rohaufnahme wird verworfen statt ewig wiederholt.
        let kaputt = Rohaufnahme(id: UUID().uuidString, zeitpunkt: zeit, artErsatz: nil)
        try Dateien.schreibeAtomar(Data("kein bild".utf8), nach: ordner.appendingPathComponent(kaputt.dateiname))

        // „Zweiter Lauf“
        let k = try kern(tmp)
        await k.hochfahren()
        let e = try #require(k.speicher.eintrag(roh.id))
        #expect(e.aufgenommen == zeit && e.artVermutung == .essen && e.revision == 1 && e.imStudio == nil)
        #expect(k.speicher.eintraege.count == 2)
        #expect(k.speicher.eintrag(kaputt.id) == nil)
        #expect(dateinamen(ordner).isEmpty)
        #expect(await warte { dateinamen(k.ort.eingang).contains("\(e.id).json") && dateinamen(k.ort.eingang).contains("\(e.id).jpg") })
    }

    @Test("Normales Foto hinterlässt keine Rohaufnahme", .timeLimit(.minutes(1)))
    func keineReste() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        _ = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.getraenk), artErsatz: .getraenk)
        #expect(dateinamen(k.fotokette.aufnahmenOrdner).isEmpty)
        await #expect(throws: Bildverkleinerung.Fehler.self) { try await k.fotokette.neuesFoto(Data("x".utf8)) }
        #expect(dateinamen(k.fotokette.aufnahmenOrdner).isEmpty)
    }

    @Test("Großes Foto (48 Megapixel) wird auf 2048 px verkleinert", .timeLimit(.minutes(1)))
    func grossesFoto() async throws {
        let daten = try BildTests.testbild(breite: 8064, hoehe: 6048)
        let uhr = ContinuousClock(), start = uhr.now
        let jpeg = try await Bildverkleinerung.jpegImHintergrund(aus: daten)
        let dauer = Double((uhr.now - start) / .milliseconds(1)) / 1000
        let g = try #require(Bildverkleinerung.groesse(von: jpeg))
        #expect(g.breite == 2048 && g.hoehe == 1536)
        print("A4-Messung: 8064×6048 → 2048×1536 in \(Int(dauer * 1000)) ms, \(daten.count / 1024) KB → \(jpeg.count / 1024) KB")
        #expect(dauer < 3)
    }
}
