import Foundation
import Testing
@testable import Scotty

/// Gespielter Claude: feste Antwort, zählt Aufrufe, merkt sich die letzte Frage.
final class FakeClaude: ClaudeDienst, @unchecked Sendable {
    var schaetzung: ClaudeKontrolle.Schaetzung
    var urteil: ClaudeKontrolle.Urteil
    var fehler: Bool
    var zuordnung: [ClaudeKontrolle.Zuordnung] = []
    private(set) var produkte: [[ClaudeKontrolle.BekanntesProdukt]] = []
    private let sperre = NSLock()
    private(set) var aufrufe = 0
    private(set) var letzteFrage = ""
    private(set) var mitBild = false
    init(kcal: Double = 300, stufe: Int = 4, von: Double = 270, bis: Double = 330, fehler: Bool = false) {
        schaetzung = .init(beschreibung: "Zwei Scheiben Brot mit Butter",
                           posten: [.init(name: "Brot mit Butter", menge: 120, einheit: "g", kcal: kcal,
                                          eiweissG: 8, kohlenhydrateG: 50, fettG: 8)])
        urteil = .init(kcalVon: von, kcalBis: bis, stufe: stufe, grund: "Butter schwer zu sehen")
        self.fehler = fehler
    }
    /// Antwort auf „Was ist neu?“, wenn frühere Fotos mitkommen.
    var neu: ClaudeKontrolle.Neu?
    private(set) var kontexte: [ClaudeKontrolle.Kontext] = []
    func pruefen(jpeg: Data?, frage: String, produkte p: [ClaudeKontrolle.BekanntesProdukt],
                 kontext: ClaudeKontrolle.Kontext) async throws -> ClaudeKontrolle.Antwort {
        // Zwei Anfragen laufen gleichzeitig: Mitschrift unter Sperre, sonst geht eine verloren.
        sperre.withLock { aufrufe += 1; letzteFrage = frage; mitBild = jpeg != nil; produkte.append(p); kontexte.append(kontext) }
        if fehler { throw URLError(.notConnectedToInternet) }
        return .init(schaetzung: schaetzung, urteil: urteil, modell: "claude-sonnet-5-5", zuordnung: p.isEmpty ? [] : zuordnung,
                     neu: kontext.frueher.isEmpty || kontext.rest ? nil : neu)
    }
}

@Suite("Kontrolle durch Claude: Regeln")
struct ClaudeKontrolleRegelnTests {
    static func auswertung(weg: GeraetWeg, posten: [GeraetPosten], revision: Int = 1) -> GeraetAuswertung {
        GeraetAuswertung(eintragId: "e1", revision: revision, art: .getraenk, weg: weg, posten: posten,
                         sicherheit: "mittel", beschreibung: "iPhone", modell: "test", sekunden: 1)
    }

    @Test("Ausrufezeichen nur bei Stufe 2 oder weniger und Spanne ab 200 kcal")
    func unsicher() {
        #expect(ClaudeKontrolle.istUnsicher(.init(kcalVon: 640, kcalBis: 950, stufe: 2, grund: "")))
        #expect(!ClaudeKontrolle.istUnsicher(.init(kcalVon: 640, kcalBis: 800, stufe: 2, grund: "")))
        #expect(!ClaudeKontrolle.istUnsicher(.init(kcalVon: 400, kcalBis: 900, stufe: 3, grund: "")))
        #expect(ClaudeKontrolle.istUnsicher(.init(kcalVon: 0, kcalBis: 200, stufe: 1, grund: "")))
    }

    @Test("Tatsachen nur aus Strichcode oder Etikett, nicht was das iPhone-Modell erkannt hat")
    func fakten() {
        let yfood = GeraetPosten(name: "yfood Fruity Mango", menge: 500, einheit: "ml", kcal: 500, quelle: .produktliste)
        #expect(ClaudeKontrolle.fakten(Self.auswertung(weg: .etikett, posten: [yfood])) == "yfood Fruity Mango, 500 ml, 500 kcal")
        #expect(ClaudeKontrolle.fakten(Self.auswertung(weg: .bestandteile, posten: [yfood])) == nil)
        #expect(ClaudeKontrolle.fakten(Self.auswertung(weg: .text, posten: [yfood])) == nil)
        let geschaetzt = GeraetPosten(name: "Etwas", menge: 100, kcal: 80, quelle: .schaetzung)
        #expect(ClaudeKontrolle.fakten(Self.auswertung(weg: .strichcode, posten: [geschaetzt])) == nil)
    }

    @Test("Frage: Uhrzeit, Notiz, Tatsachen; Text ohne Foto")
    func frage() {
        var k = Calendar(identifier: .gregorian); k.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let zeit = k.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 15, minute: 16))!
        let f = ClaudeKontrolle.frage(art: .essen, aufgenommen: zeit, notiz: "Hab noch ne zweite jägersoße dazu gegessen",
                                      nurText: false, fakten: nil, kalender: k)
        #expect(f.hasPrefix("Foto von 15:16 Uhr, laut App Essen. Notiz des Nutzers: „Hab noch ne zweite jägersoße dazu gegessen“."))
        let t = ClaudeKontrolle.frage(art: .essen, aufgenommen: zeit, notiz: "2 Brötchen mit Käse", nurText: true, fakten: nil, kalender: k)
        #expect(t.contains("kein Foto") && t.contains("„2 Brötchen mit Käse“"))
        let mit = ClaudeKontrolle.frage(art: .getraenk, aufgenommen: zeit, notiz: "", nurText: false, fakten: "Cola, 330 ml, 139 kcal", kalender: k)
        #expect(mit.contains("ein Getränk") && mit.contains("Keine Notiz.") && mit.contains("sicher erkannt") && mit.contains("Cola, 330 ml, 139 kcal"))
    }

    @Test("Übernehmen: Claudes Posten gelten, die des iPhones bleiben gespeichert")
    func uebernehmen() {
        let tee = GeraetPosten(name: "Mivolis Arzneitee", menge: 250, kcal: 375, quelle: .tabelle)
        let a = Self.auswertung(weg: .bestandteile, posten: [tee])
        let s = ClaudeKontrolle.Schaetzung(beschreibung: "Erkältungstee", posten: [.init(name: "Erkältungstee", menge: 300, einheit: "ml", kcal: 2)])
        let b = ClaudeKontrolle.uebernehmen(a, schaetzung: s, urteil: .init(kcalVon: 0, kcalBis: 10, stufe: 4, grund: ""),
                                            modell: "claude-sonnet-5-5", sekunden: 4)
        #expect(b.kcal == 2)
        #expect(b.posten.first?.quelle == .claude)
        #expect(b.posten.first?.istGetraenk == true)
        #expect(b.posten.first?.istUnsicher == false)
        #expect(b.claude?.iphoneKcal == 375)
        #expect(b.claude?.unsicher == false)
        #expect(b.beschreibung == "Erkältungstee")
    }

    @Test("Übernehmen: Stimmt Claude dem Strichcode zu, bleiben die Posten des iPhones mit ihrer Quelle")
    func gleichBleibtIphone() {
        let cola = GeraetPosten(name: "Coca-Cola", menge: 330, einheit: "ml", kcal: 139, koffeinMg: 33, istGetraenk: true, quelle: .strichcode)
        let a = Self.auswertung(weg: .strichcode, posten: [cola])
        let s = ClaudeKontrolle.Schaetzung(beschreibung: "Cola-Dose", posten: [.init(name: "Coca-Cola Dose", menge: 330, einheit: "ml", kcal: 139)])
        let b = ClaudeKontrolle.uebernehmen(a, schaetzung: s, urteil: .init(kcalVon: 135, kcalBis: 142, stufe: 5, grund: ""),
                                            modell: "m", sekunden: 1)
        #expect(b.posten.first?.quelle == .strichcode)
        #expect(b.posten.first?.koffeinMg == 33)
        #expect(b.claude != nil)
        #expect(b.sicherheit == "hoch")
    }

    static func zeit(_ minuten: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + minuten * 60) }

    @Test("Gedächtnis: nur Strichcode und Etikett, Posten des iPhones, jüngster Stand je Name, ohne Menge nichts")
    func gedaechtnis() {
        let yfoodAlt = GeraetPosten(name: "yfood Cold Brew Coffee", menge: 500, einheit: "ml", kcal: 480, quelle: .produktliste)
        let yfood = GeraetPosten(name: "YFood Cold Brew Coffee", menge: 500, einheit: "ml", kcal: 500, eiweissG: 34, quelle: .etikett)
        let cola = GeraetPosten(name: "Coca-Cola", menge: 330, einheit: "ml", kcal: 139, quelle: .strichcode)
        let ohneMenge = GeraetPosten(name: "Ayran", menge: nil, einheit: "ml", kcal: 95, quelle: .strichcode)
        let erkannt = GeraetPosten(name: "Burger", menge: 200, kcal: 500, quelle: .tabelle)
        // Claude hat das Cola-Foto übernommen: ins Gedächtnis kommen trotzdem die Posten des iPhones.
        var colaMitClaude = Self.auswertung(weg: .strichcode, posten: [cola])
        colaMitClaude = ClaudeKontrolle.uebernehmen(colaMitClaude, schaetzung: .init(beschreibung: "Cola", posten: [
            .init(name: "Cola Dose", menge: 250, einheit: "ml", kcal: 105)]), urteil: .init(kcalVon: 100, kcalBis: 140, stufe: 3, grund: ""),
            modell: "m", sekunden: 1)
        let liste = ClaudeKontrolle.gedaechtnis([
            (Self.zeit(3), Self.auswertung(weg: .etikett, posten: [yfood])),
            (Self.zeit(1), Self.auswertung(weg: .etikett, posten: [yfoodAlt])),
            (Self.zeit(2), colaMitClaude),
            (Self.zeit(4), Self.auswertung(weg: .strichcode, posten: [ohneMenge])),
            (Self.zeit(5), Self.auswertung(weg: .bestandteile, posten: [erkannt])),
        ])
        #expect(liste.map(\.name) == ["Coca-Cola", "YFood Cold Brew Coffee"])
        #expect(liste.first?.menge == 330 && liste.first?.kcal == 139)
        #expect(liste.last?.kcalJe100 == 100 && liste.last?.eiweissG == 34)
        let viele = (0..<50).map { i in
            (Self.zeit(Double(i)), Self.auswertung(weg: .strichcode, posten: [GeraetPosten(name: "Produkt \(i)", menge: 100, kcal: 50, quelle: .strichcode)]))
        }
        let gekappt = ClaudeKontrolle.gedaechtnis(viele)
        #expect(gekappt.count == ClaudeKontrolle.gedaechtnisGroesse)
        #expect(gekappt.last?.name == "Produkt 49")
    }

    @Test("F35: Unplausibles Koffein eines früheren Strichcode-Postens geht nicht ins Gedächtnis (2.12.: wieder 500 mg)")
    func gedaechtnisKoffein() {
        let falsch = GeraetPosten(name: "yfood Cold Brew Coffee", menge: 500, einheit: "ml", kcal: 500, koffeinMg: 500,
                                  quelle: .strichcode)
        let energy = GeraetPosten(name: "Energy", menge: 500, einheit: "ml", kcal: 230, koffeinMg: 160, quelle: .strichcode)
        let liste = ClaudeKontrolle.gedaechtnis([(Self.zeit(1), Self.auswertung(weg: .strichcode, posten: [falsch])),
                                                 (Self.zeit(2), Self.auswertung(weg: .strichcode, posten: [energy]))])
        #expect(liste.map(\.koffeinMg) == [0, 160])
        // Claude ordnet ein neues Foto ohne Strichcode dem bekannten Produkt zu: kein falsches Koffein mehr.
        let s = ClaudeKontrolle.Schaetzung(beschreibung: "Flasche", posten: [.init(name: "Cold Brew", menge: 500, einheit: "ml", kcal: 480)])
        let b = ClaudeKontrolle.anwenden(s, zuordnung: [.init(posten: 0, produkt: 1, menge: 500)], produkte: liste)
        #expect(b.schaetzung.posten[0].koffeinMg == 0 && b.schaetzung.posten[0].kcal == 500)
    }

    @Test("Zuordnung: Frage nennt Packung und kcal je 100; die App rechnet, Unsinn bleibt unbeachtet")
    func zuordnung() {
        let yfood = ClaudeKontrolle.BekanntesProdukt(name: "yfood Cold Brew Coffee", menge: 500, einheit: "ml", kcal: 500,
                                                     eiweissG: 34, koffeinMg: 80)
        let f = ClaudeKontrolle.zuordnungFrage([yfood])
        #expect(f.contains("1) yfood Cold Brew Coffee: 500 ml je Packung, 100 kcal je 100 ml"))
        let s = ClaudeKontrolle.Schaetzung(beschreibung: "Dose This is Food", posten: [
            .init(name: "This is Food Cold Brew", menge: 330, einheit: "ml", kcal: 250),
            .init(name: "Banane", menge: 120, einheit: "g", kcal: 105)])
        let (b, ersetzt) = ClaudeKontrolle.anwenden(s, zuordnung: [
            .init(posten: 0, produkt: 1, menge: 250), .init(posten: 0, produkt: 1, menge: 500),
            .init(posten: 1, produkt: 2, menge: 100), .init(posten: 5, produkt: 1, menge: 100),
            .init(posten: 1, produkt: 1, menge: 0)], produkte: [yfood])
        #expect(ersetzt == [0: "yfood Cold Brew Coffee"])
        #expect(b.posten[0].name == "yfood Cold Brew Coffee" && b.posten[0].menge == 250 && b.posten[0].kcal == 250)
        #expect(b.posten[0].eiweissG == 17 && b.posten[0].koffeinMg == 40)
        #expect(b.posten[1].kcal == 105)
        #expect(ClaudeKontrolle.anwenden(s, zuordnung: [.init(posten: 0, produkt: 1, menge: 500)], produkte: []).ersetzt.isEmpty)
    }

    @Test("Übernehmen mit Zuordnung: bekannte Packung zählt, ganz zugeordnet gibt es kein Ausrufezeichen")
    func uebernehmenBekannt() {
        let kaffee = GeraetPosten(name: "Kaffee schwarz", menge: 200, einheit: "ml", kcal: 2, quelle: .tabelle)
        let a = Self.auswertung(weg: .bestandteile, posten: [kaffee])
        let yfood = ClaudeKontrolle.BekanntesProdukt(name: "yfood Cold Brew Coffee", menge: 500, einheit: "ml", kcal: 500)
        let s = ClaudeKontrolle.Schaetzung(beschreibung: "Trinkmahlzeit", posten: [.init(name: "This is Food", menge: 330, einheit: "ml", kcal: 250)])
        let ganzUnsicher = ClaudeKontrolle.Urteil(kcalVon: 150, kcalBis: 500, stufe: 2, grund: "Größe unklar")
        let b = ClaudeKontrolle.uebernehmen(a, schaetzung: s, urteil: ganzUnsicher, modell: "m", sekunden: 1,
                                            zuordnung: [.init(posten: 0, produkt: 1, menge: 500)], produkte: [yfood])
        #expect(b.kcal == 500)
        #expect(b.posten.first?.istGetraenk == true && b.posten.first?.quelle == .claude)
        #expect(b.claude?.unsicher == false)
        #expect(b.claude?.bekannt == ["yfood Cold Brew Coffee"])
        #expect(b.sicherheit == "hoch")
        #expect(b.claude?.iphoneKcal == 2)
        // Ohne Zuordnung bleibt es wie bisher.
        let ohne = ClaudeKontrolle.uebernehmen(a, schaetzung: s, urteil: ganzUnsicher, modell: "m", sekunden: 1)
        #expect(ohne.kcal == 250 && ohne.claude?.unsicher == true && ohne.claude?.bekannt == nil)
    }

    @Test("Neue Auswertung des iPhones für denselben Stand: Claudes Ergebnis bleibt, nur die iPhone-Posten wechseln")
    func behalten() {
        let alt = GeraetPosten(name: "Fisch-Curry", menge: 300, kcal: 375, quelle: .tabelle)
        let a = Self.auswertung(weg: .bestandteile, posten: [alt])
        let s = ClaudeKontrolle.Schaetzung(beschreibung: "Schnitzel", posten: [.init(name: "Schnitzel", menge: 280, einheit: "g", kcal: 700)])
        let mitClaude = ClaudeKontrolle.uebernehmen(a, schaetzung: s, urteil: .init(kcalVon: 600, kcalBis: 800, stufe: 3, grund: ""),
                                                    modell: "m", sekunden: 1)
        let neuIphone = Self.auswertung(weg: .bestandteile, posten: [GeraetPosten(name: "Pilzrahmsoße", menge: 150, kcal: 119, quelle: .tabelle)])
        let b = ClaudeKontrolle.behalten(vorher: mitClaude, neu: neuIphone)
        #expect(b.kcal == 700)
        #expect(b.claude?.iphoneKcal == 119)
        // Neuer Stand (andere Revision): Claude muss neu ran.
        let neueRev = Self.auswertung(weg: .bestandteile, posten: neuIphone.posten, revision: 2)
        #expect(ClaudeKontrolle.behalten(vorher: mitClaude, neu: neueRev).claude == nil)
    }
}

@MainActor
@Suite("Kontrolle durch Claude: Ablauf")
struct ClaudeKontrolleAblaufTests {
    func kern(_ tmp: TempOrdner, claude: FakeClaude, an: Bool = true) throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.claude.\(UUID().uuidString)"))
        let e = Einstellungen(speicher: d)
        e.betriebsart = .allein
        e.erinnerungenAn = false
        e.claudePruefen = an
        e.claudeZugestimmt = an
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: e)
        k.claudeDienst = claude
        return k
    }

    @Test("Jeder Essenseintrag geht an Claude, Claudes Wert gilt, der des iPhones bleibt gemerkt")
    func gehtAnClaude() async throws {
        let tmp = TempOrdner(); let c = FakeClaude(kcal: 300)
        let k = try kern(tmp, claude: c)
        let e = try k.neuerText("2 Scheiben Brot", art: .essen)
        await k.consumerLauf()
        let a = try #require(k.gelesenAuswertung(e.id))
        #expect(c.aufrufe == 1)
        #expect(!c.mitBild)
        #expect(c.letzteFrage.contains("2 Scheiben Brot"))
        #expect(a.kcal == 300)
        #expect(a.claude?.revision == e.revision)
        #expect(a.claude?.iphonePosten.isEmpty == false)
        #expect(k.claudeUnsicherHeute.isEmpty)
        // Zweiter Durchgang: nichts Neues, kein weiterer Aufruf.
        await k.consumerLauf()
        #expect(c.aufrufe == 1)
    }

    @Test("Ganz unsicher: Ausrufezeichen, „Passt“ nimmt es weg")
    func unsicherUndPasst() async throws {
        let tmp = TempOrdner(); let c = FakeClaude(kcal: 790, stufe: 2, von: 640, bis: 950)
        let k = try kern(tmp, claude: c)
        let e = try k.neuerText("Leberwurst mit Kraut und Püree", art: .essen)
        await k.consumerLauf()
        #expect(k.claudeUnsicherHeute.map(\.eintragId) == [e.id])
        #expect(!k.unsichereTeile(e.id).isEmpty)
        k.claudePasst(e.id)
        #expect(k.claudeUnsicherHeute.isEmpty)
        #expect(k.unsichereTeile(e.id).isEmpty)
        #expect(k.gelesenAuswertung(e.id)?.kcal == 790)
    }

    @Test("Notiz dazu: neuer Stand geht wieder an Claude, mit der neuen Notiz")
    func notizNeu() async throws {
        let tmp = TempOrdner(); let c = FakeClaude(stufe: 2, von: 100, bis: 600)
        let k = try kern(tmp, claude: c)
        let e = try k.neuerText("Schnitzel mit Pommes", art: .essen)
        await k.consumerLauf()
        try k.claudeNotizErgaenzen(e.id, "nur die Hälfte gegessen")
        await k.consumerLauf()
        #expect(c.aufrufe == 2)
        #expect(c.letzteFrage.contains("Schnitzel mit Pommes. nur die Hälfte gegessen"))
        let a = try #require(k.gelesenAuswertung(e.id))
        #expect(a.claude?.revision == k.speicher.eintrag(e.id)?.revision)
    }

    @Test("Selbst bestätigte Menge geht nicht an Claude; ohne Schalter auch nichts")
    func nichtAnClaude() async throws {
        let tmp = TempOrdner(); let c = FakeClaude()
        let k = try kern(tmp, claude: c, an: false)
        _ = try k.neuerText("Apfel", art: .essen)
        await k.consumerLauf()
        #expect(c.aufrufe == 0)

        let tmp2 = TempOrdner(); let c2 = FakeClaude()
        let k2 = try kern(tmp2, claude: c2)
        k2.einstellungen.claudePruefen = false
        let e = try k2.neuerText("Brot", art: .essen)
        await k2.consumerLauf()
        var a = try #require(k2.gelesenAuswertung(e.id))
        a.posten = [GeraetPosten(name: "Brot", menge: 100, kcal: 250, quelle: .nutzer)]
        k2.mengeBestaetigen(a)
        k2.einstellungen.claudePruefen = true
        await k2.consumerLauf()
        #expect(c2.aufrufe == 0)
    }

    @Test("Claude nicht erreichbar: Wert des iPhones bleibt, Fehler steht da, kein Ausrufezeichen")
    func fehler() async throws {
        let tmp = TempOrdner(); let c = FakeClaude(fehler: true)
        let k = try kern(tmp, claude: c)
        let e = try k.neuerText("Müsli mit Milch", art: .essen)
        await k.consumerLauf()
        let a = try #require(k.gelesenAuswertung(e.id))
        #expect(a.claude == nil)
        #expect(k.claudeLetzterFehler != nil)
        #expect(k.claudeUnsicherHeute.isEmpty)
        await k.consumerLauf()
        #expect(c.aufrufe == 1)   // in dieser Sitzung nicht noch einmal
    }
}

extension ClaudeKontrolleAblaufTests {
    @Test("Gedächtnis: früher sicher erkanntes Produkt geht mit, Claude ordnet zu, die App rechnet mit der Packung")
    func gedaechtnisImAblauf() async throws {
        let tmp = TempOrdner(); let c = FakeClaude(kcal: 250)
        let k = try kern(tmp, claude: c, an: false)
        let frueher = try k.neuerText("yfood getrunken", art: .getraenk)
        await k.consumerLauf()
        let alt = try #require(k.gelesenAuswertung(frueher.id))
        // Wie ein Strichcode-Treffer (Kennung der Kette bleibt, sonst rechnet das iPhone neu).
        var strichcode = alt
        strichcode.weg = .strichcode
        strichcode.posten = [GeraetPosten(name: "yfood Cold Brew Coffee", menge: 500, einheit: "ml", kcal: 500,
                                          istGetraenk: true, quelle: .strichcode)]
        k.schreibeAuswertung(strichcode)
        k.einstellungen.claudePruefen = true
        k.einstellungen.claudeZugestimmt = true
        c.zuordnung = [.init(posten: 0, produkt: 1, menge: 500)]
        let heute = try k.neuerText("Trinkmahlzeit Kaffee", art: .getraenk)
        await k.consumerLauf()
        #expect(c.produkte.contains { $0.map(\.name) == ["yfood Cold Brew Coffee"] })
        // Der frühere Eintrag selbst bekommt sich nicht als Gedächtnis.
        #expect(c.produkte.contains { $0.isEmpty })
        let a = try #require(k.gelesenAuswertung(heute.id))
        #expect(a.kcal == 500)
        #expect(a.claude?.bekannt == ["yfood Cold Brew Coffee"])
    }
}


@Suite("Kontrolle durch Claude: Mahlzeit mit mehreren Fotos")
struct ClaudeMahlzeitRegelnTests {
    static let bifteki = ClaudeKontrolle.Schaetzung(beschreibung: "Bifteki mit Pommes und Mayo", posten: [
        .init(name: "Gegrilltes Fleisch", menge: 180, einheit: "g", kcal: 380),
        .init(name: "Pommes frites", menge: 200, einheit: "g", kcal: 420),
        .init(name: "Mayonnaise", menge: 40, einheit: "g", kcal: 280)])
    static let urteil = ClaudeKontrolle.Urteil(kcalVon: 820, kcalBis: 1300, stufe: 2, grund: "Teller angeschnitten")
    static func auswertung() -> GeraetAuswertung {
        GeraetAuswertung(eintragId: "e2", revision: 1, art: .essen, weg: .keiner,
                         posten: [GeraetPosten(name: "Bratensoße", menge: 80, einheit: "g", kcal: 32, quelle: .schaetzung)],
                         sicherheit: "mittel", beschreibung: "iPhone", modell: "test", sekunden: 1)
    }

    @Test("Schon Gezähltes fällt weg, nur das Neue zählt; teilweise weggelassen fragt nur bei Stufe 2 oder weniger")
    func teilweise() {
        let um = Date(timeIntervalSince1970: 1_000)
        let b = ClaudeKontrolle.uebernehmen(Self.auswertung(), schaetzung: Self.bifteki, urteil: Self.urteil,
                                            modell: "m", sekunden: 1, neu: .init(schonGezaehlt: [0, 1], stufe: 4), schonAuf: um)
        #expect(b.posten.map(\.name) == ["Mayonnaise"])
        #expect(b.kcal == 280)
        // Das Urteil (Stufe 2, Spanne 480) galt dem ganzen Teller: kein Ausrufezeichen, weil das Weglassen sicher war.
        #expect(b.claude?.unsicher == false)
        #expect(b.claude?.weggelassen?.map(\.name) == ["Gegrilltes Fleisch", "Pommes frites"])
        #expect(b.claude?.neuStufe == 4)
        let c = ClaudeKontrolle.uebernehmen(Self.auswertung(), schaetzung: Self.bifteki, urteil: Self.urteil,
                                            modell: "m", sekunden: 1, neu: .init(schonGezaehlt: [0, 1], stufe: 2))
        #expect(c.claude?.unsicher == true)
    }

    @Test("Alles schon gezählt: immer Ausrufezeichen mit Frage; „Neu dazu“ holt es zurück; Wasser fragt nicht")
    func allesWeg() {
        let um = Date(timeIntervalSince1970: 1_000)
        let maki = ClaudeKontrolle.Schaetzung(beschreibung: "Ein Lachs-Maki", posten: [
            .init(name: "Lachs-Maki", menge: 25, einheit: "g", kcal: 40)])
        let sicher = ClaudeKontrolle.Urteil(kcalVon: 35, kcalBis: 45, stufe: 5, grund: "")
        let b = ClaudeKontrolle.uebernehmen(Self.auswertung(), schaetzung: maki, urteil: sicher, modell: "m", sekunden: 1,
                                            neu: .init(schonGezaehlt: [0], stufe: 5), schonAuf: um)
        #expect(b.posten.isEmpty)
        #expect(b.claude?.unsicher == true)
        #expect(b.claude?.grund.contains("Gleicher Teller oder neu") == true)
        let neu = ClaudeKontrolle.dochNeu(b)
        #expect(neu.kcal == 40)
        #expect(neu.claude?.weggelassen == nil)
        #expect(neu.claude?.geprueft == true)
        let wasser = ClaudeKontrolle.Schaetzung(beschreibung: "Wasser", posten: [
            .init(name: "Wasser", menge: 300, einheit: "ml", kcal: 0)])
        let w = ClaudeKontrolle.uebernehmen(Self.auswertung(), schaetzung: wasser, urteil: sicher, modell: "m", sekunden: 1,
                                            neu: .init(schonGezaehlt: [0], stufe: 4))
        #expect(w.claude?.unsicher == false)
    }

    @Test("Teilweise gestrichen mehr als 5 min nach dem vorigen Foto: Ausrufezeichen (vielleicht Nachschlag), knapp danach nicht")
    func nachschlag() {
        let teller = Date(timeIntervalSince1970: 10_000)
        let zweite = ClaudeKontrolle.Schaetzung(beschreibung: "Mayo und Ketchup", posten: [
            .init(name: "Ketchup", menge: 25, einheit: "g", kcal: 27), .init(name: "Mayonnaise", menge: 15, einheit: "g", kcal: 108)])
        let sicher = ClaudeKontrolle.Urteil(kcalVon: 60, kcalBis: 220, stufe: 2, grund: "")
        let spaet = ClaudeKontrolle.uebernehmen(Self.auswertung(), schaetzung: zweite, urteil: sicher, modell: "m", sekunden: 1,
                                                neu: .init(schonGezaehlt: [1], stufe: 4), schonAuf: teller,
                                                aufgenommen: teller.addingTimeInterval(8 * 60))
        #expect(spaet.kcal == 27)
        #expect(spaet.claude?.unsicher == true)
        #expect(spaet.claude?.grund.contains("Nachschlag") == true)
        #expect(ClaudeKontrolle.dochNeu(spaet).kcal == 135)
        let nah = ClaudeKontrolle.uebernehmen(Self.auswertung(), schaetzung: Self.bifteki, urteil: Self.urteil, modell: "m",
                                              sekunden: 1, neu: .init(schonGezaehlt: [0, 1], stufe: 4), schonAuf: teller,
                                              aufgenommen: teller.addingTimeInterval(3 * 60))
        #expect(nah.claude?.unsicher == false)
        #expect(ClaudeKontrolle.restName("Mayonnaise (Rest)") == "Mayonnaise")
    }

    @Test("Rest-Foto: was übrig ist, zählt negativ und heißt „Rest: …“")
    func rest() {
        let rest = ClaudeKontrolle.Schaetzung(beschreibung: "Mayo-Rest", posten: [
            .init(name: "Mayonnaise", menge: 20, einheit: "g", kcal: 140, fettG: 15)])
        let sicher = ClaudeKontrolle.Urteil(kcalVon: 100, kcalBis: 180, stufe: 4, grund: "")
        let b = ClaudeKontrolle.uebernehmen(Self.auswertung(), schaetzung: rest, urteil: sicher, modell: "m", sekunden: 1,
                                            rest: true)
        #expect(b.posten.map(\.name) == ["Rest: Mayonnaise"])
        #expect(b.kcal == -140)
        #expect(b.posten.first?.fettG == -15)
        #expect(b.posten.first?.menge == -20)
    }

    @Test("Ohne Rest-Satz in der Anweisung; die Fragen nennen Uhrzeit, Notiz und Gezähltes")
    func texte() {
        #expect(!ClaudeKontrolle.anweisung.contains("nur ein Rest"))
        var k = Calendar(identifier: .gregorian); k.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let d = Date(timeIntervalSince1970: 1_764_436_934)   // 29.11.2026 … Berliner Zeit
        let f = ClaudeKontrolle.FruehereFoto(aufgenommen: d, notiz: "Bifteki", jpeg: Data(), gezaehlt: ["Pommes 220 g, 500 kcal"])
        let t = ClaudeKontrolle.fruehererText(f, kalender: k)
        #expect(t.contains("Notiz: „Bifteki“"))
        #expect(t.contains("Gezählt: Pommes 220 g, 500 kcal."))
        #expect(ClaudeKontrolle.restFrage(aufgenommen: d, notiz: "", kalender: k).contains("Rest"))
    }
}

extension ClaudeKontrolleAblaufTests {
    @Test("Zweites Essensfoto der Mahlzeit: frühere Fotos gehen mit, erst wenn sie fertig sind; Rest-Foto mit der Mahlzeit")
    func mahlzeitImAblauf() async throws {
        let tmp = TempOrdner(); let c = FakeClaude(kcal: 300)
        c.neu = .init(schonGezaehlt: [0], stufe: 5)
        let k = try kern(tmp, claude: c)
        let jetzt = Zeitgeber.jetzt
        let erstes = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.essen), zeitpunkt: jetzt.addingTimeInterval(-300), artErsatz: .essen)
        let zweites = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.essen), zeitpunkt: jetzt.addingTimeInterval(-120), artErsatz: .essen)
        #expect(k.claudeFrueher(zweites).map(\.id) == [erstes.id])
        // Solange das erste Foto noch an Claude muss, wartet das zweite.
        for _ in 0..<4 { await k.consumerLauf() }
        let a1 = try #require(k.gelesenAuswertung(erstes.id))
        let a2 = try #require(k.gelesenAuswertung(zweites.id))
        #expect(a1.claude != nil && a2.claude != nil)
        #expect(c.kontexte.contains { $0.frueher.count == 1 && !$0.rest })
        // Gespielter Claude sagt: alles schon gezählt → nichts zählt, Ausrufezeichen.
        #expect(a2.posten.isEmpty)
        #expect(k.claudeUnsicherHeute.map(\.eintragId).contains(zweites.id))
        k.claudeDochNeu(zweites.id)
        #expect(k.gelesenAuswertung(zweites.id)?.kcal == 300)

        // Rest: vormerken, nächstes Foto gehört zur Mahlzeit, Claude bekommt die Mahlzeit dazu.
        k.restVormerken(mahlzeit: [zweites.id, erstes.id], jetzt: jetzt)
        #expect(k.restFuer(jetzt: jetzt)?.id == erstes.id)
        let rest = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.essen), zeitpunkt: jetzt, artErsatz: .essen)
        #expect(k.speicher.eintrag(rest.id)?.restZu == erstes.id)
        #expect(k.restFuer(jetzt: jetzt) == nil)
        for _ in 0..<3 { await k.consumerLauf() }
        #expect(c.kontexte.contains { $0.rest && $0.frueher.count == 2 })
        #expect((k.gelesenAuswertung(rest.id)?.kcal ?? 0) < 0)
        #expect(k.mahlzeitMitResten(erstes).map(\.id).contains(rest.id))
    }
}

/// Die Kennung für Claude kommt aus der Build-Konfiguration (`SCOTTY_CLAUDE_CLIENT_ID` → Info.plist), nicht aus dem
/// Code. Ohne Kennung ist Claude aus und die App sagt das.
@MainActor
@Suite("Kontrolle durch Claude: Zugang und Kennung")
struct ClaudeZugangTests {
    let schluessel = ClaudeKontrolle.kennungSchluessel

    @Test("Kennung aus der Info.plist: fehlend, leer oder nicht ersetzt zählt nicht")
    func kennung() {
        #expect(ClaudeKontrolle.kennung(aus: nil) == nil)
        #expect(ClaudeKontrolle.kennung(aus: [:]) == nil)
        #expect(ClaudeKontrolle.kennung(aus: [schluessel: ""]) == nil)
        #expect(ClaudeKontrolle.kennung(aus: [schluessel: "   \n"]) == nil)
        #expect(ClaudeKontrolle.kennung(aus: [schluessel: "$(SCOTTY_CLAUDE_CLIENT_ID)"]) == nil)
        #expect(ClaudeKontrolle.kennung(aus: [schluessel: 42]) == nil)
        #expect(ClaudeKontrolle.kennung(aus: [schluessel: " clid_test "]) == "clid_test")
    }

    @Test("Zugang: Demo „ohne Kennung“, dann Simulator, dann Kennung")
    func zugang() {
        let mit: [String: Any] = [schluessel: "clid_test"]
        #expect(ClaudeKontrolle.zugang(info: mit, simulator: false, demoZiel: nil) == .bereit(kennung: "clid_test"))
        #expect(ClaudeKontrolle.zugang(info: [:], simulator: false, demoZiel: nil) == .ohneKennung)
        #expect(ClaudeKontrolle.zugang(info: mit, simulator: true, demoZiel: nil) == .nurAmGeraet)
        #expect(ClaudeKontrolle.zugang(info: [:], simulator: true, demoZiel: nil) == .nurAmGeraet)
        #expect(ClaudeKontrolle.zugang(info: mit, simulator: true, demoZiel: "daten-ohne-kennung") == .ohneKennung)
        #expect(ClaudeKontrolle.zugang(info: mit, simulator: false, demoZiel: "daten") == .bereit(kennung: "clid_test"))
        // Die Tests laufen im Simulator: dort geht Claude nie, egal ob der Build eine Kennung hat.
        #expect(ClaudeKontrolle.zugang == .nurAmGeraet)
    }

    @Test("Ohne Kennung: Anfrage scheitert mit Fehler, Hinweise sagen es ehrlich; mit Kennung kein Hinweis")
    func hinweise() throws {
        #expect(throws: ClaudeKontrolle.KeineKennung()) { try ClaudeKontrolle.kennungFuerAnfrage(.ohneKennung) }
        #expect(throws: ClaudeKontrolle.KeineKennung()) { try ClaudeKontrolle.kennungFuerAnfrage(.nurAmGeraet) }
        #expect(try ClaudeKontrolle.kennungFuerAnfrage(.bereit(kennung: "clid_test")) == "clid_test")
        let bereit = ClaudeZugang.bereit(kennung: "clid_test")
        #expect(bereit.hinweisDaten == nil && bereit.hinweisPlan == nil)
        #expect(ClaudeZugang.nurAmGeraet.hinweisDaten == "Geht nur auf einem echten iPhone.")
        let ohne = try #require(ClaudeZugang.ohneKennung.hinweisDaten)
        #expect(ohne.contains("nicht eingerichtet") && ohne.contains("Kennung"))
        #expect(try #require(ClaudeZugang.ohneKennung.hinweisPlan).contains("Grundplan nach festen Regeln"))
    }

    @Test("Die gebaute App trägt den Schlüssel in der Info.plist, ersetzt aus der Build-Konfiguration")
    func infoPlist() throws {
        // Ohne lokal.xcconfig ist der Wert leer (Basis.xcconfig), mit eigener Kennung `clid_…`; nie `$(…)`.
        let wert = try #require(Bundle.main.infoDictionary?[schluessel] as? String)
        #expect(!wert.contains("$("))
        #expect(wert.isEmpty || wert.hasPrefix("clid_"))
        // Im Code steht keine Kennung mehr.
        let quelle = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../Kern/Ernaehrung/ClaudeKontrolle.swift"), encoding: .utf8)
        #expect(quelle.range(of: #""clid_[A-Za-z0-9]{8,}""#, options: .regularExpression) == nil)
    }

    @Test("Ohne Claude-Dienst nennt die App den Grund unter Daten und KI und beim Trainingsplan; mit Dienst nicht")
    func hinweisImKern() throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.claude.zugang.\(UUID().uuidString)"))
        let e = Einstellungen(speicher: d)
        e.erinnerungenAn = false
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: e)
        #expect(k.claudeDienst == nil && k.claudePlaner == nil)
        #expect(k.claudeHinweis == "Geht nur auf einem echten iPhone.")
        #expect(k.claudePlanHinweis == ClaudeZugang.nurAmGeraet.hinweisPlan)
        k.claudeDienst = FakeClaude()
        #expect(k.claudeHinweis == nil)
        #expect(!k.claudeAktiv)   // ohne Schalter und Einwilligung bleibt Claude trotzdem aus
    }
}
