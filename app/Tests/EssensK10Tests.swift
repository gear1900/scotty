import Foundation
import Testing
@testable import Scotty

/// K10: Die eigene Tabelle kennt zusätzlich ausgewählte Gerichte und Backwaren aus dem Bundeslebensmittelschlüssel.
struct EssensK10Tests {
    let ganz = NaehrwertTabelle.standard
    var ohne: NaehrwertTabelle { ganz.ohneBLS }
    var blsEintraege: [Lebensmittel] { ganz.eintraege.filter { $0.bls != nil } }

    @Test("Die BLS-Einträge sind da, nennen ihre Quelle und haben Portionen")
    func eingetragen() {
        #expect(blsEintraege.count >= 70)
        #expect(ohne.eintraege.count + blsEintraege.count == ganz.eintraege.count)
        #expect(ganz.quelle.contains("Max Rubner-Institut"))
        for e in blsEintraege {
            #expect(e.quelle.contains("Bundeslebensmittelschlüssel"), "\(e.id)")
            #expect(e.quelle.contains(e.bls ?? "–"), "\(e.id)")
            #expect(!e.portionen.isEmpty, "\(e.id)")
            #expect(Plausibilitaet.plausibel(e.werte), "\(e.id)")
        }
    }

    /// Synonyme alter Einträge, die bisher nur eine Näherung waren und jetzt beim genaueren BLS-Eintrag landen
    /// (Leberkäse war Fleischwurst, Remoulade war Mayonnaise, Berliner war Donut). Gewollt; alles andere nicht.
    static let gewollt: [String: String] = [
        "Putenschnitzel natur": "putenschnitzel_natur", "Fleischkäse": "leberkaese", "Leberkäse": "leberkaese",
        "Leberkas": "leberkaese", "Gyros": "gyros", "Gyrosfleisch": "gyros", "Remoulade": "remoulade",
        "Brownie": "brownie", "Apfeltasche": "apfeltasche", "Berliner": "berliner", "Zimtschnecke": "zimtschnecke",
        "Franzbrötchen": "franzbroetchen", "Grießpudding": "griessbrei", "Kartoffelknödel": "kartoffelknoedel",
    ]

    @Test("Bisherige Namen und Synonyme finden mit den BLS-Einträgen dasselbe wie vorher, bis auf die gewollten")
    func verdraengtNichts() {
        var anders: [String] = []
        var gesehen: Set<String> = []
        for e in ohne.eintraege {
            for wort in [e.name] + e.synonyme {
                let vorher = ohne.besterTreffer(wort)?.lebensmittel.id
                let nachher = ganz.besterTreffer(wort)?.lebensmittel.id
                guard vorher != nil, vorher != nachher else { continue }
                if Self.gewollt[wort] == nachher { gesehen.insert(wort) } else { anders.append("\(wort): \(vorher ?? "–") → \(nachher ?? "–")") }
            }
        }
        #expect(anders.isEmpty, "\(anders)")
        #expect(gesehen == Set(Self.gewollt.keys))
    }

    @Test("Jeder BLS-Eintrag findet sich über seinen Namen")
    func findetSich() {
        for e in blsEintraege {
            #expect(ganz.besterTreffer(e.name)?.lebensmittel.id == e.id, "\(e.name)")
        }
    }

    @Test("Die Fälle aus den Läufen landen beim passenden Gericht",
          arguments: [("Börek", "boerek_spinat"), ("Maultaschen geschmälzt", "maultaschen_geschmaelzt"),
                      ("Kalbsbällchen in Soße", "koenigsberger_klopse"), ("Kartoffelsalat mit Brühe", "kartoffelsalat_schwaebisch"),
                      ("Seelachs paniert", "seelachs_paniert"), ("Pilzrahmsoße", "pilzrahmsosse"), ("Remoulade", "remoulade"),
                      ("Fisch-Curry", "fisch_curry"), ("Lachs-Maki", "sushi_lachs"), ("Butterbrezel", "butterbrezel")])
    func faelle(_ such: String, _ id: String) {
        #expect(ganz.besterTreffer(such)?.lebensmittel.id == id)
    }

    @Test("Nur K10 rechnet mit den BLS-Einträgen, die übrigen Fassungen wie bisher")
    func nurK10() {
        var k = EssensAuswertung(produkte: .mitGrundstock([]), openFoodFacts: nil, modell: nil)
        for r in [EssensRegeln.k5, .k8, .k9] {
            k.regeln = r
            #expect(!k.tabelle.eintraege.contains { $0.bls != nil }, "\(r.name)")
        }
        k.regeln = .k10
        #expect(k.tabelle.eintraege.count == ganz.eintraege.count)
        #expect(EssensRegeln.k10.name == "K10")
        #expect(EssensRegeln.k10.notizFragen && !EssensRegeln.k10.blsStufe)
    }
}
