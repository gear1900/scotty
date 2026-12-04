import Foundation

/// Rechnungen des Mengen-Blatts, getrennt von der Oberfläche (testbar).
public enum MengenRechnung {
    /// Posten mit neuer Menge aus festen Werten je 100 (kein Aufschaukeln von Rundungen beim Schieben).
    /// id, Name, Einheit, Getränk und Quelle der Nährwerte bleiben.
    public static func mitMenge(_ p: GeraetPosten, _ neu: Double, werte: Naehrwerte100) -> GeraetPosten {
        var q = werte.posten(name: p.name, menge: max(0, neu), einheit: p.einheit, istGetraenk: p.istGetraenk,
                             quelle: p.quelle)
        q.id = p.id
        return q
    }

    /// Werte je 100 für jeden Posten (aus den Summen; ohne Menge über Tabelle/Produktliste).
    public static func basis(_ posten: [GeraetPosten], tabelle: NaehrwertTabelle,
                             produkte: Produktliste?) -> [String: Naehrwerte100] {
        var b: [String: Naehrwerte100] = [:]
        for p in posten {
            if let w = EssensPosten.werte(fuer: p, tabelle: tabelle, produkte: produkte) { b[p.id] = w }
        }
        return b
    }

    /// Obergrenze des Reglers: großzügig über Portion und aktueller Menge.
    public static func reglerMax(menge: Double?, portionen: [Portion], einheit: String) -> Double {
        let groessteP = portionen.map(\.menge).max() ?? 0
        let roh = max(einheit == "ml" ? 1000 : 500, (menge ?? 0) * 2, groessteP * 1.5)
        let schritt = reglerSchritt(einheit: einheit, max: roh)
        return (roh / schritt).rounded(.up) * schritt
    }

    public static func reglerSchritt(einheit: String, max: Double) -> Double {
        if max > 2000 { return 50 }
        return einheit == "ml" ? 10 : 5
    }

    /// Sicherheit nach Bestätigung: Mengen sind jetzt vom Nutzer, also zählt nur noch die Nährwertquelle.
    public static func sicherheitNachBestaetigung(_ posten: [GeraetPosten]) -> String {
        if posten.isEmpty || posten.contains(where: { $0.kcal == nil || $0.quelle == .schaetzung }) { return "niedrig" }
        if posten.contains(where: { $0.quelle == .tabelle }) { return "mittel" }
        return "hoch"
    }

    /// Summen für die Kopfzeile.
    public static func summe(_ posten: [GeraetPosten]) -> (kcal: Double, eiweiss: Double, kohlenhydrate: Double, fett: Double) {
        (posten.compactMap(\.kcal).reduce(0, +), posten.compactMap(\.eiweissG).reduce(0, +),
         posten.compactMap(\.kohlenhydrateG).reduce(0, +), posten.compactMap(\.fettG).reduce(0, +))
    }

    /// Bestätigte Auswertung: Posten ersetzen, `mengeBestaetigt` setzen, Sicherheit und Beschreibung neu.
    public static func bestaetigt(_ a: GeraetAuswertung, posten: [GeraetPosten]) -> GeraetAuswertung {
        var b = a
        b.posten = posten.filter { $0.kcal != nil || $0.name != "Unbekannt" }
        if b.posten.isEmpty { b.posten = posten }
        b.mengeBestaetigt = true
        b.sicherheit = sicherheitNachBestaetigung(b.posten)
        // Der Weg bleibt, wie die App ausgewertet hat; „keiner“ zeigt, dass der Nutzer alles selbst angegeben hat.
        b.beschreibung = EssensAuswertung.beschreibung(b.posten, weg: a.weg == .keiner ? .text : a.weg, satz: nil)
        return b
    }
}
