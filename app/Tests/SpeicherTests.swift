import Foundation
import ImageIO
import Testing
@testable import Scotty

/// Temporärer Ordner, der am Ende gelöscht wird.
final class TempOrdner: Sendable {
    let url: URL
    init() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("scotty-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }
    func unter(_ pfad: String) -> URL { url.appendingPathComponent(pfad, isDirectory: true) }
}

func dateinamen(_ url: URL) -> Set<String> {
    Set(((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).filter { !$0.hasPrefix(".") })
}

/// Liegt `daten` in der Form `form` vor? In dieser Form neu geschrieben, ergibt sich genau derselbe Text (B8).
func inForm<T: Codable>(_ daten: Data, _ form: JSONFormat.Form, als: T.Type) -> Bool {
    guard let wert = try? JSONFormat.dekodierer(form).decode(T.self, from: daten),
          let neu = try? JSONFormat.kodierer(form).encode(wert) else { return false }
    return neu == daten
}

@MainActor
@Suite("Eintrags-Speicher")
struct SpeicherTests {
    @Test("Anlegen schreibt Foto und JSON, Revision 1")
    func anlegen() throws {
        let tmp = TempOrdner()
        let s = EintragsSpeicher(ordner: tmp.unter("E"))
        let e = try s.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        #expect(e.revision == 1)
        #expect(dateinamen(tmp.unter("E")) == ["\(e.id).jpg", "\(e.id).json"])
        #expect(s.eintraege.map(\.id) == [e.id])
        #expect(s.letzter?.id == e.id)
        let gelesen = try JSONDecoder().decode(Eintrag.self, from: Data(contentsOf: s.jsonURL(fuer: e.id)))
        #expect(gelesen.id == e.id && gelesen.artVermutung == .essen && gelesen.imStudio == nil)
    }

    @Test("Änderungen erhöhen die Revision, gleiche Werte nicht")
    func aendern() throws {
        let tmp = TempOrdner()
        let s = EintragsSpeicher(ordner: tmp.unter("E"))
        var uhr = Date(timeIntervalSince1970: 1_800_000_000)
        s.uhr = { [uhr] in uhr }
        let e = try s.anlegen(jpeg: Beispielfotos.jpeg(.training), art: .sonstiges, imStudio: true)
        uhr = uhr.addingTimeInterval(60)
        s.uhr = { [uhr] in uhr }

        let n = try s.setzeNotiz("ging leicht", fuer: e.id)
        #expect(n.revision == 2 && n.notiz == "ging leicht")
        #expect(n.geaendert == uhr)
        #expect(try s.setzeNotiz("ging leicht", fuer: e.id).revision == 2)

        let a = try s.setzeArt(.training, fuer: e.id)
        #expect(a.revision == 3 && a.artVermutung == .training && a.artQuelle == .nutzer)
        // Geräte-Vermutung überschreibt die eigene Wahl nicht
        #expect(try s.setzeArtVermutung(.essen, fuer: e.id).artVermutung == .training)

        let t = TrainingsAngabe(uebung: "Bankdrücken", uebungQuelle: .nutzer, saetze: [Satz(gewichtKg: 50, wiederholungen: 8)])
        #expect(try s.setzeTraining(t, fuer: e.id).revision == 4)
        #expect(try s.setzeTraining(nil, fuer: e.id).training == nil)

        // Auf der Platte steht der letzte Stand
        let neu = EintragsSpeicher(ordner: tmp.unter("E"))
        #expect(neu.eintrag(e.id)?.revision == 5)
        #expect(neu.eintrag(e.id)?.notiz == "ging leicht")
        #expect(neu.eintrag(e.id)?.artQuelle == .nutzer)
    }

    @Test("Löschen setzt die Löschmarke und blendet aus")
    func loeschen() throws {
        let tmp = TempOrdner()
        let s = EintragsSpeicher(ordner: tmp.unter("E"))
        let a = try s.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil, aufgenommen: Zeitgeber.jetzt.addingTimeInterval(-60))
        let b = try s.anlegen(jpeg: Beispielfotos.jpeg(.getraenk), art: .getraenk, imStudio: nil)
        #expect(s.eintraege.map(\.id) == [b.id, a.id])
        let g = try s.loesche(b.id)
        #expect(g.geloescht && g.revision == 2)
        #expect(s.eintraege.map(\.id) == [a.id])
        #expect(s.alle.count == 2)
        let neu = EintragsSpeicher(ordner: tmp.unter("E"))
        #expect(neu.eintrag(b.id)?.geloescht == true)
        #expect(neu.eintraege.map(\.id) == [a.id])
    }

    @Test("Unbekannte id wirft einen Fehler")
    func unbekannt() {
        let tmp = TempOrdner()
        let s = EintragsSpeicher(ordner: tmp.unter("E"))
        #expect(throws: EintragsSpeicher.Fehler.self) { try s.setzeNotiz("x", fuer: "gibt-es-nicht") }
    }

    @Test("Atomares Schreiben hinterlässt keine Zwischendateien")
    func atomar() throws {
        let tmp = TempOrdner()
        let s = EintragsSpeicher(ordner: tmp.unter("E"))
        let e = try s.anlegen(jpeg: Beispielfotos.jpeg(.waage), art: .waage, imStudio: false)
        for i in 0..<20 { try s.setzeNotiz("Notiz \(i)", fuer: e.id) }
        #expect(dateinamen(tmp.unter("E")).count == 2)
        #expect(s.eintrag(e.id)?.revision == 21)
    }

    @Test("Änderungen werden gemeldet")
    func meldung() throws {
        let tmp = TempOrdner()
        let s = EintragsSpeicher(ordner: tmp.unter("E"))
        var gemeldet: [Int] = []
        s.beiAenderung = { gemeldet.append($0.revision) }
        let e = try s.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        try s.setzeNotiz("a", fuer: e.id)
        try s.setzeNotiz("a", fuer: e.id)
        try s.loesche(e.id)
        #expect(gemeldet == [1, 2, 3])
    }

    @Test("Anlegen aus großem Foto verkleinert auf 2048 px")
    func anlegenVerkleinert() async throws {
        let tmp = TempOrdner()
        let s = EintragsSpeicher(ordner: tmp.unter("E"))
        let gross = try BildTests.testbild(breite: 4032, hoehe: 3024)
        let e = try await s.anlegen(foto: gross, art: .essen, imStudio: nil)
        let daten = try Data(contentsOf: s.fotoURL(fuer: e.id))
        let g = try #require(Bildverkleinerung.groesse(von: daten))
        #expect(g.breite == 2048 && g.hoehe == 1536)
    }
}

@Suite("Ablage")
struct AblageTests {
    @MainActor
    func aufbau(_ tmp: TempOrdner) -> (EintragsSpeicher, Ablage, Ablageort) {
        let ort = Ablageort(documents: tmp.unter("Ablage/Documents"))
        let s = EintragsSpeicher(ordner: tmp.unter("Eintraege"))
        let a = Ablage(lokalerOrdner: tmp.unter("Eintraege"), protokollDatei: tmp.url.appendingPathComponent("protokoll.json"), ort: ort)
        return (s, a, ort)
    }

    @Test("Ablegen schreibt Foto und JSON nach Eingang/, Änderungen überschreiben")
    func ablegen() async throws {
        let tmp = TempOrdner()
        let (s, a, ort) = await aufbau(tmp)
        let e = try await s.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        #expect(await a.ablegen(id: e.id))
        #expect(dateinamen(ort.eingang) == ["\(e.id).jpg", "\(e.id).json"])
        try await s.setzeNotiz("lecker", fuer: e.id)
        #expect(await a.anzahlAusstehend() == 1)
        #expect(await a.ablegen(id: e.id))
        let imEingang = try JSONDecoder().decode(Eintrag.self, from: Data(contentsOf: ort.eingang.appendingPathComponent("\(e.id).json")))
        #expect(imEingang.revision == 2 && imEingang.notiz == "lecker")
        #expect(await a.anzahlAusstehend() == 0)
        // Foto ist byte-gleich zur lokalen Kopie
        let lokal = try Data(contentsOf: await s.fotoURL(fuer: e.id))
        #expect(try Data(contentsOf: ort.eingang.appendingPathComponent("\(e.id).jpg")) == lokal)
    }

    @Test("Nachholen: alles Fehlende wird übertragen, danach nichts mehr")
    func nachholen() async throws {
        let tmp = TempOrdner()
        let (s, a, ort) = await aufbau(tmp)
        let e1 = try await s.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        let e2 = try await s.anlegen(jpeg: Beispielfotos.jpeg(.getraenk), art: .getraenk, imStudio: nil)
        #expect(await a.nachholen() == AblageBericht(geschrieben: 2, fehlgeschlagen: 0, ausstehend: 0))
        #expect(await a.nachholen().geschrieben == 0)
        #expect(dateinamen(ort.eingang) == ["\(e1.id).jpg", "\(e1.id).json", "\(e2.id).jpg", "\(e2.id).json"])
    }

    @Test("Protokoll überlebt einen Neustart")
    func protokollPersistent() async throws {
        let tmp = TempOrdner()
        let (s, a, ort) = await aufbau(tmp)
        let e = try await s.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        await a.nachholen()
        let neu = Ablage(lokalerOrdner: tmp.unter("Eintraege"), protokollDatei: tmp.url.appendingPathComponent("protokoll.json"), ort: ort)
        #expect(await neu.anzahlAusstehend() == 0)
        _ = e
    }

    @Test("Gelöschter Eintrag: Löschmarke landet im Eingang, lokales Foto wird entfernt")
    func loeschmarke() async throws {
        let tmp = TempOrdner()
        let (s, a, ort) = await aufbau(tmp)
        let e = try await s.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        try await s.loesche(e.id)
        await a.nachholen()
        let imEingang = try JSONDecoder().decode(Eintrag.self, from: Data(contentsOf: ort.eingang.appendingPathComponent("\(e.id).json")))
        #expect(imEingang.geloescht && imEingang.revision == 2)
        #expect(Dateien.existiert(ort.eingang.appendingPathComponent("\(e.id).jpg")))
        #expect(!Dateien.existiert(await s.fotoURL(fuer: e.id)))
    }
}

@Suite("Stand-Leser")
struct StandLeserTests {
    @Test("Fehlende Datei, gültige Datei")
    func ladeDatei() throws {
        let tmp = TempOrdner()
        let url = tmp.url.appendingPathComponent("Stand/stand.json")
        guard case .fehlt = StandLeser.ladeDatei(url) else { Issue.record("erwartet: fehlt"); return }
        try Dateien.schreibeAtomar(Data(VertragsBeispiele.stand.utf8), nach: url)
        guard case .daten(let d) = StandLeser.ladeDatei(url) else { Issue.record("erwartet: daten"); return }
        #expect(try StandLeser.dekodiere(d).heute?.kcal == 1470)
    }

    @MainActor
    @Test("Leser meldet neuen Stand und erkennt Änderungen")
    func leser() async throws {
        let tmp = TempOrdner()
        let ort = Ablageort(documents: tmp.unter("Documents"))
        let leser = StandLeser(ort: ort)
        await leser.neuLaden()
        #expect(leser.zustand == .keineDatei && leser.stand == nil)

        var gemeldet = 0
        leser.beiNeuemStand = { _ in gemeldet += 1 }
        try Dateien.schreibeAtomar(Data(VertragsBeispiele.stand.utf8), nach: ort.standDatei)
        await leser.neuLaden()
        #expect(leser.zustand == .bereit && leser.stand?.ziele.kcal == 2300 && gemeldet == 1)
        await leser.neuLaden()
        #expect(gemeldet == 1)

        var s = try #require(leser.stand)
        s.ziele.kcal = 2500
        try Dateien.schreibeAtomar(JSONFormat.kodierer(.vertrag).encode(s), nach: ort.standDatei)
        await leser.neuLaden()
        #expect(leser.stand?.ziele.kcal == 2500 && gemeldet == 2)

        // Kaputte Datei: alter Stand bleibt stehen
        try Dateien.schreibeAtomar(Data("{kaputt".utf8), nach: ort.standDatei)
        await leser.neuLaden()
        #expect(leser.stand?.ziele.kcal == 2500 && leser.zustand == .bereit)
    }
}

@Suite("Dateien")
struct DateienTests {
    @Test("Anhängen: legt Ordner und Datei an, hängt danach hinten an (Prüfstand-Zeilen, B8)")
    func anhaengen() throws {
        let tmp = TempOrdner()
        let datei = tmp.url.appendingPathComponent("neu/zeilen.jsonl")
        try Dateien.anhaengen(Data("eins\n".utf8), an: datei)
        try Dateien.anhaengen(Data("zwei\n".utf8), an: datei)
        #expect(try String(contentsOf: datei, encoding: .utf8) == "eins\nzwei\n")
        #expect(dateinamen(datei.deletingLastPathComponent()) == ["zeilen.jsonl"])
    }
}

/// B8: ein Weg für JSON. Die erwarteten Texte stammen aus den Kodierern, die vor der Zusammenlegung (1.12.2026) an den
/// einzelnen Stellen standen; ändert sich eine Form, ändern sich Dateien auf dem Gerät und im Tresor.
@Suite("JSON-Format")
struct JSONFormatTests {
    /// Schlüssel absichtlich unsortiert, „/“ im Text, Datum mit Bruchteil.
    struct Probe: Codable, Equatable {
        var zeit: Date
        var pfad: String
        var liste: [Int]
    }

    struct NurZeit: Codable, Equatable { var zeit: Date }

    static let zeit = Date(timeIntervalSinceReferenceDate: 786_192_800.5)   // 30.11.2025 10:53:20,5 UTC
    static let probe = Probe(zeit: zeit, pfad: "a/b", liste: [1, 2])

    static func text(_ form: JSONFormat.Form, _ wert: some Encodable) throws -> String {
        String(decoding: try JSONFormat.kodierer(form).encode(wert), as: UTF8.self)
    }

    @Test("Sortierte Formen: Zeichen für Zeichen wie vorher (Einrückung, Reihenfolge, Datum, „/“)")
    func sortiert() throws {
        let erwartet: [JSONFormat.Form: String] = [
            .vertrag: "{\n  \"liste\" : [\n    1,\n    2\n  ],\n  \"pfad\" : \"a/b\",\n  \"zeit\" : 786192800.5\n}",
            .geraet: "{\n  \"liste\" : [\n    1,\n    2\n  ],\n  \"pfad\" : \"a/b\",\n  \"zeit\" : \"2025-11-30T10:53:20Z\"\n}",
            .datei: "{\n  \"liste\" : [\n    1,\n    2\n  ],\n  \"pfad\" : \"a\\/b\",\n  \"zeit\" : \"2025-11-30T10:53:20Z\"\n}",
            .labor: "{\n  \"liste\" : [\n    1,\n    2\n  ],\n  \"pfad\" : \"a\\/b\",\n  \"zeit\" : 786192800.5\n}",
            .sortiert: "{\"liste\":[1,2],\"pfad\":\"a\\/b\",\"zeit\":786192800.5}",
            .zeile: "{\"liste\":[1,2],\"pfad\":\"a/b\",\"zeit\":\"2025-11-30T10:53:20Z\"}",
        ]
        for (form, text) in erwartet {
            #expect(try Self.text(form, Self.probe) == text, "\(form)")
            #expect(JSONFormat.kodierer(form).outputFormatting.contains(.sortedKeys))
        }
        // Jede Form ist hier oder im nächsten Test festgehalten.
        #expect(Set(erwartet.keys).union([.knapp, .knappIso]) == Set(JSONFormat.Form.allCases))
    }

    /// Ohne `.sortedKeys` mischt Swift die Schlüssel je Lauf; das war schon vorher so. Festgehalten sind Leerraum,
    /// Datum und „/“.
    @Test("Knappe Formen: ohne Leerraum, unsortiert, „/“ als „\\/“")
    func knapp() throws {
        for (form, zeit) in [(JSONFormat.Form.knapp, "786192800.5"), (.knappIso, "\"2025-11-30T10:53:20Z\"")] {
            #expect(try Self.text(form, NurZeit(zeit: Self.zeit)) == "{\"zeit\":\(zeit)}", "\(form)")
            #expect(try Self.text(form, ["a/b"]) == "[\"a\\/b\"]")
            #expect(try Self.text(form, [1, 2]) == "[1,2]")
            #expect(JSONFormat.kodierer(form).outputFormatting == [])
        }
    }

    @Test("Jede Form liest, was sie schreibt; ISO 8601 kappt Bruchteile, die Zahl behält sie")
    func zurueck() throws {
        for form in JSONFormat.Form.allCases {
            let gelesen = try JSONFormat.dekodierer(form).decode(Probe.self, from: JSONFormat.kodierer(form).encode(Self.probe))
            var erwartet = Self.probe
            if form.datumIso { erwartet.zeit = Date(timeIntervalSinceReferenceDate: 786_192_800) }
            #expect(gelesen == erwartet, "\(form)")
        }
    }
}

@Suite("Bildverkleinerung")
struct BildTests {
    static func testbild(breite: Int, hoehe: Int, gps: Bool = false) throws -> Data {
        let ctx = CGContext(data: nil, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.3, green: 0.5, blue: 0.2, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: breite, height: hoehe))
        let bild = ctx.makeImage()!
        let out = NSMutableData()
        let ziel = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil)!
        var props: [CFString: Any] = [:]
        if gps {
            props[kCGImagePropertyGPSDictionary] = [kCGImagePropertyGPSLatitude: 48.1, kCGImagePropertyGPSLatitudeRef: "N",
                                                    kCGImagePropertyGPSLongitude: 11.6, kCGImagePropertyGPSLongitudeRef: "E"]
        }
        CGImageDestinationAddImage(ziel, bild, props as CFDictionary)
        guard CGImageDestinationFinalize(ziel) else { throw Bildverkleinerung.Fehler.nichtGeschrieben }
        return out as Data
    }

    @Test("Querformat 4032×3024 → 2048×1536")
    func quer() throws {
        let d = try Bildverkleinerung.jpeg(aus: Self.testbild(breite: 4032, hoehe: 3024))
        let g = try #require(Bildverkleinerung.groesse(von: d))
        #expect(g.breite == 2048 && g.hoehe == 1536)
    }

    @Test("Hochformat 3024×4032 → 1536×2048")
    func hoch() throws {
        let d = try Bildverkleinerung.jpeg(aus: Self.testbild(breite: 3024, hoehe: 4032))
        let g = try #require(Bildverkleinerung.groesse(von: d))
        #expect(g.breite == 1536 && g.hoehe == 2048)
    }

    @Test("Kleine Bilder bleiben so groß")
    func klein() throws {
        let d = try Bildverkleinerung.jpeg(aus: Self.testbild(breite: 800, hoehe: 600))
        let g = try #require(Bildverkleinerung.groesse(von: d))
        #expect(g.breite == 800 && g.hoehe == 600)
    }

    @Test("GPS-Daten werden entfernt, Ausgabe ist JPEG")
    func ohneGPS() throws {
        let roh = try Self.testbild(breite: 3000, hoehe: 2000, gps: true)
        let q0 = CGImageSourceCreateWithData(roh as CFData, nil)!
        let p0 = CGImageSourceCopyPropertiesAtIndex(q0, 0, nil) as! [CFString: Any]
        #expect(p0[kCGImagePropertyGPSDictionary] != nil)
        let d = try Bildverkleinerung.jpeg(aus: roh)
        let q = CGImageSourceCreateWithData(d as CFData, nil)!
        #expect(CGImageSourceGetType(q) as String? == "public.jpeg")
        let p = CGImageSourceCopyPropertiesAtIndex(q, 0, nil) as! [CFString: Any]
        #expect(p[kCGImagePropertyGPSDictionary] == nil)
    }

    @Test("Unlesbare Daten werfen")
    func unlesbar() {
        #expect(throws: Bildverkleinerung.Fehler.self) { try Bildverkleinerung.jpeg(aus: Data("kein bild".utf8)) }
    }

    @Test("Beispielfotos sind gültige JPEGs in 1600×1200")
    func beispielfotos() throws {
        for art in Art.allCases {
            let g = try #require(Bildverkleinerung.groesse(von: Beispielfotos.jpeg(art)))
            #expect(g.breite == 1600 && g.hoehe == 1200)
        }
    }
}
