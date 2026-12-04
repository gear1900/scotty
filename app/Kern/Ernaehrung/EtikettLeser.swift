import Foundation

/// Nährwerttabelle im erkannten Text: erkennen, mit festen Regeln lesen und Werte des Modells gegen den Text prüfen.
public enum EtikettLeser {
    /// Steht eine Nährwerttabelle im Text? (Energie/kcal und mindestens zwei der Hauptnährstoffe)
    public static func siehtNachTabelleAus(_ zeilen: [String]) -> Bool {
        let t = Textform.suche(zeilen.joined(separator: " "))
        let energie = t.contains("kcal") || t.contains("brennwert") || t.contains("energie")
        let n = ["eiweiss", "protein", "kohlenhydrat", "fett"].filter { t.contains($0) }.count
        return energie && n >= 2
    }

    /// Bezug der Tabelle: `ml`, wenn „100 ml“ im Text steht, sonst `g`.
    public static func einheit(_ zeilen: [String]) -> String {
        let t = Textform.suche(zeilen.joined(separator: " ")).replacingOccurrences(of: " ", with: "")
        return t.contains("100ml") ? "ml" : "g"
    }

    /// Alle Zahlen im Text.
    static func zahlen(_ text: String) -> [Double] {
        var aus: [Double] = []
        var aktuell = ""
        for c in text + " " {
            if c.isNumber || ((c == "," || c == ".") && !aktuell.isEmpty) {
                aktuell.append(c)
            } else {
                let s = aktuell.trimmingCharacters(in: CharacterSet(charactersIn: ",.")).replacingOccurrences(of: ",", with: ".")
                if let d = Double(s) { aus.append(d) }
                aktuell = ""
            }
        }
        return aus
    }

    /// Erste Zahl hinter einem Stichwort in derselben Zeile.
    static func wert(nach stichworte: [String], ohne: [String] = [], in zeilen: [String]) -> Double? {
        for z in zeilen {
            let n = Textform.suche(z)
            guard let s = stichworte.first(where: { n.contains($0) }), !ohne.contains(where: { n.contains($0) }),
                  let r = n.range(of: s) else { continue }
            let rest = String(n[r.upperBound...])
            if let erste = zahlen(rest).first { return erste }
        }
        return nil
    }

    /// Feste Regeln: liest Werte, wenn Bezeichnung und Zahl in einer Zeile stehen. `nil`, wenn etwas fehlt oder
    /// unplausibel ist.
    public static func regelWerte(_ zeilen: [String]) -> Naehrwerte100? {
        var kcal: Double?
        for z in zeilen {
            let n = Textform.suche(z)
            guard let r = n.range(of: "kcal") else { continue }
            // Zahl direkt vor „kcal“ („2134 kJ / 510 kcal“ → 510).
            if let vor = zahlen(String(n[..<r.lowerBound])).last { kcal = vor; break }
            if let nach = zahlen(String(n[r.upperBound...])).first { kcal = nach; break }
        }
        guard let k = kcal,
              let e = wert(nach: ["eiweiss", "protein"], in: zeilen),
              let c = wert(nach: ["kohlenhydrat"], ohne: ["davon"], in: zeilen),
              let f = wert(nach: ["fett"], ohne: ["gesattigt", "davon", "fettsaur"], in: zeilen) else { return nil }
        let w = Naehrwerte100(kcal: k, eiweiss: e, kohlenhydrate: c, fett: f)
        return Plausibilitaet.plausibel(w) ? w : nil
    }

    /// Stehen die vom Modell gelesenen Werte wirklich im Text? kcal muss vorkommen, von Eiweiß/KH/Fett mindestens
    /// zwei; dazu die Plausibilitätsprüfung. Schützt vor erfundenen Zahlen.
    public static func bestaetigt(_ w: Naehrwerte100, durch zeilen: [String]) -> Bool {
        guard Plausibilitaet.plausibel(w) else { return false }
        let z = zahlen(zeilen.joined(separator: " "))
        func steht(_ x: Double, toleranz: Double) -> Bool {
            if x == 0 { return z.contains { $0 < 0.5 } }
            return z.contains { abs($0 - x) <= toleranz }
        }
        guard steht(w.kcal, toleranz: 1) else { return false }
        let n = [w.eiweiss, w.kohlenhydrate, w.fett].filter { steht($0, toleranz: 0.05) }.count
        return n >= 2
    }

    /// Packungsinhalt aus dem Text („500 ml“, „0,5 l“, „330 ml e“), falls vorhanden.
    public static func packung(_ zeilen: [String]) -> (menge: Double, einheit: String)? {
        for z in zeilen {
            let a = MengenLeser.lies(z)
            if let m = a.menge, let e = a.einheit, m >= 20, m <= 3000, m != 100 { return (m, e) }
        }
        return nil
    }
}
