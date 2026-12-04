import CryptoKit
import Foundation
import Testing
@testable import Scotty

/// Testvektor, erzeugt mit `TresorFormat` (dieselbe Datei nutzt das Mac-Werkzeug `scotty-tresor`, dessen
/// `swift test` denselben Vektor liest).
private enum TresorVektor {
    static let schluessel = SymmetricKey(data: Data((0..<32).map { UInt8($0) }))
    static let pfad = "Rueckmeldung/beispiel.json"
    static let klartext = #"{"hallo":"tresor"}"#
    static let datei = "U0NPVFRZMaCDqdNgDGLK0Qjjyt7vQs+osobkq4Mfbk//Nqnbmzj6My9XZkV40XRQTxp/oNw="
    static let code = "000G4-0R40M-30E20-9185G-R38E1-W8124-GK2GA-HC5RR-34D1P-70X3R-FGCC"
    static let pruefwert = "af3ce72d"
}

private func schreibe(_ text: String, _ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

private func gleich(_ a: SymmetricKey, _ b: SymmetricKey) -> Bool { TresorFormat.bytes(a) == TresorFormat.bytes(b) }

@Suite("Tresor: Format und Code")
struct TresorFormatTests {
    @Test("Verschlüsseln und Entschlüsseln: Rundreise, kein Klartext in der Datei")
    func rundreise() throws {
        let k = TresorFormat.neuerSchluessel()
        let klar = Data(#"{"kcal": 2150, "notiz": "geheim"}"#.utf8)
        let datei = try TresorFormat.verschluesseln(klar, pfad: "Stand/stand.json", schluessel: k)
        #expect(datei.prefix(7) == Data("SCOTTY1".utf8))
        #expect(datei.count == 7 + 12 + klar.count + 16)
        #expect(datei.range(of: Data("geheim".utf8)) == nil)
        #expect(try TresorFormat.entschluesseln(datei, pfad: "Stand/stand.json", schluessel: k) == klar)
        // Führender Schrägstrich und NFD-Schreibweise meinen denselben Pfad.
        let nfd = "Geraet/m\u{0075}\u{0308}sli.json"
        let nfc = "Geraet/m\u{00FC}sli.json"
        let d2 = try TresorFormat.verschluesseln(klar, pfad: "/" + nfd, schluessel: k)
        #expect(try TresorFormat.entschluesseln(d2, pfad: nfc, schluessel: k) == klar)
    }

    @Test("Falscher Schlüssel scheitert")
    func falscherSchluessel() throws {
        let datei = try TresorFormat.verschluesseln(Data("x".utf8), pfad: "a.json", schluessel: TresorFormat.neuerSchluessel())
        #expect(throws: TresorFehler.falscherSchluessel) {
            try TresorFormat.entschluesseln(datei, pfad: "a.json", schluessel: TresorFormat.neuerSchluessel())
        }
    }

    @Test("Vertauschter Pfad scheitert")
    func vertauschterPfad() throws {
        let k = TresorFormat.neuerSchluessel()
        let datei = try TresorFormat.verschluesseln(Data("x".utf8), pfad: "Eingang/a.json", schluessel: k)
        #expect(throws: TresorFehler.falscherSchluessel) {
            try TresorFormat.entschluesseln(datei, pfad: "Eingang/b.json", schluessel: k)
        }
    }

    @Test("Falsche Kennung, beschädigt, verändert, ungültiger Pfad")
    func kaputt() throws {
        let k = TresorFormat.neuerSchluessel()
        let datei = try TresorFormat.verschluesseln(Data("hallo".utf8), pfad: "a.json", schluessel: k)
        #expect(throws: TresorFehler.falscheKennung) { try TresorFormat.entschluesseln(Data("{}".utf8), pfad: "a.json", schluessel: k) }
        #expect(throws: TresorFehler.beschaedigt) { try TresorFormat.entschluesseln(datei.prefix(20), pfad: "a.json", schluessel: k) }
        var veraendert = datei
        veraendert[veraendert.count - 20] ^= 0x01
        #expect(throws: TresorFehler.falscherSchluessel) { try TresorFormat.entschluesseln(veraendert, pfad: "a.json", schluessel: k) }
        #expect(throws: TresorFehler.ungueltigerPfad("Eingang/../Stand/x")) {
            try TresorFormat.verschluesseln(Data(), pfad: "Eingang/../Stand/x", schluessel: k)
        }
    }

    @Test("Testvektor des Mac-Werkzeugs")
    func testvektor() throws {
        let datei = try #require(Data(base64Encoded: TresorVektor.datei))
        let klar = try TresorFormat.entschluesseln(datei, pfad: TresorVektor.pfad, schluessel: TresorVektor.schluessel)
        #expect(String(decoding: klar, as: UTF8.self) == TresorVektor.klartext)
        #expect(TresorCode.code(TresorVektor.schluessel) == TresorVektor.code)
        #expect(TresorFormat.pruefwert(TresorVektor.schluessel) == TresorVektor.pruefwert)
    }

    @Test("Wiederherstellungscode hin und zurück")
    func codeRundreise() throws {
        for _ in 0..<50 {
            let k = TresorFormat.neuerSchluessel()
            let code = TresorSchluessel.wiederherstellungscode(k)
            #expect(code.count == 54 + 10)
            #expect(code.components(separatedBy: "-").dropLast().allSatisfy { $0.count == 5 })
            #expect(gleich(try TresorSchluessel.ausCode(code), k))
        }
    }

    @Test("Code: Tippfehler-Toleranz")
    func codeToleranz() throws {
        let k = TresorVektor.schluessel
        let varianten = [
            TresorVektor.code.lowercased(),
            TresorVektor.code.replacingOccurrences(of: "-", with: " "),
            TresorVektor.code.replacingOccurrences(of: "-", with: ""),
            TresorVektor.code.replacingOccurrences(of: "0", with: "O").replacingOccurrences(of: "1", with: "I"),
            TresorVektor.code.replacingOccurrences(of: "1", with: "l").lowercased(),
            "  " + TresorVektor.code + "\n",
        ]
        for v in varianten { #expect(gleich(try TresorCode.schluessel(aus: v), k), "\(v)") }
    }

    @Test("Code: Fehler werden erkannt")
    func codeFehler() throws {
        let code = TresorVektor.code
        #expect(throws: TresorFehler.codeLaenge(53)) { try TresorCode.schluessel(aus: String(code.dropLast())) }
        #expect(throws: TresorFehler.codeZeichen("U")) { try TresorCode.schluessel(aus: "U" + code.dropFirst()) }
        // Jedes einzelne vertauschte Zeichen fällt auf (Prüfsumme, 10 Bit).
        var erkannt = 0
        var versuche = 0
        let ohne = Array(code.replacingOccurrences(of: "-", with: ""))
        for i in ohne.indices {
            var c = ohne
            c[i] = c[i] == "7" ? "8" : "7"
            versuche += 1
            if (try? TresorCode.schluessel(aus: String(c))) == nil { erkannt += 1 }
        }
        #expect(erkannt == versuche)
    }
}

@Suite("Tresor: Spiegeln und Rückmeldungen")
struct TresorSpiegelTests {
    let tmp = TempOrdner()
    var quelle: URL { tmp.unter("Quelle") }
    var tresor: URL { tmp.unter("Tresor") }
    var protokoll: URL { tmp.url.appendingPathComponent("protokoll.json") }

    func spiegel() -> TresorSpiegel { TresorSpiegel(protokollDatei: protokoll, schluessel: { nil }) }

    @Test("Ausschlüsse und Plan")
    func planRein() {
        #expect(TresorSpiegel.ausgeschlossen("Rueckmeldung/a.json"))
        #expect(TresorSpiegel.ausgeschlossen("Eingang/.a.json"))
        #expect(TresorSpiegel.ausgeschlossen("Eingang/a.json.tmp"))
        #expect(!TresorSpiegel.ausgeschlossen("Eingang/a.json"))
        #expect(!TresorSpiegel.ausgeschlossen("Geraet/Rueckmeldung.json"))
        let s1 = TresorDateiStand(datum: 100, groesse: 10)
        let s2 = TresorDateiStand(datum: 200, groesse: 10)
        let plan = TresorSpiegel.plan(aktuell: ["a": s1, "b": s2, "c": s1, "d": s1],
                                      protokoll: ["a": s1, "b": s1, "d": s1, "x": s1],
                                      imTresor: { $0 != "d" })
        #expect(plan.schreiben == ["b", "c", "d"])
        #expect(plan.loeschen == ["x"])
    }

    @Test("Spiegeln: alles, dann nur Geändertes, Gelöschtes verschwindet")
    func spiegeln() async throws {
        let k = TresorFormat.neuerSchluessel()
        try schreibe(#"{"id":"a"}"#, quelle.appendingPathComponent("Eingang/a.json"))
        try schreibe("foto", quelle.appendingPathComponent("Eingang/a.jpg"))
        try schreibe(#"{"stand":1}"#, quelle.appendingPathComponent("Stand/stand.json"))
        try schreibe("{}", quelle.appendingPathComponent("Rueckmeldung/r.json"))
        try schreibe("x", quelle.appendingPathComponent("Eingang/b.json.tmp"))
        try schreibe("x", quelle.appendingPathComponent(".versteckt"))
        let s = spiegel()

        let b1 = await s.spiegeln(quelle: quelle, tresor: tresor, schluessel: k)
        #expect(b1.ok, "\(b1.fehler)")
        #expect(b1.geschrieben == 3)
        #expect(Set(TresorNeuerSchluessel.tresorDateien(tresor)) == ["Eingang/a.json", "Eingang/a.jpg", "Stand/stand.json"])
        let info = try TresorInfo.lesen(Data(contentsOf: tresor.appendingPathComponent("tresor.json")))
        #expect(info.pruefwert == TresorFormat.pruefwert(k) && info.format == "SCOTTY1" && info.vertrag == 1)
        let chiffre = try Data(contentsOf: tresor.appendingPathComponent("Stand/stand.json.tresor"))
        #expect(try TresorFormat.entschluesseln(chiffre, pfad: "Stand/stand.json", schluessel: k) == Data(#"{"stand":1}"#.utf8))
        #expect(await s.zuletztGespiegelt != nil)

        let b2 = await s.spiegeln(quelle: quelle, tresor: tresor, schluessel: k)
        #expect(b2.geschrieben == 0 && b2.geloescht == 0 && b2.unveraendert == 3)

        // Ändern (auch Größe, damit es unabhängig von der Zeitauflösung erkannt wird) und Löschen.
        try schreibe(#"{"stand":22}"#, quelle.appendingPathComponent("Stand/stand.json"))
        try FileManager.default.removeItem(at: quelle.appendingPathComponent("Eingang/a.jpg"))
        let b3 = await s.spiegeln(quelle: quelle, tresor: tresor, schluessel: k)
        #expect(b3.geschrieben == 1 && b3.geloescht == 1)
        #expect(!FileManager.default.fileExists(atPath: tresor.appendingPathComponent("Eingang/a.jpg.tresor").path))
        let neu = try Data(contentsOf: tresor.appendingPathComponent("Stand/stand.json.tresor"))
        #expect(try TresorFormat.entschluesseln(neu, pfad: "Stand/stand.json", schluessel: k) == Data(#"{"stand":22}"#.utf8))

        // Im Tresor verschwundene Datei wird erneut geschrieben; das Protokoll übersteht einen Neustart.
        try FileManager.default.removeItem(at: tresor.appendingPathComponent("Eingang/a.json.tresor"))
        let b4 = await spiegel().spiegeln(quelle: quelle, tresor: tresor, schluessel: k)
        #expect(b4.geschrieben == 1 && b4.unveraendert == 1)
    }

    @Test("Ordner eines anderen Schlüssels wird nicht angefasst")
    func andererSchluessel() async throws {
        try schreibe("{}", quelle.appendingPathComponent("Eingang/a.json"))
        let s = spiegel()
        _ = await s.spiegeln(quelle: quelle, tresor: tresor, schluessel: TresorFormat.neuerSchluessel())
        let vorher = try Data(contentsOf: tresor.appendingPathComponent("Eingang/a.json.tresor"))
        try schreibe(#"{"neu":1}"#, quelle.appendingPathComponent("Eingang/a.json"))
        let b = await s.spiegeln(quelle: quelle, tresor: tresor, schluessel: TresorFormat.neuerSchluessel())
        #expect(!b.ok && b.geschrieben == 0)
        #expect(try Data(contentsOf: tresor.appendingPathComponent("Eingang/a.json.tresor")) == vorher)
    }

    @Test("Rückmeldungen einlesen: neu, unverändert, geändert, ungültig")
    func rueckmeldungen() async throws {
        let k = TresorFormat.neuerSchluessel()
        let ziel = tmp.unter("Ziel/Rueckmeldung")
        let r = Rueckmeldung(erzeugt: Date(timeIntervalSince1970: 1_790_000_000), quelle: "Claude",
                             eintraege: [RueckmeldungEintrag(eintragId: "abc", ergebnis: "Müsli 400 kcal")],
                             scottyNotiz: "Gut gemacht.", datum: "2026-11-26")
        let klar = try JSONFormat.kodierer(.geraet).encode(r)
        func ablegen(_ daten: Data, _ name: String) throws {
            let url = tresor.appendingPathComponent("Rueckmeldung/\(name).tresor")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try TresorFormat.verschluesseln(daten, pfad: "Rueckmeldung/\(name)", schluessel: k).write(to: url)
        }
        try ablegen(klar, "2026-11-26.json")
        let s = spiegel()

        #expect(await s.rueckmeldungenEinlesen(tresor: tresor, ziel: ziel, schluessel: k) == ["2026-11-26.json"])
        #expect(try Data(contentsOf: ziel.appendingPathComponent("2026-11-26.json")) == klar)
        #expect(await s.rueckmeldungenEinlesen(tresor: tresor, ziel: ziel, schluessel: k) == [])

        var r2 = r
        r2.scottyNotiz = "Noch besser."
        try ablegen(try JSONFormat.kodierer(.geraet).encode(r2), "2026-11-26.json")
        try ablegen(Data("kein json".utf8), "kaputt.json")
        // Unter falschem Namen abgelegt (Pfad vertauscht) → wird abgelehnt.
        try TresorFormat.verschluesseln(klar, pfad: "Rueckmeldung/anders.json", schluessel: k)
            .write(to: tresor.appendingPathComponent("Rueckmeldung/vertauscht.json.tresor"))
        #expect(await s.rueckmeldungenEinlesen(tresor: tresor, ziel: ziel, schluessel: k) == ["2026-11-26.json"])
        let fehler = await s.letzteEinleseFehler
        #expect(fehler.count == 2)
        #expect(fehler.contains { $0.hasPrefix("kaputt.json") } && fehler.contains { $0.hasPrefix("vertauscht.json") })
        #expect(!FileManager.default.fileExists(atPath: ziel.appendingPathComponent("kaputt.json").path))
        let gelesen = try JSONFormat.dekodierer(.geraet).decode(Rueckmeldung.self, from: Data(contentsOf: ziel.appendingPathComponent("2026-11-26.json")))
        #expect(gelesen.scottyNotiz == "Noch besser.")
    }

    @Test("Neuer Schlüssel: alles neu verschlüsselt, alter Schlüssel wertlos")
    func neuerSchluessel() async throws {
        let alt = TresorFormat.neuerSchluessel()
        let neu = TresorFormat.neuerSchluessel()
        try schreibe(#"{"a":1}"#, quelle.appendingPathComponent("Eingang/a.json"))
        try schreibe(#"{"s":1}"#, quelle.appendingPathComponent("Stand/stand.json"))
        _ = await spiegel().spiegeln(quelle: quelle, tresor: tresor, schluessel: alt)
        try TresorFormat.verschluesseln(Data("{}".utf8), pfad: "Rueckmeldung/r.json", schluessel: alt)
            .write(to: tresor.appendingPathComponent("Rueckmeldung/r.json.tresor").ordnerAngelegt())
        try Data("Müll".utf8).write(to: tresor.appendingPathComponent("Eingang/muell.json.tresor"))

        let b = try TresorNeuerSchluessel.umschluesseln(ordner: tresor, alt: alt, neu: neu)
        #expect(b.neu == 3)
        #expect(b.uebersprungen == ["Eingang/muell.json"])
        for pfad in ["Eingang/a.json", "Stand/stand.json", "Rueckmeldung/r.json"] {
            let d = try Data(contentsOf: tresor.appendingPathComponent(pfad + ".tresor"))
            #expect((try? TresorFormat.entschluesseln(d, pfad: pfad, schluessel: neu)) != nil)
            #expect(throws: TresorFehler.falscherSchluessel) { try TresorFormat.entschluesseln(d, pfad: pfad, schluessel: alt) }
        }
        let info = try TresorInfo.lesen(Data(contentsOf: tresor.appendingPathComponent("tresor.json")))
        #expect(info.pruefwert == TresorFormat.pruefwert(neu))
        // Keine Nebendateien übrig; erneuter Lauf (abgebrochen gedacht) ändert nichts mehr.
        #expect(TresorNeuerSchluessel.tresorDateien(tresor).count == 4)
        let b2 = try TresorNeuerSchluessel.umschluesseln(ordner: tresor, alt: alt, neu: neu)
        #expect(b2.neu == 0 && b2.uebersprungen == ["Eingang/muell.json"])
    }
}

private extension URL {
    func ordnerAngelegt() -> URL {
        try? FileManager.default.createDirectory(at: deletingLastPathComponent(), withIntermediateDirectories: true)
        return self
    }
}
