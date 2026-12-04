import Foundation

/// Welches Supplement ein Supplement-Eintrag zeigt (F46). Quellen: die Notiz und der Text auf der Packung (Vision liest
/// ihn auf dem Gerät), verglichen mit den Supplements des Nutzers und gängigen Namen, auch so, wie sie auf Packungen
/// stehen („Creatine Monohydrate“ ist Kreatin). Das Ergebnis steht in der Beschreibung der Auswertung; daran erkennen
/// der Tagesstand (`GeraeteZentrale.supplementStatus`) und die Erinnerungen (`ErinnerungsLage.supplementStand`), was
/// genommen ist.
public enum SupplementName {
    /// Gängige Supplements mit Wortanfängen in `Textform.suche` (deutsch und wie auf Packungen). Namen wie im Katalog
    /// (`SupplementKatalog`), dazu Pre-Workout (Fund F46: Myprotein Pre-Workout, vom iPhone nur „Supplement“).
    static let bekannte: [(name: String, staemme: [String])] = [
        ("Kreatin", ["kreatin", "creatin"]),
        ("Vitamin D", ["vitamin d", "vitamind", "cholecalciferol"]),
        ("Omega-3", ["omega 3", "omega3", "fischol", "fish oil", "algenol"]),
        ("Magnesium", ["magnesium"]),
        ("Zink", ["zink", "zinc"]),
        ("Vitamin B12", ["vitamin b12", "vitamin b 12", "cobalamin"]),
        ("Multivitamin", ["multivitamin", "multi vitamin"]),
        ("Eisen", ["eisen", "iron"]),
        ("Ashwagandha", ["ashwagandha"]),
        ("Melatonin", ["melatonin"]),
        ("Pre-Workout", ["pre workout", "preworkout", "booster", "citrullin"]),
    ]

    /// Wortanfänge, die nur auf der Packung zählen, nicht in der Notiz („nach dem Workout“ ist kein Produkt): Vision liest
    /// „PRE-“ und „WORKOUT“ oft als getrennte Zeilen (Prüfstand 4.12., echte Dose).
    static let nurPackung: [(name: String, staemme: [String])] = [
        ("Pre-Workout", ["workout"]),
    ]

    /// Arzneimittel, die oft als Supplement fotografiert werden: Sie zählen nie für ein Supplement des Nutzers
    /// (Fund 28.11.: Ibuprofen ließ Kreatin als genommen gelten).
    static let arznei = ["ibuprofen", "paracetamol", "aspirin", "diclofenac", "novalgin", "metamizol", "cetirizin",
                         "loratadin", "pantoprazol", "omeprazol", "nasenspray", "antibiotik"]

    /// Wörter, die nur eine Menge oder die Einnahme beschreiben („Nur halber Löffel“), in `Textform.suche`.
    static let mengenWoerter: Set<String> = [
        "nur", "halb", "halbe", "halber", "halben", "halbes", "viertel", "dreiviertel", "doppelt", "doppelte",
        "doppelter", "ein", "eine", "einen", "einer", "zwei", "drei", "vier", "loffel", "messloffel", "teeloffel",
        "essloffel", "tl", "el", "scoop", "scoops", "portion", "portionen", "kapsel", "kapseln", "tablette",
        "tabletten", "stuck", "g", "mg", "ml", "gramm", "mal", "x", "heute", "morgens", "abends", "mit", "wasser", "im",
        "in", "ins", "glas", "shaker", "genommen", "eingenommen", "etwas", "bisschen", "und", "voll", "voller",
        "gestrichen", "gestrichener", "gehauft", "gehaufter", "wie", "immer", "dosis", "ganz", "ganze", "ganzer",
    ]

    /// Beschreibt die Notiz nur Menge oder Einnahme (oder ist leer)?
    static func nurMenge(_ notiz: String) -> Bool {
        Textform.suche(notiz).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).allSatisfy { w in
            mengenWoerter.contains(String(w)) || w.contains { $0.isNumber }
        }
    }

    /// Steht auf der Packung ein lesbares Wort (mindestens 5 Buchstaben)? Dann zeigt das Foto ein bestimmtes Produkt, und
    /// nennt es das eigene Supplement nicht, ist es ein anderes (Prüfstand 4.12.: Pre-Workout-Dose mit „MYPROTEIN“,
    /// „ORANGE MANGO SODA FLAVOUR“). Zahlen und Reste wie „e 0,33“ zählen nicht.
    static func lesbareAufschrift(_ packung: [String]) -> Bool {
        packung.contains { zeile in
            Textform.suche(zeile).split(whereSeparator: { !$0.isLetter }).contains { $0.count >= 5 }
        }
    }

    /// Kommt einer der Wortanfänge in `text` (Form `Textform.suche`) vor?
    static func nennt(_ text: String, _ staemme: [String]) -> Bool {
        let t = " " + text + " "
        return staemme.contains { t.contains(" " + $0) }
    }

    /// Wortanfänge für einen Namen: die des gängigen Supplements gleichen Namens, sonst der Name selbst.
    static func staemme(fuer name: String) -> [String] {
        let n = Textform.suche(name)
        guard !n.isEmpty else { return [] }
        if let b = bekannte.first(where: { Textform.suche($0.name) == n }) { return b.staemme + [n] }
        return [n]
    }

    /// Wortanfänge für einen Namen, die nur auf der Packung zählen.
    static func packungsStaemme(fuer name: String) -> [String] {
        let n = Textform.suche(name)
        return nurPackung.first { Textform.suche($0.name) == n }?.staemme ?? []
    }

    /// Name des Supplements oder `nil`.
    /// 1. Ein eigenes Supplement, das Notiz oder Packung nennen (auch unter anderem Namen: „Creatine“ für „Kreatin“).
    /// 2. Ein gängiges Supplement, das Notiz oder Packung nennen.
    /// 3. Hat der Nutzer genau ein Supplement, sagt die Notiz nur etwas zur Menge („Nur halber Löffel“) oder nichts,
    ///    und ist auf der Packung nichts Lesbares (`lesbareAufschrift`): dieses. Wer nur Kreatin nimmt und die Dose
    ///    von hinten fotografiert, hat Kreatin genommen (die Erinnerungen zählten ein Foto ohne Notiz schon immer für
    ///    alle); eine lesbare Packung, die es nicht nennt, ist ein anderes Produkt.
    /// - Parameters:
    ///   - packung: Zeilen, die Vision auf dem Foto gelesen hat (leer bei Texten und im Simulator).
    ///   - eigene: Namen der Supplements des Nutzers (Ich › Supplements).
    public static func erkennen(notiz: String, packung: [String] = [], eigene: [String]) -> String? {
        let texte = [notiz] + packung
        let gelesen = texte.map(Textform.suche).filter { !$0.isEmpty }
        let aufPackung = packung.map(Textform.suche).filter { !$0.isEmpty }
        func genannt(_ staemme: [String]) -> Bool { gelesen.contains { nennt($0, staemme) } }
        func aufDerPackung(_ staemme: [String]) -> Bool { aufPackung.contains { nennt($0, staemme) } }
        if let e = eigene.first(where: { genannt(staemme(fuer: $0)) || aufDerPackung(packungsStaemme(fuer: $0)) }) { return e }
        if let b = bekannte.first(where: { genannt($0.staemme) }) { return b.name }
        if let b = nurPackung.first(where: { aufDerPackung($0.staemme) }) { return b.name }
        if eigene.count == 1, nurMenge(notiz), !genannt(arznei), !lesbareAufschrift(packung) { return eigene[0] }
        return nil
    }

    /// Beschreibung der Auswertung: Name und Notiz („Kreatin: Nur halber Löffel“); steht der Name schon in der Notiz,
    /// nur die Notiz; ohne Namen wie bisher „Supplement: …“ bzw. „Supplement“.
    public static func beschreibung(name: String?, notiz: String) -> String {
        let n = notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let name else { return n.isEmpty ? Art.supplement.name : "\(Art.supplement.name): \(n)" }
        if n.isEmpty { return name }
        if Textform.suche(n).contains(Textform.suche(name)) { return n }
        return "\(name): \(n)"
    }
}
