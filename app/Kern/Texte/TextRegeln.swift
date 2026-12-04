import Foundation

/// Feste Regeln für Text-Einträge ohne Foto (rein, ohne Modell, getestet).
/// Wortstämme für Befinden wie im früheren Befinden-Tagebuch: durchfall, bauchschmerzen, blaehungen,
/// uebelkeit, sodbrennen, verstopfung, muede, kopfschmerzen, energie_gut, krank.
public struct TextEinordnung: Equatable, Sendable {
    public var art: Art
    public var befinden: BefindenAngabe?
    public var trainingDauerMin: Int?
    /// Name der Übung bzw. Tätigkeit, z. B. „Laufband“.
    public var trainingUebung: String?
    /// Der Teil des Textes, der Essen/Getränk/Supplement beschreibt. Nährwerte macht die Essen-Spur.
    public var essenText: String?
    /// `false`: Die Regeln waren sich nicht sicher (nichts oder mehrere Arten gefunden). Dann darf das Modell entscheiden.
    public var sicher: Bool

    public init(art: Art, befinden: BefindenAngabe? = nil, trainingDauerMin: Int? = nil, trainingUebung: String? = nil,
                essenText: String? = nil, sicher: Bool = true) {
        self.art = art; self.befinden = befinden; self.trainingDauerMin = trainingDauerMin
        self.trainingUebung = trainingUebung; self.essenText = essenText; self.sicher = sicher
    }
}

public enum TextRegeln {
    // MARK: Befinden

    /// Reihenfolge = Vorrang, wenn mehrere passen. Stämme auf normalisiertem Text (ASCII, Kleinbuchstaben, ü → u).
    /// Mit Leerzeichen am Rand = ganzes Wort.
    static let befindenRegeln: [(art: String, staemme: [String])] = [
        ("durchfall", ["durchfall", "dunnpfiff", "dunnschiss"]),
        ("uebelkeit", ["ubelkeit", "uebelkeit", " ubel ", "mir ist schlecht", "erbrochen", "kotzen", "brechreiz", "muss brechen"]),
        ("bauchschmerzen", ["bauchschmerz", "bauchweh", "bauchkrampf", "magenschmerz", "magenweh", "magenkrampf", "krampf im bauch"]),
        ("kopfschmerzen", ["kopfschmerz", "kopfweh", "migrane", "migraene"]),
        ("sodbrennen", ["sodbrennen", "reflux"]),
        ("blaehungen", ["blahung", "blaehung", "aufgeblaht", "blahbauch", "blahbauch", "voller wind"]),
        ("verstopfung", ["verstopf"]),
        ("krank", ["krank", "erkaltet", "erkaltung", "grippe", "halsschmerz", "halsweh", "hals kratzt", "kratzt im hals",
                   "warme stirn", "fieber", "fiebrig", "schnupfen", "husten", "verschnupft"]),
        ("muede", ["mude", "muede", "erschopft", "schlapp", " kaputt ", "energielos", "wenig energie", "keine energie",
                   "ausgelaugt", "antriebslos"]),
        ("energie_gut", ["fuhl mich top", "fuhle mich top", "fuhl mich gut", "fuhle mich gut", "fuhl mich fit",
                         "fuhl mich super", "topfit", "energiegeladen", "viel energie", "voller energie", "energie gut",
                         "richtig fit", "gut drauf", "super drauf", "bin fit"]),
    ]

    static let staerke3: Set<String> = ["total", "extrem", "extreme", "extremen", "richtig", "sehr", "stark", "starke", "starken", "heftig", "furchtbar",
                                        "schlimm", "mega", "vollig", "krass", "brutal", "komplett", "super", "unglaublich"]
    static let staerke2: Set<String> = ["ziemlich", "mittel", "massig", "maessig", "recht", "deutlich"]
    static let staerke1: Set<String> = ["leicht", "leichte", "leichtes", "leichten", "bisschen", "bissl", "etwas", "minimal",
                                        "schwach", "schwache", "kleines", "kleine", "wenig", "ganz leicht"]
    static let verneinung: Set<String> = ["nicht", "kein", "keine", "keinen", "keiner", "kaum", "nie", "ohne", "nix"]

    /// Befinden aus dem Text, oder `nil`.
    public static func befinden(_ text: String) -> BefindenAngabe? {
        let n = " " + Textform.ascii(text) + " "
        for regel in befindenRegeln {
            for stamm in regel.staemme {
                guard let r = n.range(of: stamm) else { continue }
                if istVerneint(n, vor: r.lowerBound) { continue }
                return BefindenAngabe(art: regel.art, staerke: staerke(n))
            }
        }
        return nil
    }

    /// Steht ein Verneinungswort in den zwei Wörtern vor dem Treffer („nicht müde“, „kein Durchfall“)?
    static func istVerneint(_ n: String, vor index: String.Index) -> Bool {
        let davor = n[n.startIndex..<index].split(separator: " ").suffix(2).map(String.init)
        return davor.contains { verneinung.contains($0) }
    }

    static func staerke(_ n: String) -> Int? {
        let w = Set(n.split(separator: " ").map(String.init))
        if !w.isDisjoint(with: staerke3) { return 3 }
        if !w.isDisjoint(with: staerke2) { return 2 }
        if !w.isDisjoint(with: staerke1) { return 1 }
        return nil
    }

    // MARK: Dauer

    private static func regex(_ muster: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: muster, options: [.caseInsensitive])
    }

    private static func zahl(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }

    private static let zahlWoerter: [String: Double] = [
        "ein": 1, "eine": 1, "einer": 1, "einen": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "funf": 5, "fuenf": 5,
        "zehn": 10, "fünfzehn": 15, "funfzehn": 15, "fuenfzehn": 15, "zwanzig": 20, "dreißig": 30, "dreissig": 30,
        "vierzig": 40, "fünfundvierzig": 45, "fuenfundvierzig": 45, "sechzig": 60,
    ]

    /// Dauer in Minuten aus „10 min“, „eine halbe Stunde“, „1,5 h“, „1h30“, „zwei Stunden“. `nil`, wenn keine genannt ist
    /// oder sie unsinnig wäre (unter 1 oder über 10 Stunden).
    public static func dauerMinuten(_ text: String) -> Int? {
        let t = text.lowercased()
        let voll = NSRange(t.startIndex..., in: t)
        func treffer(_ muster: String) -> [NSTextCheckingResult] { regex(muster)?.matches(in: t, range: voll) ?? [] }
        func teil(_ m: NSTextCheckingResult, _ i: Int) -> String? { Range(m.range(at: i), in: t).map { String(t[$0]) } }

        var gesamt = 0.0
        var gefunden = false

        // „1h30“, „1 h 30“, „1:30 h“
        for m in treffer(#"(\d+)\s*(?:h|std)\s*(\d{1,2})(?![\d,.]|\s*(?:kg|g|ml|l)\b)"#) {
            if let h = teil(m, 1).flatMap(zahl), let min = teil(m, 2).flatMap(zahl) {
                gesamt += h * 60 + min; gefunden = true
            }
        }
        if gefunden { return begrenzt(gesamt) }

        if t.contains("anderthalb stunde") || t.contains("eineinhalb stunde") { return 90 }
        if t.contains("dreiviertelstunde") || t.contains("dreiviertel stunde") { return 45 }
        if t.contains("viertelstunde") || t.contains("viertel stunde") { return 15 }
        if t.contains("halbe stunde") || t.contains("halbstunde") || t.contains("halbe std") { return 30 }

        for m in treffer(#"(\d+(?:[.,]\d+)?)\s*(?:stunden|stunde|std\.?|h)(?![\p{L}\d])"#) {
            if let h = teil(m, 1).flatMap(zahl) { gesamt += h * 60; gefunden = true }
        }
        for m in treffer(#"(\d+)\s*(?:minuten|minute|min\.?)(?![\p{L}\d])"#) {
            if let min = teil(m, 1).flatMap(zahl) { gesamt += min; gefunden = true }
        }
        for m in treffer(#"\b([\p{L}]+)\s+stunden?\b"#) {
            if let w = teil(m, 1), let h = zahlWoerter[w], !gefunden { gesamt += h * 60; gefunden = true }
        }
        for m in treffer(#"\b([\p{L}]+)\s+minuten?\b"#) {
            if let w = teil(m, 1), let min = zahlWoerter[w] { gesamt += min; gefunden = true }
        }
        return gefunden ? begrenzt(gesamt) : nil
    }

    private static func begrenzt(_ minuten: Double) -> Int? {
        let m = Int(minuten.rounded())
        return (1...600).contains(m) ? m : nil
    }

    // MARK: Wörter nach Art

    /// (Wortanfang, Anzeigename). Nur ganze Wortanfänge auf normalisierten Wörtern.
    static let trainingWoerter: [(stamm: String, name: String)] = [
        ("laufband", "Laufband"), ("crosstrainer", "Crosstrainer"), ("ergometer", "Ergometer"),
        ("heimtrainer", "Heimtrainer"), ("spinning", "Spinning"), ("radfahr", "Radfahren"), ("fahrrad", "Radfahren"),
        ("rennrad", "Radfahren"), ("jogg", "Joggen"), ("gejoggt", "Joggen"), ("gelaufen", "Laufen"),
        ("laufen", "Laufen"), ("lauftraining", "Laufen"), ("schwimm", "Schwimmen"), ("geschwommen", "Schwimmen"),
        ("yoga", "Yoga"), ("pilates", "Pilates"), ("wandern", "Wandern"), ("gewandert", "Wandern"),
        ("spazier", "Spaziergang"), ("hiit", "HIIT"), ("krafttraining", "Krafttraining"), ("workout", "Workout"),
        ("training", "Training"), ("trainiert", "Training"), ("fitnessstudio", "Fitnessstudio"), ("hantel", "Hanteln"),
        ("kniebeug", "Kniebeugen"), ("klimmzug", "Klimmzüge"), ("liegestutz", "Liegestütze"), ("latzieh", "Latziehen"),
        ("bankdruck", "Bankdrücken"), ("rudern", "Rudern"), ("plank", "Plank"), ("seilspring", "Seilspringen"),
        ("boxen", "Boxen"), ("klettern", "Klettern"), ("bouldern", "Bouldern"), ("tanzen", "Tanzen"),
        ("dehnen", "Dehnen"), ("mobility", "Mobility"),
    ]
    static let trainingExakt: [String: String] = ["sport": "Sport", "gym": "Gym", "studio": "Studio", "ski": "Skifahren"]

    static let supplementStaemme = ["kreatin", "creatin", "vitamin", "magnesium", "omega", "melatonin", "zink", "ashwagandha",
                                    "kapsel", "tablette", "supplement", "multivitamin", "eisentablette"]
    static let getraenkStaemme = ["kaffee", "espresso", "cappuccino", "cappu", "capuc", "latte", "wasser", "bier", "wein", "cola", "saft",
                                  "schorle", "shake", "drink", "limo", "smoothie", "sprudel", "getrunken", "kakao", "whisky",
                                  "vodka", "sekt", "prosecco", "redbull", "monster", "trink", "milch", "energy"]
    static let getraenkExakt: Set<String> = ["tee", "gin", "mate", "glas", "tasse", "becher", "flasche", "dose", "bier"]
    static let essenStaemme = ["gegessen", "fruhstuck", "mittagessen", "abendessen", "snack", "riegel", "brot", "kase",
                               "wurst", "schinken", "salat", "suppe", "nudel", "pasta", "kartoffel", "pizza", "burger",
                               "pommes", "kuchen", "schoko", "keks", "apfel", "banane", "joghurt", "skyr", "quark",
                               "haferflock", "musli", "muesli", "obst", "gemuse", "fleisch", "hahnchen", "huhn", "fisch", "lachs",
                               "thunfisch", "tofu", "linsen", "yfood", "porridge", "brezel", "doner", "kebab", "sandwich",
                               "wrap", "taco", "curry", "omelett", "spiegelei", "ruhrei", "nuss", "mandel", "erdnuss",
                               "bohne", "avocado", "tomate", "gurke", "paprika", "pfannkuchen", "waffel", "croissant",
                               "bagel", "cornflakes", "cereal", "milchreis", "bratwurst", "lasagne", "reis", "protein",
                               // Soßen und Aufstriche (F47: „Neue majo“ zählte als Supplement)
                               "majo", "mayo", "ketchup", "senf", "remoulade", "aioli", "tzatziki", "dressing", "sosse",
                               "sauce", "honig", "marmelade", "nutella", "aufstrich"]
    static let essenExakt: Set<String> = ["ei", "eier", "eis", "reis", "essen", "gegessen", "mahlzeit", "portion", "scheibe", "stuck",
                                          "dip"]
    static let waageStaemme = ["waage", "wiege", "wiegt", "gewogen", "korpergewicht", "morgengewicht"]

    static func woerter(_ text: String) -> [String] { Textform.ascii(text).split(separator: " ").map(String.init) }

    static func trainingTreffer(_ w: [String]) -> String? {
        for wort in w {
            if let n = trainingExakt[wort] { return n }
            if let t = trainingWoerter.first(where: { wort.hasPrefix($0.stamm) }) { return t.name }
        }
        return nil
    }

    static func hatEssen(_ w: [String]) -> Bool {
        w.contains { wort in essenExakt.contains(wort) || essenStaemme.contains { wort.hasPrefix($0) } }
    }
    static func hatGetraenk(_ w: [String]) -> Bool {
        w.contains { wort in getraenkExakt.contains(wort) || getraenkStaemme.contains { wort.hasPrefix($0) } }
    }
    static func hatSupplement(_ w: [String]) -> Bool {
        w.contains { wort in supplementStaemme.contains { wort.hasPrefix($0) } }
    }
    static func hatWaage(_ text: String, _ w: [String]) -> Bool {
        guard w.contains(where: { wort in waageStaemme.contains { wort.hasPrefix($0) } }) else { return false }
        return text.contains { $0.isNumber }
    }

    // MARK: Einordnen

    /// Teile des Textes, die Essen/Getränk/Supplement beschreiben (Teile an Komma, Semikolon, Punkt, „dann“, „danach“).
    static func essenTeil(_ text: String) -> String {
        let teile = text.components(separatedBy: CharacterSet(charactersIn: ",;.\n!"))
            .flatMap { $0.components(separatedBy: " danach ") }
            .flatMap { $0.components(separatedBy: " dann ") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let treffer = teile.filter { t in
            let w = woerter(t)
            return hatEssen(w) || hatGetraenk(w) || hatSupplement(w)
        }
        let r = treffer.isEmpty ? text : treffer.joined(separator: ", ")
        return r.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Feste Regeln. Immer ein Ergebnis; `sicher == false`, wenn nichts oder mehreres gepasst hat.
    /// - Parameter vorschlag: Art, die genommen wird, wenn nichts passt (z. B. `art_vermutung` des Eintrags).
    public static func einordnen(_ text: String, vorschlag: Art? = nil) -> TextEinordnung {
        let w = woerter(text)
        let befinden = befinden(text)
        let dauer = dauerMinuten(text)
        let uebung = trainingTreffer(w)
        let waage = hatWaage(text, w)
        let supp = hatSupplement(w)
        let getraenk = hatGetraenk(w)
        let essen = hatEssen(w)

        // Arten, die in Frage kommen, in Rangfolge.
        var arten: [Art] = []
        if befinden != nil { arten.append(.sonstiges) }
        if waage { arten.append(.waage) }
        if supp { arten.append(.supplement) }
        if uebung != nil { arten.append(.training) }
        if essen { arten.append(.essen) } else if getraenk { arten.append(.getraenk) }
        // Dauer allein („10 min“) spricht für Training, aber nur schwach.
        let nurDauer = arten.isEmpty && dauer != nil

        guard let art = arten.first ?? (nurDauer ? .training : nil) else {
            let a = vorschlag ?? .essen
            return TextEinordnung(art: a, essenText: a == .essen || a == .getraenk || a == .supplement ? text : nil,
                                  sicher: false)
        }

        var e = TextEinordnung(art: art, sicher: arten.count == 1)
        switch art {
        case .sonstiges: e.befinden = befinden
        case .training:
            e.trainingDauerMin = dauer
            e.trainingUebung = uebung
        case .essen, .getraenk, .supplement:
            e.essenText = essenTeil(text)
        case .waage: break
        }
        // Gemischt („Pizza gegessen, danach Bauchweh“): Essensteil trotzdem mitgeben, die Hauptsitzung kann beides buchen.
        if e.essenText == nil, essen || getraenk || supp { e.essenText = essenTeil(text) }
        if e.trainingDauerMin == nil, let dauer, uebung != nil { e.trainingDauerMin = dauer }
        if e.trainingUebung == nil { e.trainingUebung = uebung }
        if nurDauer { e.trainingDauerMin = dauer; e.sicher = false }
        return e
    }
}
