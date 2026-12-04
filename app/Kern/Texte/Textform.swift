import Foundation

/// Text für Vergleiche vereinheitlichen, alle Formen an einer Stelle (B7). Die Formen rechnen verschieden und dürfen
/// nicht gemischt werden: Wer zwei Texte vergleicht, bringt beide in dieselbe Form (F40, festgehalten in `TexteTests`).
///
/// | Form | „Ü“ | „ß“ | „ae“ | übrige Zeichen | Wofür |
/// |---|---|---|---|---|---|
/// | `glatt` | u | bleibt | bleibt | bleiben | Stichwörter im Text (Training ohne Foto, Ausdauer-Übungen) |
/// | `suche` | u | ss | a | Leerzeichen (Komma, Punkt bleiben) | Essens-Suche, Etiketten, Produkte |
/// | `ascii` | u | ss | bleibt | Leerzeichen, nur ASCII | Text auf Trainingsfotos, Sätze des Gerätemodells |
/// | `kompakt` | ue | ss | bleibt | weg, auch Leerzeichen | getippte Übungsnamen |
///
/// Eigene Formen mit Absicht: `Uebungsname.schluessel` (gleicher Name, Akzente zählen) und `LaborLeser.schlicht`
/// (Einheiten wie „µg/l“).
public enum Textform {
    static let deutsch = Locale(identifier: "de_DE")

    /// Ohne Akzente und Groß-/Kleinschreibung (Foundation `folding`): „Übung“ → „ubung“.
    public static func ohneAkzente(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: deutsch)
    }

    /// `ohneAkzente`, danach klein; sonst bleibt alles stehen.
    public static func glatt(_ s: String) -> String { ohneAkzente(s).lowercased() }

    /// Für die Suche: klein, ohne Akzente, Umlaute und ae/oe/ue gleich, ß = ss; nur Buchstaben, Ziffern, Komma und
    /// Punkt, Wörter durch ein Leerzeichen.
    public static func suche(_ text: String) -> String {
        var t = text.lowercased()
        t = t.replacingOccurrences(of: "ß", with: "ss")
        t = ohneAkzente(t)
        for (a, b) in [("ae", "a"), ("oe", "o"), ("ue", "u")] { t = t.replacingOccurrences(of: a, with: b) }
        let erlaubt = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ",."))
        t = String(t.unicodeScalars.map { erlaubt.contains($0) ? Character($0) : " " })
        return t.split(separator: " ").joined(separator: " ")
    }

    /// Kleinbuchstaben, ohne Akzente (ü → u, ß → ss), nur ASCII-Buchstaben und -Ziffern, Wörter durch ein Leerzeichen.
    public static func ascii(_ s: String) -> String {
        let f = s.replacingOccurrences(of: "ß", with: "ss")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: deutsch)
        var aus = ""
        var leer = true
        for c in f.unicodeScalars {
            if CharacterSet.alphanumerics.contains(c), c.isASCII {
                aus.unicodeScalars.append(c)
                leer = false
            } else if !leer {
                aus.append(" ")
                leer = true
            }
        }
        return aus.trimmingCharacters(in: .whitespaces)
    }

    /// Vergleichsform für getippte Namen: ohne Leerzeichen, Bindestriche und Groß-/Kleinschreibung, Umlaute ausgeschrieben.
    public static func kompakt(_ name: String) -> String {
        var s = name.lowercased()
        for (a, b) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss")] { s = s.replacingOccurrences(of: a, with: b) }
        return String(s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }
}
