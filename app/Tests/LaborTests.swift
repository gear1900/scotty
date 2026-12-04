import Foundation
import Testing
@testable import Scotty

/// Vertrag 1.26: Laborwerte aus dem Text eines Befunds lesen und einordnen.
@MainActor
@Suite("Laborwerte")
struct LaborTests {
    @Test("Werte, Einheiten und Bereiche aus Tabellenzeilen")
    func lesen() {
        let w = LaborLeser.lies(LaborErkennung.beispiel)
        func wert(_ k: String) -> Laborwert? { w.first { $0.kennung == k } }
        #expect(w.count == 19)
        #expect(wert("haemoglobin") == Laborwert(kennung: "haemoglobin", wert: 15.1, einheit: "g/dl", von: 13.5, bis: 17.5))
        #expect(wert("ferritin") == Laborwert(kennung: "ferritin", wert: 28, einheit: "µg/l", von: 30, bis: 300))
        #expect(wert("tsh") == Laborwert(kennung: "tsh", wert: 1.84, einheit: "mU/l", von: 0.4, bis: 4.0))
        #expect(wert("glukose")?.einheit == "mg/dl")                       // nicht „g/dl“
        #expect(wert("vitamin_d")?.wert == 17 && wert("vitamin_b12")?.wert == 412)   // Ziffern im Namen zählen nicht
        #expect(wert("cholesterin") == Laborwert(kennung: "cholesterin", wert: 188, einheit: "mg/dl", bis: 200))
        #expect(wert("hdl") == Laborwert(kennung: "hdl", wert: 52, einheit: "mg/dl", von: 40))
        #expect(wert("ldl")?.wert == 121)                                  // „LDL-Cholesterin“ ist nicht „Cholesterin“
        #expect(wert("hba1c")?.wert == 5.2)                                // „HbA1c“ ist nicht „Hb“
        #expect(wert("crp") == Laborwert(kennung: "crp", wert: 0.8, einheit: "mg/l", bis: 5))
        #expect(LaborLeser.datum(LaborErkennung.beispiel) == "2026-11-20")
    }

    @Test("Zeilen ohne Wert, unbekannte Werte und Fließtext fallen weg")
    func muell() {
        #expect(LaborLeser.lies(["Sehr geehrte Frau Beispiel,", "Ferritin", "Zink  88  µg/dl", "Hbf 0,2 %", "Seite 1 von 2"]).isEmpty)
        // Kurznamen nur als ganzes Wort.
        #expect(LaborLeser.lies(["Hb  14,2  g/dl  13,5 - 17,5"]).first?.kennung == "haemoglobin")
        #expect(LaborLeser.lies(["Befund vom 12.05.2026"]).isEmpty)
    }

    @Test("Zellen auf gleicher Höhe werden wieder zu Zeilen")
    func zeilen() {
        let s = [
            LaborLeser.Stueck(text: "30 - 300", x: 0.8, y: 0.201, hoehe: 0.02),
            LaborLeser.Stueck(text: "Ferritin", x: 0.1, y: 0.2, hoehe: 0.02),
            LaborLeser.Stueck(text: "µg/l", x: 0.6, y: 0.199, hoehe: 0.02),
            LaborLeser.Stueck(text: "28", x: 0.4, y: 0.2, hoehe: 0.02),
            LaborLeser.Stueck(text: "TSH", x: 0.1, y: 0.24, hoehe: 0.02),
            LaborLeser.Stueck(text: "1,84", x: 0.4, y: 0.241, hoehe: 0.02),
        ]
        let z = LaborLeser.zeilen(s)
        #expect(z == ["Ferritin  28  µg/l  30 - 300", "TSH  1,84"])
        #expect(LaborLeser.lies(z).map(\.kennung) == ["ferritin", "tsh"])
    }

    @Test("Einordnen: Bereich vom Befund geht vor, der übliche gilt nur bei gleicher Einheit")
    func lage() {
        let niedrig = Laborwert(kennung: "ferritin", wert: 28, einheit: "µg/l", von: 30, bis: 300)
        #expect(LaborKatalog.lage(niedrig, weiblich: false) == .darunter)
        // Ohne Bereich auf dem Befund: üblicher Bereich, für Frauen ein anderer.
        let ohne = Laborwert(kennung: "ferritin", wert: 28, einheit: "ng/ml")     // ng/ml = µg/l
        #expect(LaborKatalog.lage(ohne, weiblich: false) == .darunter)
        #expect(LaborKatalog.lage(ohne, weiblich: true) == .imBereich)
        #expect(!LaborKatalog.bereich(ohne, weiblich: false).vomBefund)
        // Andere Einheit: kein Bereich, also keine Einordnung.
        #expect(LaborKatalog.lage(Laborwert(kennung: "testosteron", wert: 18, einheit: "nmol/l"), weiblich: false) == .ohneBereich)
        #expect(LaborKatalog.lage(Laborwert(kennung: "hdl", wert: 52, einheit: "mg/dl"), weiblich: false) == .imBereich)
        #expect(LaborKatalog.lage(Laborwert(kennung: "ldl", wert: 150, einheit: "mg/dl"), weiblich: false) == .darueber)
    }

    @Test("Balken: Zone und Punkt")
    func balken() throws {
        let mitte = try #require(BereichsBalken.lage(wert: 165, von: 30, bis: 300))
        #expect(mitte.zoneVon == 0.25 && mitte.zoneBis == 0.75 && abs(mitte.punkt - 0.5) < 0.001)
        #expect(try #require(BereichsBalken.lage(wert: 5000, von: 30, bis: 300)).punkt == 1)
        #expect(try #require(BereichsBalken.lage(wert: 100, von: nil, bis: 200)).punkt < 2.0 / 3.0)
        #expect(BereichsBalken.lage(wert: 1, von: nil, bis: nil) == nil)
    }

    @Test("Befunde speichern, Verlauf und neuester Wert je Kennung")
    func speicher() throws {
        let datei = FileManager.default.temporaryDirectory.appendingPathComponent("labor-\(UUID().uuidString)/labor.json")
        let s = LaborSpeicher(datei: datei)
        s.sichern(Befund(datum: "2026-05-12", werte: [Laborwert(kennung: "ferritin", wert: 42, einheit: "µg/l"),
                                                      Laborwert(kennung: "tsh", wert: 2.1, einheit: "mU/l")]))
        s.sichern(Befund(datum: "2026-11-20", werte: [Laborwert(kennung: "ferritin", wert: 28, einheit: "µg/l")]))
        #expect(s.befunde.map(\.datum) == ["2026-11-20", "2026-05-12"])
        #expect(s.verlauf("ferritin").map(\.wert.wert) == [42, 28])
        #expect(s.aktuell.map(\.wert.kennung) == ["ferritin", "tsh"])
        #expect(s.aktuell.first?.wert.wert == 28 && s.aktuell.last?.datum == "2026-05-12")
        #expect(LaborSpeicher(datei: datei).befunde == s.befunde)

        // Ordner angelegt, atomar geschrieben, Form `.labor`: lesbar, sortiert, „/“ als „\/“ (B8).
        #expect(dateinamen(datei.deletingLastPathComponent()) == ["labor.json"])
        let d = try Data(contentsOf: datei)
        #expect(inForm(d, .labor, als: [Befund].self))
        #expect(String(decoding: d, as: UTF8.self).contains("\"einheit\" : \"µg\\/l\""))
    }
}
