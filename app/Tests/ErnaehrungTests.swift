import Foundation
import Testing
@testable import Scotty

// Essens-Kette ohne Netz und ohne Sprachmodell: Tabelle, Suche, Mengenwörter, Open Food Facts (fester JSON-Text),
// Strichcode/Etikett/Bestandteile mit Fakes, Vertrag (snake_case).

/// Fester Bildleser: liefert vorgegebene Strichcodes und Textzeilen.
private struct FakeBildLeser: EssensBildLeser {
    var codes: [String] = []
    var zeilen: [String] = []
    func strichcodes(_ jpeg: Data) async -> [String] { codes }
    func text(_ jpeg: Data) async -> [String] { zeilen }
}

/// Open Food Facts ohne Netz; zählt die Abfragen.
private final class FakeOFF: OpenFoodFactsQuelle, @unchecked Sendable {
    var produkte: [String: OFFProdukt] = [:]
    var treffer: [OFFProdukt] = []
    private let sperre = NSLock()
    private var _abfragen = 0
    var abfragen: Int { sperre.withLock { _abfragen } }

    init(produkte: [String: OFFProdukt] = [:], treffer: [OFFProdukt] = []) {
        self.produkte = produkte; self.treffer = treffer
    }
    func produkt(ean: String) async throws -> OFFProdukt? { sperre.withLock { _abfragen += 1 }; return produkte[ean] }
    func suche(_ text: String) async throws -> [OFFProdukt] { sperre.withLock { _abfragen += 1 }; return treffer }
}

/// Festes „Modell“: gibt vorgegebene Bestandteile bzw. Etikettwerte zurück.
private struct FakeModell: EssensModell {
    var name = "Testmodell"
    var erkennung: ModellErkennung?
    var etikettWerte: EtikettAblesung?
    func bestandteile(jpeg: Data, notiz: String?, text: [String], art: Art) async -> ModellErkennung? { erkennung }
    func etikett(text: [String]) async -> EtikettAblesung? { etikettWerte }
}

@Suite("Essen: Nährwerttabelle und Suche")
struct ErnaehrungTabelleTests {
    let t = NaehrwertTabelle.standard

    @Test("Tabelle lädt mit mehreren hundert Einträgen, eindeutigen ids und gültigen Zutaten")
    func laedt() throws {
        #expect(t.eintraege.count >= 250)
        #expect(Set(t.eintraege.map(\.id)).count == t.eintraege.count)
        #expect(t.quelle.contains("USDA"))
        for e in t.eintraege {
            #expect(e.kcal >= 0 && e.kcal <= 900, "\(e.id)")
            #expect(!e.portionen.isEmpty, "\(e.id)")
            #expect(e.einheit == "g" || e.einheit == "ml", "\(e.id)")
            #expect(!e.quelle.isEmpty, "\(e.id)")
            for z in e.zutaten ?? [] { #expect(t.eintrag(z.id) != nil, "\(e.id) → \(z.id)") }
        }
        let gerichte = t.eintraege.filter { $0.zutaten != nil }
        #expect(gerichte.count >= 30)
    }

    @Test("Namenssuche findet Synonyme, Mehrzahl und andere Schreibweisen", arguments: [
        ("Brötchen", "broetchen"), ("Semmel", "broetchen"), ("Möhre", "karotte"), ("O-Saft", "orangensaft"),
        ("Muesli", "muesli"), ("Cola Zero", "cola_zero"), ("Cola", "cola"), ("Spaghetti Bolognese", "spaghetti_bolognese"),
        ("Bananen", "banane"), ("Eis", "eis"), ("Eier", "ei"), ("Döner", "doener"), ("Schnitzel mit Pommes", "schnitzel_pommes"),
        ("Brot mit Käse", "kaesebrot"), ("Mineralwasser", "wasser"), ("Hähnchen", "haehnchenbrust"),
    ])
    func suche(_ fall: (String, String)) throws {
        let treffer = try #require(t.besterTreffer(fall.0), "kein Treffer für \(fall.0)")
        #expect(treffer.lebensmittel.id == fall.1, "\(fall.0) → \(treffer.lebensmittel.id)")
    }

    @Test("Unsinn findet nichts")
    func unsinn() {
        #expect(t.besterTreffer("Xylophon Quantenschaum") == nil)
    }

    @Test("Hochrechnen auf Menge")
    func hochrechnen() throws {
        let w = Naehrwerte100(kcal: 100, eiweiss: 6, kohlenhydrate: 7.2, fett: 4.8)
        let x = w.fuer(menge: 500)
        #expect(x.kcal == 500)
        #expect(x.eiweiss == 30)
        #expect(x.fett == 24)
        let reis = try #require(t.eintrag("reis"))
        let p = EssensPosten.aus(lebensmittel: reis, menge: 200)
        #expect(p.kcal == (reis.kcal * 2).rounded())
        #expect(p.quelle == .tabelle)
    }

    @Test("Gericht ohne Soße wird aus den Zutaten neu gerechnet")
    func ohneSosse() throws {
        let e = try #require(t.eintrag("spaghetti_bolognese"))
        let neu = try #require(t.gericht(e, ohneKategorien: ["sosse"]))
        #expect(neu.faktorMenge < 1)
        #expect(t.gericht(e, ohneKategorien: ["suess"]) == nil)
    }
}

@Suite("Essen: Mengenwörter")
struct ErnaehrungMengenTests {
    @Test("Faktoren, Maße, Anzahl, ohne")
    func woerter() {
        #expect(MengenLeser.lies("halbe Portion").faktor == 0.5)
        #expect(MengenLeser.lies("nur die Hälfte gegessen").faktor == 0.5)
        #expect(MengenLeser.lies("doppelte Portion").faktor == 2)
        let l = MengenLeser.lies("0,5 l")
        #expect(l.menge == 500 && l.einheit == "ml")
        #expect(MengenLeser.lies("330ml").menge == 330)
        #expect(MengenLeser.lies("200 g Reis").menge == 200)
        #expect(MengenLeser.lies("200 g Reis").rest == "reis")
        let s = MengenLeser.lies("2 Scheiben Brot")
        #expect(s.anzahl == 2 && s.einheitWort == "scheiben" && s.rest == "brot")
        #expect(MengenLeser.lies("eine Flasche Wasser").anzahl == 1)
        #expect(MengenLeser.lies("ohne Soße").ohne == ["sosse"])
        let c = MengenLeser.lies("Cola Zero 0,5")
        #expect(c.nackteZahl == 0.5 && c.rest == "cola zero")
        #expect(MengenLeser.lies("Pizza").istLeer)
    }

    @Test("Menge aus Angabe und Portionen")
    func menge() {
        let brot = [Portion(wort: "1 Scheibe", menge: 45), Portion(wort: "2 Scheiben", menge: 90)]
        #expect(MengenLeser.lies("3 Scheiben").menge(portionen: brot, vorschlag: 45, istGetraenk: false) == 135)
        #expect(MengenLeser.lies("halbe Portion").menge(portionen: brot, vorschlag: 300, istGetraenk: false) == 150)
        #expect(MengenLeser.lies("0,33").menge(portionen: [], vorschlag: 250, istGetraenk: true) == 330)
        #expect(MengenLeser.lies("2").menge(portionen: [], vorschlag: 250, istGetraenk: true, packung: 500) == 1000)
        #expect(MengenLeser.lies("1").menge(portionen: [], vorschlag: 100, istGetraenk: true, packung: 500) == 500)
    }
}

@Suite("Essen: Plausibilität und Open Food Facts")
struct ErnaehrungOFFTests {
    @Test("Plausibilitätsprüfung")
    func plausibel() {
        #expect(Plausibilitaet.plausibel(kcal: 100, eiweiss: 6, kohlenhydrate: 7.2, fett: 4.8))
        #expect(Plausibilitaet.plausibel(kcal: 0, eiweiss: 0, kohlenhydrate: 0, fett: 0))
        #expect(Plausibilitaet.plausibel(kcal: 1, eiweiss: 0, kohlenhydrate: 0.5, fett: 0))
        // kcal je Packung statt je 100 ml
        #expect(!Plausibilitaet.plausibel(kcal: 500, eiweiss: 6, kohlenhydrate: 7.2, fett: 4.8))
        #expect(!Plausibilitaet.plausibel(kcal: 1500, eiweiss: 0, kohlenhydrate: 0, fett: 100))
        #expect(!Plausibilitaet.plausibel(kcal: 50, eiweiss: -1, kohlenhydrate: 10, fett: 1))
    }

    static let produktJSON = """
    {"code":"4066600204404","product":{"brands":"Paulaner","code":"4066600204404","nutriments":{"carbohydrates_100g":0.5,"energy-kcal_100g":1,"fat_100g":0,"proteins_100g":0,"sugars_100g":0.5},"product_name":"Spezi Zero","quantity":"0,5 l"},"status":1,"status_verbose":"product found"}
    """

    @Test("Produkt-Antwort wird richtig gelesen")
    func produkt() throws {
        let p = try #require(try OFFLeser.produkt(aus: Data(Self.produktJSON.utf8)))
        #expect(p.name == "Spezi Zero")
        #expect(p.marke == "Paulaner")
        #expect(p.ean == "4066600204404")
        #expect(p.kcal == 1 && p.kh == 0.5 && p.fett == 0)
        #expect(p.istPlausibel)
        let pk = try #require(p.packung)
        #expect(pk.menge == 500 && pk.einheit == "ml")
        let e = try #require(p.alsProdukt())
        #expect(e.einheit == "ml" && e.packung == 500)
        #expect(e.quelle.contains("Open Food Facts"))
    }

    @Test("Nicht gefunden und Energie nur in kJ")
    func sonderfaelle() throws {
        #expect(try OFFLeser.produkt(aus: Data(#"{"status":0,"status_verbose":"product not found"}"#.utf8)) == nil)
        let kj = #"{"status":1,"product":{"product_name":"Test","brands":"X","nutriments":{"energy-kj_100g":418.4,"proteins_100g":1,"carbohydrates_100g":20,"fat_100g":1}}}"#
        let p = try #require(try OFFLeser.produkt(aus: Data(kj.utf8)))
        #expect(p.kcal == 100)
    }

    @Test("Suchantwort mit Marken als Liste; Treffer nur bei Marke und Name")
    func suche() throws {
        let json = #"{"hits":[{"code":"1","product_name":"Happy Banana","brands":["yfood"],"quantity":"500 ml","nutriments":{"energy-kcal_100g":100,"proteins_100g":6,"carbohydrates_100g":7.2,"fat_100g":4.8}},{"code":"2","product_name":"Banana Chips","brands":["Andere"],"nutriments":{"energy-kcal_100g":520,"proteins_100g":2,"carbohydrates_100g":58,"fat_100g":33}},{"code":"3","product_name":"ohne Werte","brands":"yfood","nutriments":{}}]}"#
        let liste = try OFFLeser.suche(aus: Data(json.utf8))
        #expect(liste.count == 2)
        #expect(liste.first?.marke == "yfood")
        let passend = OFFLeser.passender(liste, marke: "yfood", name: "Happy Banana")
        #expect(passend?.ean == "1")
        #expect(OFFLeser.passender(liste, marke: "Müller", name: "Banana") == nil)
    }
}

@Suite("Essen: Produktliste")
struct ErnaehrungProduktTests {
    @Test("Grundstock: yfood 500 ml = 500 kcal, EAN und Marken-Alias")
    func grundstock() throws {
        let l = Produktliste.mitGrundstock([])
        let y = try #require(l.besterTreffer("yfood Happy Banana"))
        #expect(y.produkt.packung == 500)
        #expect(y.produkt.werte.fuer(menge: 500).kcal == 500)
        #expect(l.zuEAN("4066600204404")?.name == "Spezi Zero")
        #expect(l.besterTreffer("Elite Sports Nutrition Isoclear")?.produkt.marke == "ESN")
    }

    @Test("Speichern enthält nur eigene Einträge, Laden ergänzt den Grundstock")
    func rundreise() throws {
        var l = Produktliste.mitGrundstock([])
        l.merken(ProduktEintrag(marke: "Testmarke", name: "Riegel", ean: "0012345678905", einheit: "g", kcal: 400,
                                eiweiss: 20, kh: 40, fett: 17, packung: 50, quelle: "Etikett"))
        let d = try l.json()
        let text = String(decoding: d, as: UTF8.self)
        #expect(text.contains("Testmarke"))
        #expect(!text.contains("Happy Banana"))
        let neu = try Produktliste.aus(json: d)
        #expect(neu.eintraege.count == l.eintraege.count)
        // EAN-13 mit führender Null = UPC-A
        #expect(neu.zuEAN("012345678905")?.marke == "Testmarke")
    }

    @Test("Laden und Speichern im Ablageort")
    func ablage() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ernaehrung-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let ort = Ablageort(documents: tmp)
        #expect(Produktliste.laden(ort) == Produktliste.mitGrundstock([]))
        var l = Produktliste.laden(ort)
        l.merken(ProduktEintrag(marke: "A", name: "B", einheit: "ml", kcal: 40, eiweiss: 0, kh: 10, fett: 0, quelle: "Test"))
        try l.speichern(ort)
        #expect(Produktliste.laden(ort).besterTreffer("A B")?.produkt.kcal == 40)
    }
}

@Suite("Essen: Kette")
struct ErnaehrungKetteTests {
    let jpeg = Data([0xFF, 0xD8, 0xFF])

    private func kette(codes: [String] = [], zeilen: [String] = [], off: FakeOFF? = FakeOFF(),
               modell: (any EssensModell)? = nil) -> EssensAuswertung {
        EssensAuswertung(tabelle: .standard, produkte: .mitGrundstock([]), openFoodFacts: off, modell: modell,
                         bildLeser: FakeBildLeser(codes: codes, zeilen: zeilen))
    }

    @Test("Strichcode unbekannt → Open Food Facts → Posten mit Packungsmenge, Vorschlag für die Liste")
    func strichcodeOFF() async throws {
        let off = FakeOFF(produkte: ["4000000000001": OFFProdukt(ean: "4000000000001", name: "Proteinpudding",
                                                                  marke: "Testmarke", menge: "200 g", kcal: 75,
                                                                  eiweiss: 10, kh: 6, fett: 1.2)])
        let e = await kette(codes: ["4000000000001"], off: off)
            .auswerten(jpeg: jpeg, notiz: nil, art: .essen, eintragId: "x", revision: 1)
        let a = e.auswertung
        #expect(a.weg == .strichcode)
        #expect(a.posten.count == 1)
        #expect(a.posten[0].quelle == .strichcode)
        #expect(a.posten[0].menge == 200)
        #expect(a.posten[0].kcal == 150)
        #expect(a.sicherheit == "hoch")
        #expect(a.modell == "ohne Modell")
        #expect(e.produktVorschlaege.count == 1)
        #expect(off.abfragen == 1)
    }

    @Test("Strichcode in der Produktliste → kein Netz; Notiz „halbe Flasche“ hat Vorrang")
    func strichcodeListe() async throws {
        let off = FakeOFF()
        let a = await kette(codes: ["4066600204404"], off: off)
            .auswerten(jpeg: jpeg, notiz: "halbe Flasche", art: .getraenk, eintragId: "x", revision: 1).auswertung
        #expect(off.abfragen == 0)
        #expect(a.posten.first?.menge == 250)
        #expect(a.posten.first?.istGetraenk == true)
    }

    @Test("Unplausible Open-Food-Facts-Werte werden nicht genommen")
    func unplausibel() async {
        let off = FakeOFF(produkte: ["4000000000002": OFFProdukt(ean: "4000000000002", name: "Drink", marke: "X",
                                                                  menge: "500 ml", kcal: 500, eiweiss: 6, kh: 7, fett: 5)])
        let a = await kette(codes: ["4000000000002"], off: off)
            .auswerten(jpeg: jpeg, notiz: nil, art: .getraenk, eintragId: "x", revision: 1).auswertung
        #expect(a.weg == .keiner)
    }

    @Test("F35 nachgebaut: Koffein aus Open Food Facts über 80 mg je 100 ml ist ein Eingabefehler (28.11.: 540 statt 140 mg)")
    func koffeinUnplausibel() async throws {
        // Erfundene EANs; Werte wie der fehlerhafte Eintrag in Open Food Facts (100 statt 20 mg je 100 ml).
        let coldBrew = OFFProdukt(ean: "4000000000035", name: "Cold Brew Coffee", marke: "yfood", menge: "500 ml",
                                  kcal: 100, eiweiss: 6, kh: 8.1, fett: 4.4, koffeinMg: 100)
        let fremd = OFFProdukt(ean: "4000000000036", name: "Kaffeedrink", marke: "Testmarke", menge: "500 ml",
                               kcal: 60, eiweiss: 3, kh: 8, fett: 1.5, koffeinMg: 100)
        let energy = OFFProdukt(ean: "4000000000037", name: "Energy", marke: "Testmarke", menge: "500 ml",
                                kcal: 46, eiweiss: 0, kh: 11, fett: 0, koffeinMg: 32)
        let off = FakeOFF(produkte: ["4000000000035": coldBrew, "4000000000036": fremd, "4000000000037": energy])
        func auswertung(_ ean: String, id: String = "x") async -> GeraetAuswertung {
            let e = await kette(codes: [ean], off: off)
                .auswerten(jpeg: jpeg, notiz: nil, art: .getraenk, eintragId: id, revision: 1)
            return e.auswertung
        }
        // Bekanntes Produkt: Koffein aus der eigenen Liste (20 mg je 100 ml laut Etikett) statt 500 mg.
        let cb = await auswertung("4000000000035", id: "b")
        #expect(cb.posten.first?.koffeinMg == 100 && cb.posten.first?.kcal == 500)
        // Unbekanntes Produkt: lieber kein Koffein als ein falsches; plausible Werte bleiben (Energydrink).
        let a = await auswertung("4000000000036"), b = await auswertung("4000000000037")
        #expect(a.posten.first?.koffeinMg == nil && b.posten.first?.koffeinMg == 160)
        #expect(Plausibilitaet.koffein(100, einheit: "ml") == nil && Plausibilitaet.koffein(100, einheit: "g") == 100)
        // Über Etikett oder Name kommt der Cold Brew aus der Produktliste, dort fehlte das Koffein ganz (30.11.: 0 mg).
        let liste = try #require(Produktliste.mitGrundstock([]).besterTreffer("yfood Cold Brew Coffee"))
        #expect(liste.produkt.werte.fuer(menge: 500).koffeinMg == 100)
        // Tagesstand wie am 28.11.: Pepsi 40 mg plus Cold Brew.
        typealias Z = GeraeteZentraleTests
        let e = ZentraleEingabe(eintraege: [Z.eintrag("p", Z.zeit(28, 15, 16), .getraenk), Z.eintrag("b", Z.zeit(28, 18, 50), .getraenk)],
                                auswertungen: ["p": Z.auswertung("p", .getraenk, [Z.getraenk("Pepsi", ml: 400, kcal: 168, koffein: 40)]),
                                               "b": cb])
        #expect(Z.rechne(e, Z.zeit(28, 21)).heute?.koffeinMg == 140)
    }

    @Test("F36 nachgebaut: Foto mit Notiz „nicht gegessen“ zählt auf dem iPhone nichts (30.11.: +312 kcal)")
    func notizNichtGegessen() async throws {
        let notiz = "Rest von den pommes (nicht gegessen)"
        let rest = await kette().auswerten(jpeg: jpeg, notiz: notiz, art: .essen, eintragId: "r", revision: 2).auswertung
        // Vorher: „Pommes frites 100 g – Werte: Nährwerttabelle“, 312 kcal.
        #expect(rest.posten.isEmpty && rest.weg == .text)
        #expect(rest.beschreibung == "Laut deiner Notiz nicht gegessen: \(notiz)")
        #expect(EssensAuswertung.nichtGegessen("Salat nicht angerührt") && EssensAuswertung.nichtGegessen("Cola nicht getrunken"))
        // Wurde etwas anderes oder ein Teil gegessen, entscheidet weiter die übrige Kette.
        #expect(!EssensAuswertung.nichtGegessen("Brot nicht gegessen, nur Suppe"))
        #expect(!EssensAuswertung.nichtGegessen("Pizza nicht aufgegessen"))
        #expect(!EssensAuswertung.nichtGegessen("Rest vom Mittag gegessen"))
        // Tagesstand wie am 30.11.: Mittagessen plus Rest-Foto ergibt nur das Mittagessen.
        typealias Z = GeraeteZentraleTests
        let e = ZentraleEingabe(eintraege: [Z.eintrag("m", Z.zeit(30, 12, 16), .essen), Z.eintrag("r", Z.zeit(30, 12, 35), .essen, revision: 2)],
                                auswertungen: ["m": Z.auswertung("m", .essen, [Z.essen("Currywurst mit Pommes", kcal: 1170, eiweiss: 21)]),
                                               "r": rest])
        #expect(Z.rechne(e, Z.zeit(30, 14)).heute?.kcal == 1170)
    }

    @Test("Nährwerttabelle auf dem Foto wird mit festen Regeln gelesen")
    func etikett() async throws {
        let zeilen = ["Nährwerte je 100 ml", "Brennwert 420 kJ / 100 kcal", "Fett 4,8 g", "davon gesättigte Fettsäuren 1,0 g",
                      "Kohlenhydrate 7,2 g", "davon Zucker 4,7 g", "Eiweiß 6,0 g", "500 ml"]
        let a = await kette(zeilen: zeilen)
            .auswerten(jpeg: jpeg, notiz: nil, art: .getraenk, eintragId: "x", revision: 1).auswertung
        #expect(a.weg == .etikett)
        let p = try #require(a.posten.first)
        #expect(p.quelle == .etikett)
        #expect(p.einheit == "ml")
        #expect(p.menge == 500)
        #expect(p.kcal == 500)
    }

    @Test("Modellwerte vom Etikett nur, wenn sie im Text stehen")
    func etikettGeprueft() {
        let zeilen = ["Brennwert 1800 kJ 430 kcal", "Fett 20 g", "Kohlenhydrate 50 g", "Eiweiß 10 g"]
        #expect(EtikettLeser.siehtNachTabelleAus(zeilen))
        #expect(EtikettLeser.bestaetigt(Naehrwerte100(kcal: 430, eiweiss: 10, kohlenhydrate: 50, fett: 20), durch: zeilen))
        #expect(!EtikettLeser.bestaetigt(Naehrwerte100(kcal: 150, eiweiss: 10, kohlenhydrate: 15, fett: 5), durch: zeilen))
        #expect(EtikettLeser.regelWerte(zeilen)?.kcal == 430)
    }

    @Test("Bestandteile vom Modell: Marke → Produktliste, sonst Tabelle; Modell liefert keine Nährwerte")
    func bestandteile() async throws {
        let m = FakeModell(erkennung: ModellErkennung(beschreibung: "Teller mit Reis und Hähnchen, dazu yfood", bestandteile: [
            ErkannterBestandteil(name: "Reis", menge: 180),
            ErkannterBestandteil(name: "Hähnchenbrust", menge: 150),
            ErkannterBestandteil(name: "Proteindrink", marke: "yfood", sorte: "Happy Banana", istPackung: true,
                                 menge: 500, einheit: "ml", istGetraenk: true),
        ]))
        let a = await kette(modell: m).auswerten(jpeg: jpeg, notiz: nil, art: .essen, eintragId: "x", revision: 1).auswertung
        #expect(a.weg == .bestandteile)
        #expect(a.modell == "Testmodell")
        #expect(a.posten.map(\.quelle) == [.tabelle, .tabelle, .produktliste])
        #expect(a.posten[2].kcal == 500)
        #expect(a.posten[0].menge == 180)
        #expect(a.sicherheit == "niedrig")
    }

    @Test("Notiz „Cola“ schlägt das Foto („Kaffee schwarz“); Menge kommt vom Foto")
    func notizVorBild() async {
        let m = FakeModell(erkennung: ModellErkennung(beschreibung: "Kaffee", bestandteile: [
            ErkannterBestandteil(name: "Kaffee schwarz", menge: 200, einheit: "ml", istGetraenk: true)]))
        let a = await kette(modell: m).auswerten(jpeg: jpeg, notiz: "Cola", art: .getraenk, eintragId: "x", revision: 2).auswertung
        #expect(a.posten.count == 1)
        #expect(a.posten.first?.name.lowercased().contains("cola") == true)
        #expect(a.posten.first?.menge == 200)
        #expect(a.weg == .text)
    }

    @Test("McDonald's-Mahlzeit: Notiz „Mezzo mix“ wird der 0,4-l-Becher, „Hamburger“ ohne Marke der McDonald's-Burger")
    func restaurantMahlzeit() async {
        var k = kette()
        k.restaurant = EssensAuswertung.restaurant(umfeld: ["McDonald's Pommes Frites klein", "Senf"])
        #expect(k.restaurant == "McDonald's")
        let mezzo = await k.auswerten(jpeg: jpeg, notiz: "Mezzo mix", art: .getraenk, eintragId: "x", revision: 1).auswertung
        #expect(mezzo.posten.first?.name.contains("Mezzo Mix 0,4 l") == true)
        #expect(mezzo.posten.first?.menge == 400)
        #expect(abs((mezzo.posten.first?.kcal ?? 0) - 128) < 1)

        var mit = kette(modell: FakeModell(erkennung: ModellErkennung(beschreibung: "Burger", bestandteile: [
            ErkannterBestandteil(name: "Hamburger", menge: 110)])))
        mit.restaurant = "McDonald's"
        let burger = await mit.auswerten(jpeg: jpeg, notiz: nil, art: .essen, eintragId: "y", revision: 1).auswertung
        #expect(burger.posten.first?.name.contains("McDonald's") == true)
        #expect(burger.posten.first?.quelle == .produktliste)
        #expect(EssensAuswertung.restaurant(umfeld: ["Reis"]) == nil)
    }

    @Test("Notiz „halbe Portion“ halbiert die Vorschläge des Modells")
    func notizFaktor() async {
        let m = FakeModell(erkennung: ModellErkennung(beschreibung: "", bestandteile: [ErkannterBestandteil(name: "Reis", menge: 200)]))
        let a = await kette(modell: m).auswerten(jpeg: jpeg, notiz: "halbe Portion", art: .essen, eintragId: "x", revision: 1).auswertung
        #expect(a.posten.first?.menge == 100)
    }

    @Test("Ohne Modell und ohne Notiz: ein Posten „Unbekannt“ ohne Menge")
    func ohneModell() async {
        let a = await kette().auswerten(jpeg: jpeg, notiz: nil, art: .essen, eintragId: "x", revision: 3).auswertung
        #expect(a.weg == .keiner)
        #expect(a.revision == 3)
        #expect(a.posten.count == 1 && a.posten[0].name == "Unbekannt" && a.posten[0].menge == nil)
        #expect(a.posten[0].kcal == nil)
        #expect(a.sicherheit == "niedrig")
        #expect(a.beschreibung.contains("Menge"))
    }

    @Test("Ohne Modell, aber mit Notiz: Notiz wird als Text verstanden")
    func ohneModellMitNotiz() async {
        let a = await kette().auswerten(jpeg: jpeg, notiz: "2 Scheiben Brot mit Käse", art: .essen, eintragId: "x", revision: 1).auswertung
        #expect(a.weg == .text)
        #expect(a.posten.first?.name == "Käsebrot")
        #expect(a.posten.first?.menge == 156)
    }

    @Test("Text-Einträge", arguments: [
        ("1 yfood Happy Banana", 500.0, 500.0, NaehrwertQuelle.produktliste),
        ("Cola Zero 0,5", 500.0, 10.0, NaehrwertQuelle.tabelle),
        ("2 Scheiben Brot mit Käse", 156.0, 540.0, NaehrwertQuelle.tabelle),
        ("Bier 0,5 l", 500.0, 215.0, NaehrwertQuelle.tabelle),
        ("Glas Orangensaft", 250.0, 118.0, NaehrwertQuelle.tabelle),
        ("Spezi Zero", 500.0, 5.0, NaehrwertQuelle.produktliste),
        ("halbe Pizza Margherita", 175.0, 469.0, NaehrwertQuelle.tabelle),
    ])
    func text(_ fall: (String, Double, Double, NaehrwertQuelle)) async throws {
        let a = await kette().auswerten(text: fall.0, eintragId: "t", revision: 1).auswertung
        #expect(a.weg == .text)
        let p = try #require(a.posten.first)
        #expect(a.posten.count == 1, "\(a.posten.map(\.name))")
        #expect(p.menge == fall.1, "\(fall.0): \(p.name) \(p.menge ?? -1)")
        #expect(p.quelle == fall.3)
        #expect(abs((p.kcal ?? 0) - fall.2) <= max(15, fall.2 * 0.05), "\(fall.0): \(p.kcal ?? -1) kcal")
    }

    @Test("Text mit mehreren Posten und Getränke-Art")
    func mehrere() async {
        let a = await kette().auswerten(text: "200 g Reis und 150 g Hähnchenbrust", eintragId: "t", revision: 1).auswertung
        #expect(a.posten.map(\.name) == ["Reis gekocht", "Hähnchenbrust"])
        #expect(a.posten.map(\.menge) == [200, 150])
        #expect(a.art == .essen)
        // Zwei Mengen im Text: nicht als Gericht „Haferflocken mit Milch“ zusammenfassen.
        let h = await kette().auswerten(text: "Haferflocken 80 g mit 300 ml Milch", eintragId: "t", revision: 1).auswertung
        #expect(h.posten.map(\.menge) == [80, 300])
        let g = await kette().auswerten(text: "Cola Zero 0,5", eintragId: "t", revision: 1).auswertung
        #expect(g.art == .getraenk)
    }

    @Test("„ohne Soße“ bei Gericht und bei getrennten Posten")
    func ohne() async throws {
        let mit = await kette().auswerten(text: "Spaghetti Bolognese", eintragId: "t", revision: 1).auswertung
        let ohne = await kette().auswerten(text: "Spaghetti Bolognese ohne Soße", eintragId: "t", revision: 1).auswertung
        #expect(ohne.kcal < mit.kcal)
        let pommes = await kette().auswerten(text: "Pommes mit Ketchup ohne Ketchup", eintragId: "t", revision: 1).auswertung
        #expect(pommes.posten.map(\.name) == ["Pommes frites"])
    }

    @Test("Ergebnis-JSON entspricht dem Vertrag (snake_case)")
    func vertrag() async throws {
        let a = await kette().auswerten(text: "1 yfood Happy Banana", eintragId: "abc", revision: 2).auswertung
        let json = String(decoding: try JSONFormat.kodierer(.geraet).encode(a), as: UTF8.self)
        for s in ["\"eintrag_id\"", "\"menge_bestaetigt\"", "\"ist_getraenk\"", "\"eiweiss_g\"", "\"kohlenhydrate_g\"",
                  "\"fett_g\"", "\"quelle\" : \"produktliste\"", "\"weg\" : \"text\"", "\"sicherheit\"", "\"modell\"", "\"sekunden\""] {
            #expect(json.contains(s), "\(s) fehlt")
        }
        for s in ["eintragId", "mengeBestaetigt", "istGetraenk", "eiweissG"] { #expect(!json.contains(s)) }
        let zurueck = try JSONFormat.dekodierer(.geraet).decode(GeraetAuswertung.self, from: Data(json.utf8))
        #expect(zurueck.posten == a.posten)
    }
}

@Suite("Essen: Mengen-Blatt (Rechnung)")
struct ErnaehrungBlattTests {
    @Test("Regler rechnet aus festen Werten je 100, id und Quelle bleiben")
    func regler() {
        let w = Naehrwerte100(kcal: 130, eiweiss: 2.7, kohlenhydrate: 28.2, fett: 0.3)
        let p = w.posten(name: "Reis gekocht", menge: 180, einheit: "g", istGetraenk: false, quelle: .tabelle)
        var q = p
        for m in stride(from: 5.0, through: 400, by: 5) { q = MengenRechnung.mitMenge(q, m, werte: w) }
        q = MengenRechnung.mitMenge(q, 250, werte: w)
        #expect(q.id == p.id && q.quelle == .tabelle)
        #expect(q.kcal == 325)
        let basis = MengenRechnung.basis([p], tabelle: .standard, produkte: nil)
        #expect(abs((basis[p.id]?.kcal ?? 0) - 130) < 1)
    }

    @Test("„Passt“ setzt mengeBestaetigt; Tabelle bleibt mittel, Produktwerte hoch")
    func bestaetigt() {
        let w = Naehrwerte100(kcal: 100, eiweiss: 6, kohlenhydrate: 7.2, fett: 4.8)
        let produkt = w.posten(name: "yfood Happy Banana Drink", menge: 500, einheit: "ml", istGetraenk: true, quelle: .produktliste)
        let a = GeraetAuswertung(eintragId: "x", revision: 1, art: .getraenk, weg: .bestandteile, posten: [produkt],
                                 sicherheit: "mittel", beschreibung: "", modell: "Test", sekunden: 1)
        let b = MengenRechnung.bestaetigt(a, posten: [produkt])
        #expect(b.mengeBestaetigt)
        #expect(b.sicherheit == "hoch")
        let reis = EssensPosten.aus(lebensmittel: NaehrwertTabelle.standard.eintrag("reis")!)
        #expect(MengenRechnung.bestaetigt(a, posten: [produkt, reis]).sicherheit == "mittel")
    }

    @Test("Rückfrage „Öl oder Soße dabei?“ bei Gebratenem, nicht wenn Öl schon dabei ist")
    func rueckfrage() throws {
        let t = NaehrwertTabelle.standard
        let haehnchen = EssensPosten.aus(lebensmittel: try #require(t.eintrag("haehnchenbrust")))
        let r = try #require(EssensRueckfrage.fuer([haehnchen], tabelle: t))
        #expect(r.frage.contains("Öl"))
        #expect(r.zusaetze.contains { $0.lebensmittelId == "oel" })
        let oel = EssensPosten.aus(lebensmittel: try #require(t.eintrag("oel")), menge: 10)
        #expect(EssensRueckfrage.fuer([haehnchen, oel], tabelle: t)?.zusaetze.contains { $0.lebensmittelId == "oel" } != true)
        let salat = EssensPosten.aus(lebensmittel: try #require(t.eintrag("salat")))
        #expect(EssensRueckfrage.fuer([salat], tabelle: t)?.frage == "Dressing dabei?")
        let apfel = EssensPosten.aus(lebensmittel: try #require(t.eintrag("apfel")))
        #expect(EssensRueckfrage.fuer([apfel], tabelle: t) == nil)
    }
}
