import Foundation
import Testing
@testable import Scotty

// Regeln K7: kleine geschlossene Fragen, feste Auswahl, Markenprodukt über den Text auf der Packung, keine Menge vom
// Modell. Die Fälle sind die Fotos, an denen K6 am 26.11. scheiterte (Cappuccino, Handvoll Nüsse, true fruits).

private struct FesterLeser: EssensBildLeser {
    var zeilen: [String] = []
    func strichcodes(_ jpeg: Data) async -> [String] { [] }
    func text(_ jpeg: Data) async -> [String] { zeilen }
}

/// Modell, das Fragen mit fester Auswahl nach einer Regel beantwortet und mitzählt, welche Art Frage kam.
private final class FragenModell: EssensModell, @unchecked Sendable {
    let name = "Testmodell"
    let teile: [ErkannterBestandteil]
    /// Frage und Möglichkeiten → gewählte Möglichkeit (oder `nil` = „keins“).
    let antwort: @Sendable (String, [String]) -> String?
    private let sperre = NSLock()
    private var _grosse = 0
    private var _nummern = 0
    private var _feste: [String] = []
    private var _notizFragen = 0
    /// Antwort auf „Welches Essen nennt die Notiz?“ (nur Text).
    var notizName: String?
    var notizFragen: Int { sperre.withLock { _notizFragen } }
    var grosseFragen: Int { sperre.withLock { _grosse } }
    var nummerFragen: Int { sperre.withLock { _nummern } }
    var festeFragen: [String] { sperre.withLock { _feste } }

    init(teile: [ErkannterBestandteil] = [], antwort: @escaping @Sendable (String, [String]) -> String? = { _, _ in nil }) {
        self.teile = teile; self.antwort = antwort
    }

    /// Antworten nach dem Anfang der Frage.
    convenience init(teile: [ErkannterBestandteil] = [], _ nachFrage: [String: String]) {
        self.init(teile: teile) { frage, _ in nachFrage.first { frage.hasPrefix($0.key) }?.value }
    }

    func bestandteile(jpeg: Data, notiz: String?, text: [String], art: Art) async -> ModellErkennung? {
        sperre.withLock { _grosse += 1 }
        return teile.isEmpty ? nil : ModellErkennung(beschreibung: "Test", bestandteile: teile)
    }
    func etikett(text: [String]) async -> EtikettAblesung? { nil }
    func waehle(jpeg: Data, frage: String, optionen: [String]) async -> Int? {
        sperre.withLock { _nummern += 1 }
        return nil
    }
    func waehleFest(jpeg: Data, frage: String, optionen: [String], keins: String?) async -> Int? {
        sperre.withLock { _feste.append(frage) }
        return antwort(frage, optionen).flatMap { optionen.firstIndex(of: $0) }
    }
    func notizEssen(_ notiz: String) async -> String? {
        sperre.withLock { _notizFragen += 1 }
        return notizName
    }
    func waehleFestText(frage: String, optionen: [String], keins: String?) async -> Int? {
        antwort(frage, optionen).flatMap { optionen.firstIndex(of: $0) }
    }
}

@Suite("Essen: Regeln K7 (kleine Fragen, feste Auswahl)")
struct EssensK7Tests {
    private func kette(_ modell: FragenModell, text: [String] = [], restaurant: String? = nil,
                       regeln: EssensRegeln = .k7) -> EssensAuswertung {
        var k = EssensAuswertung(produkte: .mitGrundstock([]), openFoodFacts: nil, modell: modell,
                                 bildLeser: FesterLeser(zeilen: text))
        k.restaurant = restaurant
        k.regeln = regeln
        return k
    }

    private func kcal(_ e: EssensErgebnis) -> [Int] { e.auswertung.posten.map { Int(($0.kcal ?? -1).rounded()) } }

    private static let einzeln = EssensFragen.aufbau[0]
    private static let mischung = EssensFragen.aufbau[1]
    private static let gericht = EssensFragen.aufbau[2]

    @Test("Cappuccino: Getränk ohne Text wird über die Tabelle gewählt, die große Frage fällt weg")
    func cappuccino() async {
        let m = FragenModell(["Wie ist das aufgebaut": Self.einzeln, "Welches davon": "Cappuccino"])
        let e = await kette(m).auswerten(jpeg: Data(), notiz: nil, art: .getraenk, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["Cappuccino"])
        #expect(kcal(e) == [78])   // 1 Tasse 150 ml zu 52 kcal je 100 ml
        #expect(m.grosseFragen == 0)
        // Aufbau, dann der Eintrag vorwärts und rückwärts; die Gruppe ist bei einem Getränk-Foto schon klar.
        #expect(m.festeFragen.count == 3)
    }

    @Test("Handvoll Nüsse: eine Mischung ist ein Posten, nicht drei Sorten mit je einer Portion")
    func nuesse() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Kichererbsen"), ErkannterBestandteil(name: "Mandeln"),
                                     ErkannterBestandteil(name: "Walnüsse")],
                             ["Wie ist das aufgebaut": Self.mischung, "Zu welcher Gruppe": "Nüsse",
                              "Welches davon": "Nussmischung"])
        let e = await kette(m).auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["Nussmischung"])
        #expect(kcal(e) == [178])   // 1 Handvoll 30 g
        #expect(m.grosseFragen == 0)
    }

    @Test("Gegenprobe: Hängt die Antwort an der Reihenfolge der Liste, gilt sie nicht und die große Frage läuft")
    func unsicher() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Tee", istGetraenk: true)]) { frage, optionen in
            frage.hasPrefix("Wie ist das aufgebaut") ? Self.einzeln : optionen.first
        }
        let e = await kette(m).auswerten(jpeg: Data(), notiz: nil, art: .getraenk, eintragId: "a", revision: 1)
        #expect(m.grosseFragen == 1)
        #expect(e.auswertung.posten.count == 1)
    }

    @Test("Stichfrage: Zwei verschiedene Antworten werden zwischen genau diesen beiden entschieden, Sicherheit niedrig")
    func stichfrage() async {
        let m = FragenModell { frage, optionen in
            if frage.hasPrefix("Wie ist das aufgebaut") { return Self.einzeln }
            if optionen.count == 2 { return "Cappuccino" }
            // Lange Liste: vorwärts (beginnt mit Kakao) Cappuccino, rückwärts Kaffee mit Milch.
            return optionen.first == "Kakao" ? "Cappuccino" : "Kaffee mit Milch"
        }
        let e = await kette(m).auswerten(jpeg: Data(), notiz: nil, art: .getraenk, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["Cappuccino"])
        #expect(e.auswertung.sicherheit == "niedrig")
        #expect(m.grosseFragen == 0)
        #expect(m.festeFragen.count == 5)
    }

    @Test("Gericht aus mehreren Teilen: bleibt bei der großen Frage, Mengen vom Modell zählen nicht")
    func gerichtBleibt() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Reis gekocht", menge: 900),
                                     ErkannterBestandteil(name: "Hähnchenbrust", menge: 10)],
                             ["Wie ist das aufgebaut": Self.gericht])
        let e = await kette(m).auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(m.grosseFragen == 1)
        #expect(e.auswertung.posten.count == 2)
        #expect(e.auswertung.posten.first?.menge == 180)   // Standardportion statt der 900 g vom Modell
    }

    @Test("yfood: Marke und Sorte stehen auf der Flasche, das Modell wird gar nicht gefragt")
    func yfoodPerText() async {
        let m = FragenModell()
        let e = await kette(m, text: ["yfood", "THIS", "IS", "FOOD", "AUSGEWOGENE TRINKMAHLZEIT", "cold brew coffee", "geschmack"])
            .auswerten(jpeg: Data(), notiz: nil, art: .getraenk, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["yfood Cold Brew Coffee Drink"])
        #expect(kcal(e) == [500])
        #expect(m.grosseFragen == 0 && m.festeFragen.isEmpty && m.nummerFragen == 0)
    }

    @Test("true fruits: „green“ und die Marke auf der Flasche reichen für das Produkt der Liste")
    func trueFruits() async {
        let m = FragenModell()
        let e = await kette(m, text: ["green", "true fruits", "RUDIR"])
            .auswerten(jpeg: Data(), notiz: nil, art: .getraenk, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.first?.name.contains("Smoothie green") == true)
        #expect(kcal(e) == [135])
        #expect(m.grosseFragen == 0)
    }

    @Test("Verpacktes Produkt einer unbekannten Marke: Marke und Sorte holt weiter die große Frage")
    func unbekannteMarke() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Proteinriegel", marke: "Barebells", istPackung: true)],
                             ["Ist das ein verpacktes Produkt": "ja"])
        _ = await kette(m, text: ["Barebells", "Protein Bar"]).auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(m.grosseFragen == 1)
        #expect(m.festeFragen.count == 1)
    }

    @Test("Mit Restaurant der Mahlzeit: Der gewählte Eintrag wird zum Produkt des Restaurants, ohne Nummern-Frage")
    func sosseBeiMcDonalds() async {
        let m = FragenModell(["Wie ist das aufgebaut": Self.einzeln, "Zu welcher Gruppe": "Soße oder Dip",
                              "Welches davon": "Mayonnaise"])
        let e = await kette(m, restaurant: "McDonald's").auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.first?.name.contains("McDonald's Mayonnaise") == true)
        #expect(m.nummerFragen == 0 && m.grosseFragen == 0)
    }

    @Test("Restaurant ohne passende Art: Für „Butter“ wird kein Produkt von McDonald's erzwungen")
    func keinErzwungenesProdukt() async {
        let m = FragenModell(["Wie ist das aufgebaut": Self.einzeln, "Zu welcher Gruppe": "Soße oder Dip",
                              "Welches davon": "Butter", "Auf dem Foto ist etwas von": "McDonald's McFlurry Cookie Dough"])
        let e = await kette(m, restaurant: "McDonald's").auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["Butter"])
        #expect(!m.festeFragen.contains { $0.hasPrefix("Auf dem Foto ist etwas von") })
    }

    @Test("K6 bleibt, wie es war: keine Frage mit fester Auswahl")
    func k6Unveraendert() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Kaffee", istGetraenk: true)], ["Wie ist das aufgebaut": Self.einzeln])
        _ = await kette(m, regeln: .k6).auswerten(jpeg: Data(), notiz: nil, art: .getraenk, eintragId: "a", revision: 1)
        #expect(m.festeFragen.isEmpty)
        #expect(m.grosseFragen == 1)
    }
}

@Suite("Essen: Regeln K8 (Notizen besser lesen)")
struct EssensK8Tests {
    private func kette(_ modell: FragenModell, regeln: EssensRegeln = .k8) -> EssensAuswertung {
        var k = EssensAuswertung(produkte: .mitGrundstock([]), openFoodFacts: nil, modell: modell, bildLeser: FesterLeser())
        k.regeln = regeln
        return k
    }

    @Test("Wortsuche versteht „Wasser 0,5 zweite dose“ nicht: Das Modell nennt das Essen, die Notiz gilt doch")
    func rettung() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Sportgetränk", istGetraenk: true)])
        m.notizName = "Wasser"
        let e = await kette(m).auswerten(jpeg: Data(), notiz: "Wasser 0,5 zweite dose", art: .getraenk, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["Wasser"])
        #expect(m.grosseFragen == 0)
    }

    @Test("Nennt das Modell etwas, das weder Tabelle noch Produktliste kennen, bleibt es beim Foto")
    func rettungOhneTreffer() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Reis gekocht")], ["Wie ist das aufgebaut": EssensFragen.aufbau[2]])
        m.notizName = "Xyzzy"
        let e = await kette(m).auswerten(jpeg: Data(), notiz: "Jdhs", art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["Reis gekocht"])
    }

    @Test("Satz mit „nicht“: Das Ei aus dem anderen Bild zählt nicht noch einmal")
    func verneinterSatz() async {
        let notiz = "Kaufland pizza. Das ei ist schon im anderen bild nichtverneut werten"
        let neu = await kette(FragenModell()).auswerten(jpeg: Data(), notiz: notiz, art: .essen, eintragId: "a", revision: 1)
        #expect(neu.auswertung.posten.count == 1)
        #expect(neu.auswertung.posten.first?.name.contains("Pizza") == true)
        let alt = await kette(FragenModell(), regeln: .k7).auswerten(jpeg: Data(), notiz: notiz, art: .essen, eintragId: "a", revision: 1)
        #expect(alt.auswertung.posten.contains { $0.name == "Ei" })
    }

    @Test("Verneinte Wörter: nur der Satz mit „nicht“, Dezimalpunkte trennen keinen Satz")
    func verneinteStellen() {
        #expect(EssensAuswertung.verneinteWoerter("Pizza. Das ei nicht werten") == [1, 2, 3, 4])
        #expect(EssensAuswertung.verneinteWoerter("0.5 l wasser und brot").isEmpty)
        #expect(EssensAuswertung.verneinteWoerter("Reis mit Huhn").isEmpty)
    }

    @Test("„Nur die Kalbsbällchen“: Vom Foto zählt nur das gemeinte Teil")
    func nurEinTeil() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Nudeln gekocht"), ErkannterBestandteil(name: "Fleischbällchen")],
                             ["Wie ist das aufgebaut": EssensFragen.aufbau[2], "Ein Nutzer hat": "Fleischbällchen"])
        m.notizName = "Kalbsbälchen"
        let e = await kette(m).auswerten(jpeg: Data(), notiz: "Nur die kalbsbälchen und noch eins dazu", art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["Fleischbällchen"])
    }

    @Test("Kaufland in der Notiz: Produkte des Ladens zählen, als unbestätigt höchstens mittel sicher",
          arguments: [("Kaufland hotdog", "Kaufland Hot Dog", 352), ("Spinat käse din kaufi", "Kaufland Börek Spinat-Käse", 468),
                      ("Börekt spinat käse kaufland", "Kaufland Börek Spinat-Käse", 468),
                      ("Von kaufland irgendwas mit humus und ajvar", "Kaufland Teigstange mit Hummus und Ajvar", 432),
                      ("Kaufland pizza. Das ei ist schon im anderen bild nichtverneut werten", "Kaufland Pizza Salami", 376)])
    func kaufland(notiz: String, name: String, kcal: Int) async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Dönerfleisch")])
        let e = await kette(m).auswerten(jpeg: Data(), notiz: notiz, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == [name])
        #expect(e.auswertung.posten.map { Int(($0.kcal ?? -1).rounded()) } == [kcal])
        #expect(e.auswertung.sicherheit == "mittel")
        #expect(e.restaurant == "Kaufland")
        #expect(m.grosseFragen == 0)
    }

    @Test("Laden in der Notiz: nur als eigenes Wort, nicht als Teil eines anderen")
    func ladenInDerNotiz() {
        #expect(EssensAuswertung.restaurant(notiz: "Spinat käse din kaufi") == "Kaufland")
        #expect(EssensAuswertung.restaurant(notiz: "mc donalds cola") == "McDonald's")
        #expect(EssensAuswertung.restaurant(notiz: "Wasser 0,5 zweite dose") == nil)
        #expect(EssensAuswertung.restaurant(notiz: "Einkaufimarkt") == nil)
    }

    @Test("K7 bleibt, wie es war: keine Frage zur Notiz")
    func k7Unveraendert() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Sportgetränk", istGetraenk: true)])
        m.notizName = "Wasser"
        _ = await kette(m, regeln: .k7).auswerten(jpeg: Data(), notiz: "Wasser 0,5 zweite dose", art: .getraenk, eintragId: "a", revision: 1)
        #expect(m.notizFragen == 0)
    }
}

@Suite("Essen: Regeln K9 (Bundeslebensmittelschlüssel als Rückfall-Stufe)")
struct EssensK9Tests {
    private func kette(_ modell: FragenModell, regeln: EssensRegeln = .k9) -> EssensAuswertung {
        var k = EssensAuswertung(produkte: .mitGrundstock([]), openFoodFacts: nil, modell: modell, bildLeser: FesterLeser())
        k.regeln = regeln
        return k
    }

    @Test("Der BLS ist eingepackt und nennt seine Quelle")
    func eingepackt() {
        #expect(BLSTabelle.standard.eintraege.count > 7000)
        #expect(BLSTabelle.standard.quelle.contains("Max Rubner-Institut"))
    }

    @Test("Suche: zusammengesetzte Wörter zählen am Wortende, Wortanfänge nicht")
    func suche() {
        let b = BLSTabelle.standard
        #expect(b.suche("Fleischbällchen").contains { $0.n.hasPrefix("Hackfleischbällchen") })
        #expect(!b.suche("Fleischbällchen", hoechstens: 50).contains { $0.n.contains("brühe") })
        #expect(b.suche("Brezel").contains { $0.n == "Laugenbrezel mit Butter" })
        #expect((1...6).contains(b.suche("Maultaschen").count))
        #expect(b.suche("Proteinpulver").isEmpty)
        #expect(b.suche("Xyzzy").isEmpty)
    }

    @Test("Portion: Getränke in ml, Gerichte 300 g, Brot eine Scheibe")
    func portionen() {
        #expect(BLSTabelle.portion("N123456").einheit == "ml")
        #expect(BLSTabelle.portion("X914133").menge == 300)
        #expect(BLSTabelle.portion("B100000").menge == 50)
    }

    @Test("Eigene Tabelle kennt „Fleischbällchen“ nicht: Das Modell wählt den Eintrag des BLS, Ergebnis gilt als unsicher")
    func ausDemBLS() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Fleischbällchen")]) { frage, optionen in
            frage.hasPrefix("Wie ist das aufgebaut") ? EssensFragen.aufbau[2] : optionen.first
        }
        let e = await kette(m).auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.first?.name.hasPrefix("Hackfleischbällchen") == true)
        #expect(e.auswertung.posten.first?.quelle == .tabelle)
        #expect(e.auswertung.sicherheit == "niedrig")
    }

    @Test("Sagt das Modell „keins davon“, bleibt es bei der Schätzung")
    func keinsDavon() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Fleischbällchen")], ["Wie ist das aufgebaut": EssensFragen.aufbau[2]])
        let e = await kette(m).auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["Fleischbällchen"])
        #expect(e.auswertung.posten.first?.quelle == .schaetzung)
    }

    @Test("Guter Treffer der eigenen Tabelle: Der BLS wird nicht gefragt")
    func eigeneTabelleReicht() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Reis gekocht"), ErkannterBestandteil(name: "Hähnchenbrust")]) { frage, optionen in
            frage.hasPrefix("Wie ist das aufgebaut") ? EssensFragen.aufbau[2] : optionen.first
        }
        let e = await kette(m).auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["Reis gekocht", "Hähnchenbrust"])
        #expect(!m.festeFragen.contains { $0.hasPrefix("Was ist auf dem Foto zu sehen?") })
    }

    @Test("K8 bleibt, wie es war: kein Blick in den BLS")
    func k8Unveraendert() async {
        let m = FragenModell(teile: [ErkannterBestandteil(name: "Fleischbällchen")]) { frage, optionen in
            frage.hasPrefix("Wie ist das aufgebaut") ? EssensFragen.aufbau[2] : optionen.first
        }
        let e = await kette(m, regeln: .k8).auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.first?.quelle == .schaetzung)
    }
}
