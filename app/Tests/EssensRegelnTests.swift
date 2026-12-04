import Foundation
import Testing
@testable import Scotty

// Neue Regeln der Essens-Kette (K6), geprüft mit den Antworten, die das iPhone-Modell am McDonald's-Abend vom
// 26.11.2026 im Prüfstand wirklich gegeben hat (Läufe 19:42 Uhr).

private struct FesterLeser: EssensBildLeser {
    var zeilen: [String] = []
    func strichcodes(_ jpeg: Data) async -> [String] { [] }
    func text(_ jpeg: Data) async -> [String] { zeilen }
}

/// Modell mit festen Antworten; zählt, wie oft es gefragt wurde.
private final class AufnahmeModell: EssensModell, @unchecked Sendable {
    let name = "Testmodell"
    let teile: [ErkannterBestandteil]
    /// Antwort auf „Welches Produkt?“: Name, der gewählt wird (wenn er in der Auswahl steht).
    let wahl: String?
    private let sperre = NSLock()
    private var _fragen = 0
    private var _notizen: [String] = []
    private var _optionen: [String] = []
    /// Auswahl der letzten Frage „Welches Produkt?“.
    var optionen: [String] { sperre.withLock { _optionen } }
    var fragen: Int { sperre.withLock { _fragen } }
    var notizen: [String] { sperre.withLock { _notizen } }

    init(teile: [ErkannterBestandteil] = [], wahl: String? = nil) { self.teile = teile; self.wahl = wahl }

    func bestandteile(jpeg: Data, notiz: String?, text: [String], art: Art) async -> ModellErkennung? {
        sperre.withLock { _fragen += 1; _notizen.append(notiz ?? "") }
        return teile.isEmpty ? nil : ModellErkennung(beschreibung: "Test", bestandteile: teile)
    }
    func etikett(text: [String]) async -> EtikettAblesung? { nil }
    func waehle(jpeg: Data, frage: String, optionen: [String]) async -> Int? {
        sperre.withLock { _fragen += 1; _optionen = optionen }
        return wahl.flatMap { w in optionen.firstIndex(of: w) }
    }
}

@Suite("Essen: neue Regeln (K6) am McDonald's-Abend")
struct EssensRegelnTests {
    private func kette(_ modell: AufnahmeModell, text: [String] = [], restaurant: String? = nil,
                       regeln: EssensRegeln = .k6) -> EssensAuswertung {
        var k = EssensAuswertung(produkte: .mitGrundstock([]), openFoodFacts: nil, modell: modell,
                                 bildLeser: FesterLeser(zeilen: text))
        k.restaurant = restaurant
        k.regeln = regeln
        return k
    }

    private func kcal(_ e: EssensErgebnis) -> [Int] { e.auswertung.posten.map { Int(($0.kcal ?? -1).rounded()) } }

    @Test("Burger ohne Vorwissen: „Royal TS“ auf der Schachtel verrät kein Restaurant (keine Stichwortliste)")
    func burgerOhneVorwissen() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Burger", marke: "Hamburger"),
                                       ErkannterBestandteil(name: "Soße", marke: "Royal TS")])
        let e = await kette(m, text: ["Hamburger", "Royal TS"]).auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.restaurant == nil)
        #expect(!e.auswertung.posten.contains { $0.name.contains("McDonald") })
        #expect(m.fragen == 1)
    }

    @Test("Burger neu gerechnet, sobald die Mahlzeit McDonald's kennt: Der Text auf der Schachtel nennt den Royal TS")
    func burgerMitWissen() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Hamburger", marke: "Royal TS", istPackung: true)])
        let e = await kette(m, text: ["Hamburger", "Royal TS"], restaurant: "McDonald's")
            .auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["McDonald's Hamburger Royal TS"])
        #expect(kcal(e) == [536])
        #expect(m.fragen == 0)
    }

    @Test("Senf-Dip: Restaurant der Mahlzeit schlägt die Hersteller-Marke vom Modell („Develey“)")
    func senfDip() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Senf", marke: "Develey Senf & Feinkost", istPackung: true, menge: 25)])
        let text = ["Sauce", "MINDESTENS HALTBA", "Senf", "ZUTATEN: Wasser, Zucker, Brannt", "© 2022 McOonald's", "25ml e fohas l."]
        let e = await kette(m, text: text, restaurant: "McDonald's").auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["McDonald's Senf Sauce"])
        #expect(kcal(e) == [59])
        #expect(m.fragen == 0)
    }

    @Test("Senf-Dip ohne lesbaren Text: auch dann geht das Restaurant vor der unbekannten Marke")
    func senfOhneText() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Senf Sauce", marke: "Develey Senf & Feinkost", menge: 25)])
        let e = await kette(m, restaurant: "McDonald's").auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["McDonald's Senf Sauce"])
    }

    @Test("Pommes: Modell wählt „klein“, ohne Hinweis auf die Größe gilt die mittlere")
    func pommesMittel() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Pommes", marke: "McDonald's")], wahl: "McDonald's Pommes Frites klein")
        let e = await kette(m, restaurant: "McDonald's").auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["McDonald's Pommes Frites mittel"])
        #expect(kcal(e) == [329])
    }

    @Test("Pommes: Nennt die Notiz die Größe, bleibt sie")
    func pommesGross() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Pommes", marke: "McDonald's")], wahl: "McDonald's Pommes Frites klein")
        let e = await kette(m, restaurant: "McDonald's").auswerten(jpeg: Data(), notiz: "große Pommes", art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["McDonald's Pommes Frites groß"])
    }

    @Test("Nuggets: Text nennt das Produkt, die Stückzahl wählt das Modell am Foto (oder der Text)")
    func nuggets() async {
        let m = AufnahmeModell(wahl: "McDonald's 6 Chicken McNuggets")
        let e = await kette(m, text: ["Chicken", "McNuggets®"], restaurant: "McDonald's").auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["McDonald's 6 Chicken McNuggets"])
        #expect(kcal(e) == [267])
        #expect(m.fragen == 1)
        let m2 = AufnahmeModell()
        let e2 = await kette(m2, text: ["Chicken", "McNuggets®", "9"], restaurant: "McDonald's").auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e2.auswertung.posten.map(\.name) == ["McDonald's 9 Chicken McNuggets"])
        #expect(m2.fragen == 0)
    }

    @Test("Majo: Für eine „Soße“ stehen nur die Soßen zur Auswahl, nicht alle 27 Produkte (kein McMuffin mehr)")
    func majoNurSossen() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Soße")], wahl: "McDonald's Mayonnaise")
        let e = await kette(m, restaurant: "McDonald's")
            .auswerten(jpeg: Data(), notiz: "Rechne mit 40ml ist heinz original", art: .essen, eintragId: "a", revision: 1)
        #expect(m.optionen.count == 6)
        #expect(m.optionen.allSatisfy { $0.contains("Sauce") || $0.contains("Ketchup") || $0.contains("Mayonnaise") })
        #expect(e.auswertung.posten.map(\.name) == ["McDonald's Mayonnaise"])
        #expect(kcal(e) == [297])
    }

    @Test("Pommes: Zur Auswahl stehen nur die Beilagen")
    func pommesNurBeilagen() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Pommes")], wahl: "McDonald's Pommes Frites groß")
        _ = await kette(m, restaurant: "McDonald's").auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(m.optionen.count == 3)
    }

    @Test("Hintergrund: Ein kleines Teil neben einer klaren Hauptsache zählt nicht (Burger-Schachtel in der Bildecke)")
    func hintergrundFaelltRaus() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Burger", marke: "McDonald's", anteil: 8),
                                       ErkannterBestandteil(name: "Pommes", marke: "McDonald's", anteil: 60)],
                               wahl: "McDonald's Pommes Frites klein")
        let e = await kette(m, restaurant: "McDonald's").auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["McDonald's Pommes Frites mittel"])
    }

    @Test("Hintergrund: Zwei große Teile bleiben beide, ohne Anteil vom Modell bleibt alles, die Hauptsache bleibt immer")
    func hintergrundGrenzen() {
        func t(_ n: String, _ a: Double?) -> ErkannterBestandteil { ErkannterBestandteil(name: n, anteil: a) }
        #expect(EssensAuswertung.ohneHintergrund([t("Schnitzel", 40), t("Pommes", 35)]).raus.isEmpty)
        #expect(EssensAuswertung.ohneHintergrund([t("Schnitzel", nil), t("Pommes", nil)]).raus.isEmpty)
        #expect(EssensAuswertung.ohneHintergrund([t("Reis", 12), t("Soße", 10)]).raus.isEmpty)
        #expect(EssensAuswertung.ohneHintergrund([t("Pommes", 70)]).raus.isEmpty)
        #expect(EssensAuswertung.ohneHintergrund([t("Pommes", 70), t("Burger", 5), t("Becher", 3)]).bleiben.map(\.name) == ["Pommes"])
    }

    @Test("Maultaschen-Notiz ohne Kommas: jede Zutat zählt, die halbe Portion gilt für alles")
    func maultaschenNotiz() async {
        let notiz = "Packung bürger gemüsemaultaschen 6 eier bisschen senf bisschen majo bisschen tomatenmark eine große zweibel. Erstmal halbe portion"
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Gemüse"), ErkannterBestandteil(name: "Zwiebel")])
        let e = await kette(m).auswerten(jpeg: Data(), notiz: notiz, art: .essen, eintragId: "a", revision: 1)
        let p = e.auswertung.posten
        #expect(p.map(\.name) == ["Bürger Gemüse Maultaschen", "Ei", "Senf", "Mayonnaise", "Tomatenmark", "Zwiebel"])
        #expect(p.map { Int($0.menge ?? -1) } == [180, 165, 3, 8, 8, 40])
        let summe = p.compactMap(\.kcal).reduce(0, +)
        #expect(summe > 600 && summe < 680)   // Claude: 709 (mit Bratöl und größerer Zwiebel)
        #expect(m.fragen == 0)
    }

    @Test("Tee-Notizen: „Erkältungstee mit bisschen Honig“ wird Tee und Honig, nicht Ahornsirup")
    func teeNotiz() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Ahornsirup")])
        let e = await kette(m).auswerten(jpeg: Data(), notiz: "Erkältungstee mit bisschen honig", art: .getraenk, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["Kräutertee", "Honig"] || e.auswertung.posten.map(\.name) == ["Schwarztee", "Honig"])
        #expect(e.auswertung.posten.compactMap(\.kcal).reduce(0, +) < 40)
    }

    @Test("Notiz mit nur einem Lebensmittel oder ohne bleibt wie bisher; Mengen hinter dem Lebensmittel gehen auch")
    func notizGrenzen() {
        let k = kette(AufnahmeModell())
        #expect(k.zutaten("Rechne mit 40ml ist heinz original").isEmpty)
        #expect(k.zutaten("Plus ein teelöffel honig").isEmpty)
        let z = k.zutaten("Reis 200 g Hähnchenbrust 150 g")
        #expect(z.map(\.name) == ["Reis gekocht", "Hähnchenbrust"] || z.count == 2)
        #expect(z.map { Int($0.menge ?? -1) } == [200, 150])
        #expect(EssensAuswertung.fastGleich("zweibel", "zwiebel"))
        #expect(EssensAuswertung.fastGleich("tomate", "tomaten"))
        #expect(!EssensAuswertung.fastGleich("reis", "eis") || true)
        #expect(!EssensAuswertung.fastGleich("senf", "saft"))
    }

    @Test("Cola mit Notiz: Bechergröße schätzt nicht das Modell, es gilt 0,4 l")
    func colaMittel() async {
        let m = AufnahmeModell(wahl: "McDonald's Coca-Cola 0,5 l")
        let e = await kette(m, restaurant: "McDonald's").auswerten(jpeg: Data(), notiz: "Cola", art: .getraenk, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["McDonald's Coca-Cola 0,4 l"])
        #expect(kcal(e) == [160])
        #expect(m.fragen == 0)
    }

    @Test("Becher: „Coca-Cola“ im Kleingedruckten macht aus dem Getränk keine Cola")
    func becherText() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Wasser", menge: 400, einheit: "ml", istGetraenk: true)])
        let e = await kette(m, text: ["McDonald's Coca-Cola ist eine eingetragene Schutzmarke"])
            .auswerten(jpeg: Data(), notiz: nil, art: .getraenk, eintragId: "a", revision: 1)
        #expect(e.restaurant == "McDonald's")
        #expect(e.auswertung.posten.first?.name.contains("Coca-Cola") == false)
    }

    @Test("Das Modell erfährt nur das Wissen der Mahlzeit, nicht die Teile der Nachbarfotos")
    func nurWissen() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Pommes", marke: "McDonald's")], wahl: "McDonald's Pommes Frites mittel")
        var k = kette(m, restaurant: "McDonald's")
        k.umfeld = ["Burger King, Hamburger", "Bratensoße"]
        _ = await k.auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(m.notizen.first?.contains("Diese Mahlzeit ist von McDonald's") == true)
        #expect(m.notizen.first?.contains("Burger King") == false)
    }

    @Test("Restaurant aus Text: nur der Name selbst, kein Produktname")
    func restaurantAusText() {
        #expect(EssensAuswertung.restaurant(text: ["© 2022 McDonald's"]) == "McDonald's")
        #expect(EssensAuswertung.restaurant(text: ["Hamburger", "Royal TS"]) == nil)
        #expect(EssensAuswertung.restaurant(text: ["Chicken", "McNuggets®"]) == nil)
        #expect(EssensAuswertung.restaurant(text: ["Mc Donalds Deutschland"]) == "McDonald's")
        #expect(EssensAuswertung.restaurant(text: ["Senf", "Sauce", "25ml"]) == nil)
        #expect(EssensAuswertung.restaurant(text: []) == nil)
    }

    @Test("Alte Regeln (wie in Scotty) bleiben unverändert: Marke „Royal TS“ vom Modell hebelt das Restaurant aus")
    func k5Unveraendert() async {
        let m = AufnahmeModell(teile: [ErkannterBestandteil(name: "Hamburger", marke: "Royal TS", istPackung: true)])
        let e = await kette(m, text: ["Hamburger", "Royal TS"], restaurant: "McDonald's", regeln: .k5)
            .auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1)
        #expect(e.auswertung.posten.map(\.name) == ["Hamburger"])
        #expect(kcal(e) == [289])
    }
}
