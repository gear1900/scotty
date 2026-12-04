import Foundation

/// Was eine Notiz oder ein Text über die Menge sagt („halbe Portion“, „0,5 l“, „2 Scheiben“, „ohne Soße“).
/// Feste Regeln, kein Sprachmodell; die Notiz des Nutzers hat immer Vorrang vor dem Vorschlag des Modells.
public struct MengenAngabe: Hashable, Sendable {
    /// Feste Menge in g bzw. ml („200 g“, „0,5 l“).
    public var menge: Double?
    /// `g` oder `ml`, wenn `menge` gesetzt ist.
    public var einheit: String?
    /// Anzahl („2 Scheiben“ → 2).
    public var anzahl: Double?
    /// Wort hinter der Anzahl, falls eines („scheiben“).
    public var einheitWort: String?
    /// Faktor auf die vorgeschlagene Menge („halbe Portion“ → 0,5).
    public var faktor: Double?
    /// Was weggelassen wurde („ohne Soße“ → ["sosse"]), normiert.
    public var ohne: [String] = []
    /// Restlicher Text ohne Mengenwörter (für die Namenssuche).
    public var rest: String = ""
    /// Nackte Zahl ohne Einheit am Ende („Cola Zero 0,5“).
    public var nackteZahl: Double?

    public init() {}

    public var istLeer: Bool { menge == nil && anzahl == nil && faktor == nil && nackteZahl == nil }

    /// Menge für einen Posten mit diesen Portionen. `vorschlag`: Menge aus Modell/Packung/Standardportion.
    /// `packung`: ganze Packung, falls bekannt (Anzahl ohne Wort zählt dann Packungen).
    public func menge(portionen: [Portion], vorschlag: Double, istGetraenk: Bool, packung: Double? = nil) -> Double {
        if let m = menge { return m }
        var basis = vorschlag
        if let n = anzahl {
            if let w = einheitWort, let p = MengenAngabe.portion(zu: w, in: portionen) {
                basis = n * p.mengeJeStueck
            } else if let pk = packung {
                basis = n * pk
            } else if let p = portionen.first {
                basis = n * p.mengeJeStueck
            } else {
                basis = n * vorschlag
            }
        } else if let z = nackteZahl {
            let ganz = z == z.rounded()
            if ganz && z >= 1 && z <= 10 {
                // „Bier 2“, „Brötchen 3“ → Anzahl.
                basis = z * (packung ?? portionen.first?.mengeJeStueck ?? vorschlag)
            } else if istGetraenk && z < 3 {
                // „Cola Zero 0,5“ → Liter.
                basis = z * 1000
            } else {
                // „Reis 200“ → Gramm bzw. Milliliter.
                basis = z
            }
        }
        return basis * (faktor ?? 1)
    }

    /// Portion, deren Wort zum Einheitswort passt („scheiben“ ↔ „1 Scheibe“).
    public static func portion(zu wort: String, in portionen: [Portion]) -> Portion? {
        let w = Textform.suche(wort)
        let synonyme = MengenLeser.einheitSynonyme[w] ?? [w]
        return portionen.first { p in
            guard let e = p.einheitWort else { return false }
            return synonyme.contains { Suchtext.gleich($0, e) }
        }
    }
}

public enum MengenLeser {
    /// Maßeinheiten → (Faktor auf g/ml, Einheit).
    static let massEinheiten: [String: (Double, String)] = [
        "g": (1, "g"), "gr": (1, "g"), "gramm": (1, "g"), "kg": (1000, "g"),
        "ml": (1, "ml"), "cl": (10, "ml"), "dl": (100, "ml"), "l": (1000, "ml"), "liter": (1000, "ml"),
    ]

    static let zahlWoerter: [String: Double] = [
        "ein": 1, "eine": 1, "einen": 1, "einem": 1, "einer": 1, "eins": 1, "zwei": 2, "drei": 3, "vier": 4,
        "funf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwolf": 12,
        "paar": 2, "anderthalb": 1.5, "eineinhalb": 1.5,
    ]

    /// Gleichwertige Einheitswörter (normiert).
    static let einheitSynonyme: [String: [String]] = [
        "stuck": ["stuck", "brotchen", "ei", "riegel", "kugel"],
        "stk": ["stuck"], "st": ["stuck"],
        "el": ["el", "essloffel"], "essloffel": ["el"], "tl": ["tl", "teeloffel"], "teeloffel": ["tl"],
        "flaschen": ["flasche"], "dosen": ["dose"], "glaser": ["glas"], "tassen": ["tasse"],
        "becher": ["becher", "tasse"], "teller": ["teller", "portion"], "portionen": ["portion"],
        "schalen": ["schale", "schussel"], "schussel": ["schale"], "kugeln": ["kugel"],
    ]

    /// Wörter, die nach einer Anzahl als Einheit gelten (der Rest gehört zum Namen).
    static let einheitWoerter: Set<String> = [
        "scheibe", "scheiben", "stuck", "stk", "st", "glas", "glaser", "flasche", "flaschen", "dose", "dosen",
        "tasse", "tassen", "becher", "teller", "portion", "portionen", "schale", "schalen", "schussel", "kugel",
        "kugeln", "handvoll", "el", "tl", "essloffel", "teeloffel", "riegel", "packung", "packungen", "tute",
        "tuten", "beutel", "kapsel", "schuss", "spritzer", "wurfel", "zehe", "filet", "filets", "tafel", "maß",
        "mass", "kelle", "kellen", "ecke", "ecken", "pack",
    ]

    static let faktorWoerter: [(String, Double)] = [
        ("dreiviertel", 0.75), ("drei viertel", 0.75), ("halbe", 0.5), ("halber", 0.5), ("halbes", 0.5),
        ("halben", 0.5), ("halb", 0.5), ("die halfte", 0.5), ("halfte", 0.5), ("ein drittel", 1.0 / 3),
        ("drittel", 1.0 / 3), ("ein viertel", 0.25), ("viertel", 0.25), ("doppelte", 2), ("doppelter", 2),
        ("doppelt", 2), ("grosse portion", 1.3), ("grosser teller", 1.3), ("kleine portion", 0.7),
        ("kleiner teller", 0.7), ("nur probiert", 0.2), ("ein bissen", 0.1), ("zwei drittel", 2.0 / 3),
    ]

    static func zahl(_ s: String) -> Double? {
        if let z = zahlWoerter[s] { return z }
        if s.contains("/") {
            let t = s.split(separator: "/").compactMap { Double($0) }
            if t.count == 2, t[1] > 0 { return t[0] / t[1] }
        }
        let t = s.replacingOccurrences(of: ",", with: ".")
        guard let d = Double(t), d.isFinite, d >= 0 else { return nil }
        return d
    }

    /// Liest Mengenangaben aus einem freien Text.
    public static func lies(_ text: String) -> MengenAngabe {
        var a = MengenAngabe()
        var woerter = Suchtext.woerter(text.replacingOccurrences(of: "½", with: " 1/2 "))
        // „0,5l“, „330ml“, „200g“ zusammengeschrieben trennen.
        woerter = woerter.flatMap { w -> [String] in
            for e in massEinheiten.keys.sorted(by: { $0.count > $1.count }) where w.hasSuffix(e) && w.count > e.count {
                let z = String(w.dropLast(e.count))
                if zahl(z) != nil, zahlWoerter[z] == nil { return [z, e] }
            }
            return [w]
        }
        var benutzt = Set<Int>()

        // „ohne X“
        for (i, w) in woerter.enumerated() where w == "ohne" && i + 1 < woerter.count {
            a.ohne.append(woerter[i + 1]); benutzt.insert(i); benutzt.insert(i + 1)
        }
        // Faktor-Wörter (auch zweiteilig).
        let verbunden = woerter.joined(separator: " ")
        for (f, wert) in faktorWoerter {
            let teile = f.split(separator: " ").map(String.init)
            guard verbunden.range(of: f) != nil else { continue }
            for i in 0...(max(0, woerter.count - teile.count)) where i + teile.count <= woerter.count {
                if Array(woerter[i..<(i + teile.count)]) == teile && !benutzt.contains(i) {
                    a.faktor = (a.faktor ?? 1) * wert
                    for k in i..<(i + teile.count) { benutzt.insert(k) }
                    // „halbe Portion“, „halber Teller“: das Folgewort gehört dazu.
                    let n = i + teile.count
                    if n < woerter.count, ["portion", "teller", "packung", "flasche", "dose", "glas", "schale"].contains(woerter[n]) {
                        benutzt.insert(n)
                    }
                    break
                }
            }
        }
        // Zahl + Maßeinheit („0,5 l“, „200 g“).
        for (i, w) in woerter.enumerated() where i + 1 < woerter.count && !benutzt.contains(i) {
            guard let z = zahl(w), zahlWoerter[w] == nil, let (f, e) = massEinheiten[woerter[i + 1]] else { continue }
            a.menge = z * f; a.einheit = e
            benutzt.insert(i); benutzt.insert(i + 1)
        }
        // Anzahl + optional Einheitswort („2 Scheiben“, „eine Flasche“, „3 Eier“).
        if a.menge == nil {
            for (i, w) in woerter.enumerated() where !benutzt.contains(i) {
                guard let z = zahl(w) else { continue }
                if zahlWoerter[w] != nil && i + 1 < woerter.count && zahl(woerter[i + 1]) != nil { continue }
                let folgtEinheit = i + 1 < woerter.count
                    && (einheitWoerter.contains(woerter[i + 1]) || woerter[i + 1].hasSuffix("handvoll"))
                if folgtEinheit {
                    a.anzahl = z; a.einheitWort = woerter[i + 1]
                    benutzt.insert(i); benutzt.insert(i + 1)
                    break
                }
                // Nackte Zahl am Ende („Cola Zero 0,5“, „Bier 2“) oder Dezimalzahl ohne Einheit („0,33“):
                // Menge bzw. Anzahl entscheidet `menge(…)` je nach Getränk.
                let istLetztes = i == woerter.count - 1
                if (istLetztes && i > 0) || (zahlWoerter[w] == nil && z != z.rounded()) {
                    a.nackteZahl = z; benutzt.insert(i); break
                }
                a.anzahl = z; benutzt.insert(i)
                break
            }
        }
        // „Glas Orangensaft“, „Teller Nudeln“: Einheitswort ohne Zahl am Anfang = eins davon.
        if a.menge == nil, a.anzahl == nil, a.nackteZahl == nil, let i = woerter.indices.first(where: { !benutzt.contains($0) }),
           einheitWoerter.contains(woerter[i]), i + 1 < woerter.count {
            a.anzahl = 1; a.einheitWort = woerter[i]; benutzt.insert(i)
        }
        a.rest = woerter.enumerated().filter { !benutzt.contains($0.offset) }.map(\.element).joined(separator: " ")
        return a
    }
}
