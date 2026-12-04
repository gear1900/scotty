import CryptoKit
import Foundation
import Testing
@testable import TresorKern

/// Testvektor, erzeugt mit dem Swift-Code der App (app/Kern/Tresor/TresorFormat.swift).
/// Derselbe Vektor steht in app/Tests/TresorTests.swift.
enum Testvektor {
    static let schluessel = SymmetricKey(data: Data((0..<32).map { UInt8($0) }))
    static let pfad = "Rueckmeldung/beispiel.json"
    static let klartext = #"{"hallo":"tresor"}"#
    static let datei = "U0NPVFRZMaCDqdNgDGLK0Qjjyt7vQs+osobkq4Mfbk//Nqnbmzj6My9XZkV40XRQTxp/oNw="
    static let code = "000G4-0R40M-30E20-9185G-R38E1-W8124-GK2GA-HC5RR-34D1P-70X3R-FGCC"
    static let pruefwert = "af3ce72d"
}

func tempOrdner() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("scotty-tresor-test-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

@Suite("Tresor-Format (Mac)")
struct TresorKernTests {
    @Test("Liest eine von der App erzeugte Datei")
    func appDateiLesen() throws {
        let datei = try #require(Data(base64Encoded: Testvektor.datei))
        let klar = try TresorFormat.entschluesseln(datei, pfad: Testvektor.pfad, schluessel: Testvektor.schluessel)
        #expect(String(decoding: klar, as: UTF8.self) == Testvektor.klartext)
        #expect(throws: TresorFehler.falscherSchluessel) {
            try TresorFormat.entschluesseln(datei, pfad: "Rueckmeldung/anders.json", schluessel: Testvektor.schluessel)
        }
    }

    @Test("Code und Prüfwert wie in der App")
    func codeUndPruefwert() throws {
        #expect(TresorCode.code(Testvektor.schluessel) == Testvektor.code)
        #expect(TresorFormat.pruefwert(Testvektor.schluessel) == Testvektor.pruefwert)
        let k = try TresorCode.schluessel(aus: "  " + Testvektor.code.lowercased().replacingOccurrences(of: "0", with: "o") + " ")
        #expect(TresorFormat.bytes(k) == TresorFormat.bytes(Testvektor.schluessel))
        #expect(throws: TresorFehler.codePruefsumme) {
            try TresorCode.schluessel(aus: Testvektor.code.replacingOccurrences(of: "W8124", with: "W8125"))
        }
    }

    @Test("Werkzeug nutzt dieselbe Format-Datei wie die App")
    func gleicheDatei() throws {
        let hier = URL(fileURLWithPath: #filePath)
        let paket = hier.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let werkzeug = paket.appendingPathComponent("Sources/TresorKern/TresorFormat.swift")
        let app = paket.appendingPathComponent("../../app/Kern/Tresor/TresorFormat.swift")
        #expect(try Data(contentsOf: werkzeug) == Data(contentsOf: app))
    }

    @Test("Schreiben nur unter Rueckmeldung, Lesen nach Schreiben, Liste")
    func schreibenLesen() throws {
        let ordner = tempOrdner()
        defer { try? FileManager.default.removeItem(at: ordner) }
        let k = TresorFormat.neuerSchluessel()
        try TresorInfo(pruefwert: TresorFormat.pruefwert(k)).json()
            .write(to: ordner.appendingPathComponent(TresorFormat.infoDatei))
        let t = MacTresor(ordner: ordner)
        try t.pruefen(k)
        #expect(throws: MacFehler.self) { try t.pruefen(TresorFormat.neuerSchluessel()) }
        #expect(throws: MacFehler.nurRueckmeldung("Stand/stand.json")) {
            try t.schreiben(Data("{}".utf8), pfad: "Stand/stand.json", schluessel: k)
        }
        #expect(throws: TresorFehler.self) { try MacTresor.schreibPfad("Rueckmeldung/../Stand/x.json") }
        #expect(throws: MacFehler.keinJSON("Rueckmeldung/a.json")) {
            try t.schreiben(Data("kein json".utf8), pfad: "Rueckmeldung/a.json", schluessel: k)
        }
        try t.schreiben(Data(#"{"a":1}"#.utf8), pfad: "Rueckmeldung/a.json", schluessel: k)
        // Was die App schreibt, kann der Mac lesen (gleiches Format).
        try TresorFormat.verschluesseln(Data("x".utf8), pfad: "Eingang/b.json", schluessel: k)
            .write(to: ordner.appendingPathComponent("Eingang/b.json.tresor").creatingOrdner())
        #expect(t.liste().map(\.pfad) == ["Eingang/b.json", "Rueckmeldung/a.json"])
        #expect(try t.lesen("Rueckmeldung/a.json", schluessel: k) == Data(#"{"a":1}"#.utf8))
        #expect(try t.lesen("Eingang/b.json", schluessel: k) == Data("x".utf8))
        // Auf der Platte liegt kein Klartext.
        let roh = try Data(contentsOf: ordner.appendingPathComponent("Rueckmeldung/a.json.tresor"))
        #expect(roh.prefix(7) == Data("SCOTTY1".utf8))
        #expect(roh.range(of: Data(#""a""#.utf8)) == nil)
    }
}

private extension URL {
    func creatingOrdner() -> URL {
        try? FileManager.default.createDirectory(at: deletingLastPathComponent(), withIntermediateDirectories: true)
        return self
    }
}
