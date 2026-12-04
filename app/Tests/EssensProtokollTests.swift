import Foundation
import Testing
@testable import Scotty

// Mitschrift der Essens-Kette (für den Prüfstand): schreibt nur mit, wenn eingeschaltet, und ändert kein Ergebnis.

private struct StummerBildLeser: EssensBildLeser {
    var zeilen: [String] = []
    func strichcodes(_ jpeg: Data) async -> [String] { [] }
    func text(_ jpeg: Data) async -> [String] { zeilen }
}

private struct FestesModell: EssensModell {
    var name = "Testmodell"
    var teile: [ErkannterBestandteil]
    func bestandteile(jpeg: Data, notiz: String?, text: [String], art: Art) async -> ModellErkennung? {
        ModellErkennung(beschreibung: "Test", bestandteile: teile)
    }
    func etikett(text: [String]) async -> EtikettAblesung? { nil }
}

@Suite("Essen: Mitschrift der Kette")
struct EssensProtokollTests {
    private func kette() -> EssensAuswertung {
        var k = EssensAuswertung(produkte: .mitGrundstock([]), openFoodFacts: nil,
                                 modell: FestesModell(teile: [ErkannterBestandteil(name: "Hamburger", menge: 110)]),
                                 bildLeser: StummerBildLeser(zeilen: ["Hamburger", "Royal TS"]))
        k.umfeld = ["McDonald's Pommes Frites klein"]
        k.restaurant = "McDonald's"
        return k
    }

    @Test("Eingeschaltet: Start, gelesener Text, Zuordnung und Ergebnis stehen in der Mitschrift, live gemeldet")
    func schreibtMit() async {
        let gemeldet = Zaehler()
        let p = EssensProtokoll { _ in gemeldet.plus() }
        let k = kette()
        let erg = await EssensProtokoll.$aktuell.withValue(p) {
            await k.auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1).auswertung
        }
        let s = p.schritte
        #expect(s.map(\.nr) == Array(1...s.count))
        #expect(s.first?.was == "Start der Kette")
        #expect(s.first?.eingabe?.contains("Restaurant der Mahlzeit: McDonald's") == true)
        #expect(s.contains { $0.art == "text" && $0.ausgabe == "Hamburger | Royal TS" })
        #expect(s.contains { $0.art == "regel" && $0.was.contains("Zuordnung") && $0.eingabe?.contains("name=Hamburger") == true })
        #expect(s.last?.art == "ergebnis")
        #expect(s.last?.ausgabe?.contains(erg.posten[0].name) == true)
        #expect(gemeldet.wert == s.count)
    }

    @Test("Ausgeschaltet: gleiches Ergebnis, nichts wird mitgeschrieben")
    func ohneMitschrift() async {
        let k = kette()
        let ohne = await k.auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1).auswertung
        let p = EssensProtokoll()
        let mit = await EssensProtokoll.$aktuell.withValue(p) {
            await k.auswerten(jpeg: Data(), notiz: nil, art: .essen, eintragId: "a", revision: 1).auswertung
        }
        #expect(ohne.posten.map(\.name) == mit.posten.map(\.name))
        #expect(ohne.posten.map(\.kcal) == mit.posten.map(\.kcal))
        #expect(EssensProtokoll.aktuell == nil)
        #expect(!p.schritte.isEmpty)
    }
}

private final class Zaehler: @unchecked Sendable {
    private let sperre = NSLock()
    private var n = 0
    func plus() { sperre.withLock { n += 1 } }
    var wert: Int { sperre.withLock { n } }
}
