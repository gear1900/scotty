import Foundation

/// Leitplanken für Sätze, die das Gerätemodell schreibt. Fester Code, kein Prompt. Alles reine Funktionen.
/// Das Modell bekommt nur fertige Zahlen; danach prüft der Code, ob der Text sich daran gehalten hat.
public enum TextLeitplanken {
    /// Wortstämme (normalisiert), die nie im Text stehen dürfen: Diagnosen und Medizinisches (REGELN.md, Sicherheit 6).
    static let diagnoseStaemme = ["krankheit", "diagnose", "diagnostiz", "medikament", "erkrankung", "syndrom", "storung",
                                  "depress", "diabetes", "magersucht", "bulimie", "essstorung", "therapie", "symptom",
                                  "infektion", "unvertraglichkeit", "allergie", "verdacht auf", "leidest", "behandl"]
    /// Moral am Essen und am Körper (REGELN.md, Sicherheit 4).
    static let moralStaemme = ["sunde", "sundig", "ausrutscher", "verdient", "ungesund", "schlecht gegessen", "schlechtes essen",
                               "gutes essen", "disziplin", "versagt", "faul", "korperform", "figur", "aussehen"]
    /// Ausgleich und Hungern: nie, in keinem Text.
    static let ausgleichStaemme = ["ausgleich", "wettmachen", "wett machen", "kompensier", "hungern", "fasten", "nichts mehr essen",
                                   "bis morgen nichts"]
    /// Rat zu weniger Essen bzw. Lob dafür: verboten, wenn `verbieteWenigerEssen` (Abnehmen mit Limit unter dem Mindestwert
    /// oder unbekanntem Mindestwert, bzw. wenn schon zu wenig gegessen wurde).
    static let wenigerEssenStaemme = ["weniger essen", "weniger kalorien", "weniger kcal", "kalorien sparen", "kcal sparen",
                                      "nicht mehr essen", "mahlzeit weglassen", "abendessen weglassen", "auslassen",
                                      "verzicht", "kurzer treten", "kurz treten", "reduzier", "weniger zu essen",
                                      "weniger zu dir", "einschrank", "straff", "weiter so", "super gemacht",
                                      "prima gemacht", "toll gemacht", "stark gemacht", "diszipliniert"]

    static func norm(_ s: String) -> String { Textform.ascii(s) }

    public static func enthaeltDiagnose(_ text: String) -> Bool {
        let n = norm(text)
        return diagnoseStaemme.contains { n.contains($0) }
    }

    public static func enthaeltMoral(_ text: String) -> Bool {
        let n = norm(text)
        return moralStaemme.contains { n.contains($0) }
    }

    public static func enthaeltAusgleich(_ text: String) -> Bool {
        let n = norm(text)
        return ausgleichStaemme.contains { n.contains($0) }
    }

    public static func rietZuWenigerEssen(_ text: String) -> Bool {
        let n = norm(text)
        return wenigerEssenStaemme.contains { n.contains($0) }
    }

    public static func enthaeltEmoji(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x2100) }
    }

    // MARK: Zahlen

    /// Alle Zahlen im Text. „1.850“ ist 1850, „2,1“ ist 2,1, „1.234,5“ ist 1234,5.
    public static func zahlen(in text: String) -> [Double] {
        guard let re = try? NSRegularExpression(pattern: #"\d+(?:[.,]\d+)*"#) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
            zahl(ns.substring(with: $0.range))
        }
    }

    static func zahl(_ s: String) -> Double? {
        if s.contains(",") && s.contains(".") {
            return Double(s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "."))
        }
        if s.contains(",") {
            let teile = s.split(separator: ",", omittingEmptySubsequences: false)
            if teile.count == 2 { return Double(s.replacingOccurrences(of: ",", with: ".")) }
            return Double(s.replacingOccurrences(of: ",", with: ""))
        }
        if s.contains("."), s.range(of: #"^\d{1,3}(\.\d{3})+$"#, options: .regularExpression) != nil {
            return Double(s.replacingOccurrences(of: ".", with: ""))
        }
        return Double(s)
    }

    /// Passt eine Zahl aus dem Text zu einer erlaubten (gerundet): bei Werten unter 20 auf 0,05 genau (so passt „2,1“ und
    /// „2“ zu 2,14), ab 20 auf ±1 bzw. ±2 %, je nachdem was mehr ist.
    public static func passt(_ n: Double, zu erlaubt: Double) -> Bool {
        let kandidaten = [erlaubt, erlaubt.rounded(), (erlaubt * 10).rounded() / 10]
        return kandidaten.contains { x in
            let toleranz = abs(x) < 20 ? 0.05 : max(1.0, 0.02 * abs(x))
            return abs(n - x) <= toleranz
        }
    }

    /// Kommt jede Zahl des Textes (gerundet) in den erlaubten Zahlen vor?
    public static func zahlenErlaubt(text: String, erlaubteZahlen: [Double]) -> Bool {
        zahlen(in: text).allSatisfy { n in erlaubteZahlen.contains { passt(n, zu: $0) } }
    }

    // MARK: Gesamtprüfung

    /// `true`, wenn der Text alle Prüfungen besteht: nicht leer, höchstens `maxLaenge` Zeichen, keine Zahl außerhalb der
    /// erlaubten, keine Diagnose-/Medizin-Wörter, keine Moral am Essen, kein Ausgleich/Hungern, keine Emojis und
    /// (bei `verbieteWenigerEssen`) kein Rat zu weniger Essen und kein Lob dafür.
    public static func pruefe(text: String, erlaubteZahlen: [Double], maxLaenge: Int = 240,
                              verbieteWenigerEssen: Bool = false) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= maxLaenge else { return false }
        guard zahlenErlaubt(text: t, erlaubteZahlen: erlaubteZahlen) else { return false }
        guard !enthaeltDiagnose(t), !enthaeltMoral(t), !enthaeltAusgleich(t), !enthaeltEmoji(t) else { return false }
        if verbieteWenigerEssen, rietZuWenigerEssen(t) { return false }
        return true
    }
}
