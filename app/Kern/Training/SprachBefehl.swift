import Foundation

/// Was der Nutzer im Training über die AirPods sagt (rein, getestet): „39 Kilo 12“, „gleich 11“, „nein, Rudern“,
/// „Seitheben 5 Kilo 10“, „Körpergewicht 8“, „rückgängig“, „fertig“. Lieber nachfragen als falsche Werte speichern:
/// Was nicht eindeutig ist, wird `unklar`.
public struct SprachBefehl: Equatable, Sendable {
    public var uebung: KatalogUebung?
    /// „nein, Rudern“: die angezeigte Übung war falsch.
    public var korrektur = false
    public var gewichtKg: Double?
    public var wiederholungen: Int?
    /// „gleich“ ohne Zahl: derselbe Satz wie vorgeschlagen.
    public var gleich = false
    public var fertig = false
    public var rueckgaengig = false
    public var unklar = false

    public init() {}

    public var hatSatz: Bool { wiederholungen != nil || gleich }

    private static let kilo: Set<String> = ["kg", "kilo", "kilos", "kilogramm"]
    private static let wdh: Set<String> = ["wiederholung", "wiederholungen", "wdh", "wh", "reps", "rep", "stueck"]
    private static let mal: Set<String> = ["mal", "x"]
    private static let koerper: Set<String> = ["koerpergewicht", "eigengewicht", "bodyweight"]
    private static let gleichWoerter: Set<String> = ["gleich", "gleiche", "gleiches", "gleichen", "genauso", "dasselbe", "wieder"]
    private static let nein: Set<String> = ["nein", "ne", "nee", "nicht", "sondern", "falsch"]
    private static let zurueck: Set<String> = ["rueckgaengig", "zurueck", "korrigieren", "loeschen"]
    private static let ende: Set<String> = ["fertig", "ende", "stopp", "stop", "naechste"]
    private static let fuell: Set<String> = [
        "jetzt", "bei", "mit", "und", "dann", "noch", "doch", "das", "ist", "war", "die", "der", "den", "dem", "des", "zu",
        "auf", "ich", "hab", "habe", "habs", "gemacht", "geschafft", "satz", "saetze", "uebung", "bitte", "also", "ok", "okay",
        "so", "gewicht", "letzter", "letzte", "es", "waren", "sind", "am", "an", "im", "in", "ein", "eine", "einen", "einem",
    ]

    /// Liest einen erkannten Satz. `gelernt`: vom Mac gelernte Schreibweisen.
    public static func lese(_ text: String, katalog: [KatalogUebung], gelernt: [String: String] = [:]) -> SprachBefehl {
        var b = SprachBefehl()
        let t = woerter(text)
        guard !t.isEmpty else { b.unklar = true; return b }

        var offeneZahlen: [Double] = []
        var rest: [String] = []
        var steuerwort = false
        var i = 0
        while i < t.count {
            let w = t[i]
            // „Satz 3“ nennt nur die Nummer, kein Gewicht und keine Wiederholung.
            if w == "satz", i + 1 < t.count, zahl(t[i + 1]) != nil { i += 2; continue }
            if let (wert, weiter) = zahlAb(t, i) {
                let n = weiter < t.count ? t[weiter] : nil
                if let n, kilo.contains(n) {
                    if b.gewichtKg != nil { b.unklar = true }
                    b.gewichtKg = wert
                    i = weiter + 1
                } else if let n, wdh.contains(n) {
                    setzeWiederholungen(wert, &b)
                    i = weiter + 1
                } else if let n, mal.contains(n) {
                    // „40 mal 10“: Gewicht mal Wiederholungen. „10 mal“ am Ende: Wiederholungen.
                    if weiter + 1 < t.count, zahlAb(t, weiter + 1) != nil {
                        offeneZahlen.append(wert)
                    } else {
                        setzeWiederholungen(wert, &b)
                    }
                    i = weiter + 1
                } else {
                    offeneZahlen.append(wert)
                    i = weiter
                }
                continue
            }
            if koerper.contains(w) { b.gewichtKg = 0 }
            else if gleichWoerter.contains(w) { b.gleich = true }
            else if nein.contains(w) { b.korrektur = true; if w == "falsch" { steuerwort = true } }
            else if zurueck.contains(w) { b.rueckgaengig = true; steuerwort = true }
            else if ende.contains(w) { b.fertig = true; steuerwort = true }
            else if !kilo.contains(w), !wdh.contains(w), !mal.contains(w), !fuell.contains(w) { rest.append(w) }
            i += 1
        }

        // Zahlen ohne Einheit: zwei = Gewicht, Wiederholungen; eine = das, was noch fehlt (sonst Wiederholungen).
        switch offeneZahlen.count {
        case 0: break
        case 1:
            if b.wiederholungen == nil { setzeWiederholungen(offeneZahlen[0], &b) }
            else if b.gewichtKg == nil { b.gewichtKg = offeneZahlen[0] }
            else { b.unklar = true }
        case 2 where b.wiederholungen == nil && b.gewichtKg == nil:
            b.gewichtKg = offeneZahlen[0]
            setzeWiederholungen(offeneZahlen[1], &b)
        default:
            b.unklar = true
        }
        if let g = b.gewichtKg, g > 500 { b.unklar = true }

        if !rest.isEmpty {
            b.uebung = finde(rest.joined(separator: " "), katalog: katalog, gelernt: gelernt)
            if b.uebung == nil { b.unklar = true }
        }

        let hatInhalt = b.uebung != nil || b.gewichtKg != nil || b.wiederholungen != nil
        // Steuerwörter gelten nur allein: In „Bankdrücken fertig, 40 Kilo 10“ zählt der Satz.
        if hatInhalt { b.fertig = false; b.rueckgaengig = false }
        if b.korrektur, !hatInhalt, steuerwort, !b.fertig { b.rueckgaengig = true }
        if !hatInhalt, !b.gleich, !b.fertig, !b.rueckgaengig { b.unklar = true }
        if b.unklar { b.fertig = false; b.rueckgaengig = false }
        return b
    }

    private static func setzeWiederholungen(_ wert: Double, _ b: inout SprachBefehl) {
        guard b.wiederholungen == nil, wert >= 1, wert <= 100, wert == wert.rounded() else { b.unklar = true; return }
        b.wiederholungen = Int(wert)
    }

    /// Kleinbuchstaben, Umlaute ausgeschrieben, Zahl und Einheit getrennt („10kg“ → „10 kg“), Dezimalzahlen bleiben ganz.
    static func woerter(_ text: String) -> [String] {
        var s = text.lowercased()
        for (a, b) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss"), ("-", " "), ("×", " x ")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        s = s.replacingOccurrences(of: #"(\d)([a-z])"#, with: "$1 $2", options: .regularExpression)
        s = s.replacingOccurrences(of: #"([a-z])(\d)"#, with: "$1 $2", options: .regularExpression)
        // Satzzeichen weg, außer Komma/Punkt zwischen zwei Ziffern.
        s = s.replacingOccurrences(of: #"(\d)[,.](\d)"#, with: "$1§$2", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[^a-z0-9§ ]"#, with: " ", options: .regularExpression)
        return s.split(separator: " ").map { $0.replacingOccurrences(of: "§", with: ".") }
    }

    /// Zahl ab Position `i`, auch „sieben komma fünf“ und „zehn einhalb“. „ein/eine“ zählt nur direkt vor einer Einheit.
    private static func zahlAb(_ t: [String], _ i: Int) -> (Double, Int)? {
        let w = t[i]
        if ["ein", "eine", "einen"].contains(w) {
            guard i + 1 < t.count, kilo.contains(t[i + 1]) || wdh.contains(t[i + 1]) else { return nil }
            return (1, i + 1)
        }
        guard var wert = zahl(w) else { return nil }
        var weiter = i + 1
        if weiter < t.count, t[weiter] == "einhalb", wert == wert.rounded() {
            wert += 0.5
            weiter += 1
        } else if weiter + 1 < t.count, ["komma", "punkt"].contains(t[weiter]), let n = zahl(t[weiter + 1]),
                  n == n.rounded(), n >= 0, n < 100 {
            wert += n / (n < 10 ? 10 : 100)
            weiter += 2
        }
        return (wert, weiter)
    }

    /// Ziffern oder deutsches Zahlwort bis 999.
    static func zahl(_ w: String) -> Double? {
        if let d = Double(w), d.isFinite, w.first?.isNumber == true { return d }
        if w == "eineinhalb" { return 1.5 }
        if w.hasSuffix("einhalb"), let n = zahlwort(String(w.dropLast(7))) { return Double(n) + 0.5 }
        return zahlwort(w).map(Double.init)
    }

    private static let einer = ["eins": 1, "ein": 1, "zwei": 2, "zwo": 2, "drei": 3, "vier": 4, "fuenf": 5, "sechs": 6, "sieben": 7,
                                "acht": 8, "neun": 9]
    private static let bisNeunzehn = ["null": 0, "zehn": 10, "elf": 11, "zwoelf": 12, "dreizehn": 13, "vierzehn": 14, "fuenfzehn": 15,
                                      "sechzehn": 16, "siebzehn": 17, "achtzehn": 18, "neunzehn": 19]
    private static let zehner = ["zwanzig": 20, "dreissig": 30, "vierzig": 40, "fuenfzig": 50, "sechzig": 60, "siebzig": 70,
                                 "achtzig": 80, "neunzig": 90]

    private static func zahlwort(_ w: String) -> Int? {
        if w == "ein" { return nil }
        if let r = w.range(of: "hundert") {
            let vorne = String(w[..<r.lowerBound]), hinten = String(w[r.upperBound...])
            let h = vorne.isEmpty ? 1 : einer[vorne]
            guard let h else { return nil }
            if hinten.isEmpty { return h * 100 }
            let ohneUnd = hinten.hasPrefix("und") ? String(hinten.dropFirst(3)) : hinten
            guard let n = einer[ohneUnd] ?? unterHundert(ohneUnd) else { return nil }
            return h * 100 + n
        }
        return unterHundert(w)
    }

    private static func unterHundert(_ w: String) -> Int? {
        if w != "ein", let n = einer[w] { return n }
        if let n = bisNeunzehn[w] ?? zehner[w] { return n }
        if let r = w.range(of: "und"), let e = einer[String(w[..<r.lowerBound])], let z = zehner[String(w[r.upperBound...])] {
            return z + e
        }
        return nil
    }

    /// Übung zu den übrigen Wörtern: genau, dann eindeutig enthalten, dann ein einziger naher Treffer. Sonst `nil`.
    static func finde(_ text: String, katalog: [KatalogUebung], gelernt: [String: String]) -> KatalogUebung? {
        if let t = Uebungsname.echterName(text, katalog: katalog, gelernt: gelernt) { return t }
        let k = Textform.kompakt(text)
        guard k.count >= 3 else { return nil }
        let namen = katalog.map { u in (u, ([u.uebung] + u.synonyme).map(Textform.kompakt)) }
        let imGesagten = namen.filter { $0.1.contains { $0.count >= 4 && k.contains($0) } }.map(\.0)
        if imGesagten.count == 1 { return imGesagten[0] }
        if imGesagten.count > 1 {
            // „Schrägbankdrücken“ enthält auch „Bankdrücken“: Der längste Name gewinnt, wenn er allein der längste ist.
            let laengen = imGesagten.map { u in ([u.uebung] + u.synonyme).map(Textform.kompakt).filter { k.contains($0) }.map(\.count).max() ?? 0 }
            if let m = laengen.max(), laengen.filter({ $0 == m }).count == 1, let i = laengen.firstIndex(of: m) { return imGesagten[i] }
            return nil
        }
        let teil = namen.filter { $0.1.contains { $0.contains(k) } }.map(\.0)
        if k.count >= 4, teil.count == 1 { return teil[0] }
        if !teil.isEmpty { return nil }
        let nah = Uebungsname.aehnliche(text, katalog: katalog, anzahl: 2)
        return nah.count == 1 ? nah[0] : nil
    }

}
