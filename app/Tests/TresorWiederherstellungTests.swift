import CryptoKit
import Foundation
import Testing
@testable import Scotty

private func tempOrdner(_ name: String) -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("tw-\(name)-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private func schreibe(_ text: String, _ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

private func eintragJSON(_ id: String, revision: Int, foto: String?, notiz: String = "") -> String {
    let f = foto.map { "\"\($0)\"" } ?? "null"
    return #"{"id":"\#(id)","revision":\#(revision),"foto":\#(f),"notiz":"\#(notiz)","vertrag":1}"#
}

private func json(_ url: URL) throws -> Any { try JSONSerialization.jsonObject(with: Data(contentsOf: url)) }

@Suite("Tresor: Sicherung und Wiederherstellung")
struct TresorWiederherstellungTests {
    @Test("Sicherung: Einstellungen ohne Geräte-Schlüssel, Gedächtnis-Kopien, kein Neuschreiben ohne Änderung")
    func sicherungSchreiben() throws {
        let suite = "tw.sicherung.\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        d.set("Polar Loop", forKey: "bandName")
        d.set(["a": "b"], forKey: "uebungsnamenGelernt")
        d.set("tresor", forKey: "betriebsart")
        d.set(Data([1, 2]), forKey: "tresor.bookmark")
        d.set("x", forKey: "profilSignatur")
        d.set(["id1"], forKey: "polar.ble.knownPeripheralIdentifiers")

        let docs = tempOrdner("docs"), basis = tempOrdner("basis")
        try schreibe(#"[{"uebung":"Klimmzüge"}]"#, basis.appendingPathComponent("geraete.json"))
        let fehler = TresorSicherung.schreiben(nach: docs, domaene: suite, defaults: d,
                                               geraeteDatei: basis.appendingPathComponent("geraete.json"),
                                               texteDatei: basis.appendingPathComponent("texte.json"))
        #expect(fehler.isEmpty)
        let plist = docs.appendingPathComponent(TresorSicherung.einstellungenPfad)
        let werte = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as? [String: Any])
        #expect(Set(werte.keys) == ["bandName", "uebungsnamenGelernt"])
        #expect(Dateien.existiert(docs.appendingPathComponent(TresorSicherung.geraetePfad)))
        #expect(!Dateien.existiert(docs.appendingPathComponent(TresorSicherung.textePfad)))

        let vorher = try #require(Dateien.aenderungsdatum(plist))
        Thread.sleep(forTimeInterval: 0.05)
        TresorSicherung.schreiben(nach: docs, domaene: suite, defaults: d,
                                  geraeteDatei: basis.appendingPathComponent("geraete.json"),
                                  texteDatei: basis.appendingPathComponent("texte.json"))
        #expect(Dateien.aenderungsdatum(plist) == vorher)
    }

    @Test("Rundreise: spiegeln, vorbereiten, beim Start ergänzen – Bestand bleibt")
    func rundreise() async throws {
        let k = TresorFormat.neuerSchluessel()
        // Quelle: die Ablage eines anderen iPhones (oder der Export einer anderen App).
        let quelle = tempOrdner("quelle")
        try schreibe(eintragJSON("aaa", revision: 3, foto: "aaa.jpg", notiz: "neu"), quelle.appendingPathComponent("Eingang/aaa.json"))
        try schreibe("FOTO-A", quelle.appendingPathComponent("Eingang/aaa.jpg"))
        try schreibe(eintragJSON("bbb", revision: 1, foto: nil), quelle.appendingPathComponent("Eingang/bbb.json"))
        try schreibe(eintragJSON("ccc", revision: 2, foto: "ccc.jpg"), quelle.appendingPathComponent("Eingang/ccc.json"))
        try schreibe("FOTO-C", quelle.appendingPathComponent("Eingang/ccc.jpg"))
        try schreibe(#"{"id":"aaa"}"#, quelle.appendingPathComponent("Geraet/eintraege/aaa.json"))
        try schreibe(#"{"tage":[1]}"#, quelle.appendingPathComponent("Gesundheit/band.json"))
        try schreibe(#"{"alt":true}"#, quelle.appendingPathComponent("Gesundheit/befinden.json"))
        try schreibe(#"{"kcal":1}"#, quelle.appendingPathComponent("Stand/stand.json"))
        try schreibe(#"{"profil":1}"#, quelle.appendingPathComponent("Profil/profil.json"))
        try schreibe("BILD", quelle.appendingPathComponent("Statusbilder/2026-11-25_094408.jpg"))
        try schreibe(#"[{"zeit":"2026-11-24T19:54:24Z","gewicht_kg":76.65},{"zeit":"2026-11-25T08:00:00Z","gewicht_kg":76.2}]"#,
                     quelle.appendingPathComponent("Waage/messungen.json"))
        try schreibe(#"[{"eintragId":"start-1","uebung":"Klimmzüge","merkmal":{"werte":[1]}},{"uebung":"Dips","merkmal":{"werte":[2]}}]"#,
                     quelle.appendingPathComponent(TresorSicherung.geraetePfad))
        try schreibe(#"{"gelernt":{"mat":{"Bankdrücken":1}},"zeilen":{"x":["MAT"]}}"#, quelle.appendingPathComponent(TresorSicherung.textePfad))
        let einst: [String: Any] = ["bandName": "Polar Loop", "trainingstage": [9], "betriebsart": "mac", "studio": Data([7])]
        try Dateien.schreibeAtomar(PropertyListSerialization.data(fromPropertyList: einst, format: .binary, options: 0),
                                   nach: quelle.appendingPathComponent(TresorSicherung.einstellungenPfad))

        let tresor = tempOrdner("tresor")
        let spiegel = TresorSpiegel(protokollDatei: tempOrdner("prot").appendingPathComponent("p.json"), schluessel: { k })
        let s = await spiegel.spiegeln(quelle: quelle, tresor: tresor, schluessel: k)
        #expect(s.ok)

        // Ziel: ein Scotty mit Bestand.
        let basis = tempOrdner("basis")
        let eintraege = basis.appendingPathComponent("Eintraege")
        try schreibe(eintragJSON("aaa", revision: 1, foto: "aaa.jpg", notiz: "alt"), eintraege.appendingPathComponent("aaa.json"))
        try schreibe(eintragJSON("ccc", revision: 5, foto: "ccc.jpg", notiz: "lokal neuer"), eintraege.appendingPathComponent("ccc.json"))
        try schreibe(#"{"lokal":true}"#, basis.appendingPathComponent("Ablage/Documents/Gesundheit/befinden.json"))
        try schreibe(#"[{"uebung":"Klimmzüge","merkmal":{"werte":[1]}}]"#, basis.appendingPathComponent("geraete.json"))
        try schreibe(#"[{"zeit":"2026-11-24T19:54:24Z","gewicht_kg":76.65}]"#, basis.appendingPathComponent("Waage/messungen.json"))
        let suite = "tw.rundreise.\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        d.set([2, 4, 6], forKey: "trainingstage")
        d.set("tresor", forKey: "betriebsart")

        // Falscher Schlüssel: sofort erkannt.
        #expect(throws: TresorWiederherstellung.Fehler.falscherSchluessel) {
            try TresorWiederherstellung.pruefen(ordner: tresor, schluessel: TresorFormat.neuerSchluessel())
        }
        let v = try TresorWiederherstellung.pruefen(ordner: tresor, schluessel: k)
        #expect(v.dateien == 15)

        let vb = try TresorWiederherstellung.vorbereiten(ordner: tresor, schluessel: k, basis: basis)
        #expect(vb.entschluesselt == 15 && vb.fehler.isEmpty)
        #expect(TresorWiederherstellung.istBereit(basis: basis))

        let b = try #require(TresorWiederherstellung.anwendenFallsBereit(basis: basis, domaene: suite, defaults: d))
        #expect(b.fehler.isEmpty)
        #expect(b.eintraegeNeu == 1 && b.eintraegeAktualisiert == 1)
        // aaa: höhere Revision aus dem Tresor; Foto fehlte lokal und ist jetzt da.
        let aaa = try #require(try json(eintraege.appendingPathComponent("aaa.json")) as? [String: Any])
        #expect(aaa["notiz"] as? String == "neu")
        #expect(try String(contentsOf: eintraege.appendingPathComponent("aaa.jpg"), encoding: .utf8) == "FOTO-A")
        // bbb neu, ccc lokal neuer: bleibt, sein fehlendes Foto kommt dazu.
        #expect(Dateien.existiert(eintraege.appendingPathComponent("bbb.json")))
        let ccc = try #require(try json(eintraege.appendingPathComponent("ccc.json")) as? [String: Any])
        #expect(ccc["notiz"] as? String == "lokal neuer")
        #expect(Dateien.existiert(eintraege.appendingPathComponent("ccc.jpg")))
        // Ablage: Fehlendes kommt dazu, Vorhandenes bleibt, Stand und Profil nicht.
        let docs = basis.appendingPathComponent("Ablage/Documents")
        #expect(Dateien.existiert(docs.appendingPathComponent("Geraet/eintraege/aaa.json")))
        #expect(Dateien.existiert(docs.appendingPathComponent("Gesundheit/band.json")))
        let bef = try #require(try json(docs.appendingPathComponent("Gesundheit/befinden.json")) as? [String: Any])
        #expect(bef["lokal"] as? Bool == true)
        #expect(!Dateien.existiert(docs.appendingPathComponent("Stand/stand.json")))
        #expect(!Dateien.existiert(docs.appendingPathComponent("Profil/profil.json")))
        #expect(!Dateien.existiert(docs.appendingPathComponent("Sicherung")))
        // Lokale Teile der App.
        #expect(Dateien.existiert(basis.appendingPathComponent("Statusbilder/2026-11-25_094408.jpg")))
        let waage = try #require(try json(basis.appendingPathComponent("Waage/messungen.json")) as? [[String: Any]])
        #expect(waage.compactMap { $0["zeit"] as? String } == ["2026-11-24T19:54:24Z", "2026-11-25T08:00:00Z"])
        let geraete = try #require(try json(basis.appendingPathComponent("geraete.json")) as? [[String: Any]])
        #expect(geraete.compactMap { $0["uebung"] as? String } == ["Klimmzüge", "Dips"])
        #expect(Dateien.existiert(basis.appendingPathComponent("texte.json")))
        // Einstellungen: nur fehlende, nie die Betriebsart.
        #expect(d.string(forKey: "bandName") == "Polar Loop")
        #expect(d.data(forKey: "studio") == Data([7]))
        #expect(d.array(forKey: "trainingstage") as? [Int] == [2, 4, 6])
        #expect(d.string(forKey: "betriebsart") == "tresor")
        #expect(b.einstellungenNeu == 2)
        #expect(d.string(forKey: TresorWiederherstellung.ergebnisSchluessel)?.contains("1 neue Einträge") == true)
        // Aufgeräumt und kein zweites Mal.
        #expect(!Dateien.existiert(TresorWiederherstellung.ordner(basis: basis)))
        #expect(TresorWiederherstellung.anwendenFallsBereit(basis: basis, domaene: suite, defaults: d) == nil)
    }

    @Test("Halb vorbereitet (ohne Marke): wird verworfen, nichts übernommen")
    func halbVorbereitet() throws {
        let basis = tempOrdner("halb")
        try schreibe(eintragJSON("zzz", revision: 1, foto: nil),
                     TresorWiederherstellung.ordner(basis: basis).appendingPathComponent("Eingang/zzz.json"))
        let suite = "tw.halb.\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        #expect(TresorWiederherstellung.anwendenFallsBereit(basis: basis, domaene: suite, defaults: d) == nil)
        #expect(!Dateien.existiert(TresorWiederherstellung.ordner(basis: basis)))
        #expect(!Dateien.existiert(basis.appendingPathComponent("Eintraege/zzz.json")))
    }

    @Test("Texte vereinigen: Bestand gewinnt bei gleichen Schlüsseln, Neues kommt dazu")
    func vereinigen() {
        let alt: [String: Any] = ["gelernt": ["mat": ["A": 1]], "x": 1]
        let neu: [String: Any] = ["gelernt": ["mat": ["A": 9, "B": 2], "neu": ["C": 1]], "x": 2, "y": 3]
        let e = TresorWiederherstellung.vereinige(alt, neu)
        #expect((e as NSDictionary).isEqual(to: ["gelernt": ["mat": ["A": 1, "B": 2], "neu": ["C": 1]], "x": 1, "y": 3]))
    }
}
