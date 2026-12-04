import Foundation

/// Nährwerte je 100 g bzw. 100 ml. Grundbaustein aller Rechnungen in der Essens-Kette: Das Sprachmodell liefert nie
/// Nährwerte (Probe 25.11.: yfood 0,5 l als 15–150 statt 500 kcal), sie kommen immer aus Etikett, Produktliste,
/// Open Food Facts oder der mitgelieferten Tabelle.
public struct Naehrwerte100: Codable, Hashable, Sendable {
    public var kcal: Double
    public var eiweiss: Double
    public var kohlenhydrate: Double
    public var fett: Double
    public var koffeinMg: Double?

    public init(kcal: Double, eiweiss: Double, kohlenhydrate: Double, fett: Double, koffeinMg: Double? = nil) {
        self.kcal = kcal; self.eiweiss = eiweiss; self.kohlenhydrate = kohlenhydrate; self.fett = fett
        self.koffeinMg = koffeinMg
    }

    /// Hochrechnen auf eine Menge (g bzw. ml); gerundet auf ganze kcal und Zehntel-Gramm.
    public func fuer(menge: Double) -> (kcal: Double, eiweiss: Double, kohlenhydrate: Double, fett: Double, koffeinMg: Double?) {
        let f = max(0, menge) / 100
        return (Naehrwerte100.runde(kcal * f, 0), Naehrwerte100.runde(eiweiss * f, 1),
                Naehrwerte100.runde(kohlenhydrate * f, 1), Naehrwerte100.runde(fett * f, 1),
                koffeinMg.map { Naehrwerte100.runde($0 * f, 0) })
    }

    /// Posten für eine Menge mit diesen Werten.
    public func posten(name: String, menge: Double, einheit: String, istGetraenk: Bool,
                       quelle: NaehrwertQuelle) -> GeraetPosten {
        let w = fuer(menge: menge)
        return GeraetPosten(name: name, menge: Naehrwerte100.runde(menge, 0), einheit: einheit, kcal: w.kcal,
                            eiweissG: w.eiweiss, kohlenhydrateG: w.kohlenhydrate, fettG: w.fett,
                            koffeinMg: (w.koffeinMg ?? 0) > 0 ? w.koffeinMg : nil, istGetraenk: istGetraenk,
                            quelle: quelle)
    }

    static func runde(_ x: Double, _ stellen: Int) -> Double {
        let p = pow(10, Double(stellen))
        return (x * p).rounded() / p
    }
}

/// Plausibilitätsprüfung für Werte je 100 g/ml (Open Food Facts wird von Freiwilligen gepflegt, z. B. kcal je
/// Packung statt je 100 g; das Etikett wird per Texterkennung gelesen).
public enum Plausibilitaet {
    /// Höchstens so viele kcal je 100 g (reines Fett ≈ 900).
    public static let hoechstKcal: Double = 900
    /// Erlaubte Abweichung zwischen angegebenen kcal und 4·Eiweiß + 4·KH + 9·Fett.
    public static let toleranz: Double = 0.25

    public static func plausibel(_ w: Naehrwerte100) -> Bool {
        plausibel(kcal: w.kcal, eiweiss: w.eiweiss, kohlenhydrate: w.kohlenhydrate, fett: w.fett)
    }

    public static func plausibel(kcal: Double, eiweiss: Double, kohlenhydrate: Double, fett: Double) -> Bool {
        guard kcal >= 0, eiweiss >= 0, kohlenhydrate >= 0, fett >= 0, kcal <= hoechstKcal,
              eiweiss + kohlenhydrate + fett <= 101 else { return false }
        let gerechnet = 4 * eiweiss + 4 * kohlenhydrate + 9 * fett
        // Fast ohne Energie (Wasser, Zero-Getränke): kleine absolute Abweichung genügt.
        if kcal < 20 && gerechnet < 20 { return abs(kcal - gerechnet) <= 8 }
        // Alkohol (7 kcal/g) und Ballaststoffe/Zuckeralkohole (2 kcal/g) zählt die Formel nicht mit.
        return abs(kcal - gerechnet) <= toleranz * max(kcal, gerechnet)
    }

    /// Höchstens so viel Koffein je 100 ml in einem abgepackten Getränk (Kaffee-Dosen ≈ 65, Energydrinks 32; frischer
    /// Espresso hat mehr, kommt aber nicht über Strichcode oder Gedächtnis). Mehr steht in Open Food Facts nur als
    /// Eingabefehler (F35: yfood Cold Brew mit 100 statt 20 mg je 100 ml, 500 mg je Flasche).
    public static let hoechstKoffeinJe100ml: Double = 80

    /// Koffein je 100 g bzw. ml, wenn es plausibel ist, sonst `nil`. Geprüft werden nur Getränke (`ml`).
    public static func koffein(_ mgJe100: Double?, einheit: String) -> Double? {
        guard let mg = mgJe100, mg >= 0 else { return nil }
        if einheit == "ml", mg > hoechstKoffeinJe100ml { return nil }
        return mg
    }
}

/// Eine typische Portion mit Wort („1 Scheibe“, „1 Glas 0,25 l“) und Menge in g bzw. ml.
public struct Portion: Codable, Hashable, Sendable {
    public var wort: String
    public var menge: Double
    public init(wort: String, menge: Double) { self.wort = wort; self.menge = menge }

    /// Anzahl am Anfang des Worts („2 Scheiben“ → 2, „1/2 Paprika“ → 0,5), sonst 1.
    public var anzahl: Double {
        let erstes = wort.split(separator: " ").first.map(String.init) ?? ""
        if erstes.contains("/") {
            let t = erstes.split(separator: "/").compactMap { Double($0) }
            if t.count == 2, t[1] > 0 { return t[0] / t[1] }
        }
        return Double(erstes.replacingOccurrences(of: ",", with: ".")) ?? 1
    }

    /// Menge für ein Stück dieser Portion.
    public var mengeJeStueck: Double { menge / max(anzahl, 0.01) }

    /// Das Wort ohne Anzahl und ohne Größenangabe („1 Glas 0,25 l“ → „glas“).
    public var einheitWort: String? {
        let w = Suchtext.woerter(wort).filter { Double($0) == nil && !MengenLeser.massEinheiten.keys.contains($0) }
        return w.first
    }
}

/// Eine Zutat eines zusammengesetzten Gerichts.
public struct Zutat: Codable, Hashable, Sendable {
    public var id: String
    public var menge: Double
}

/// Ein Eintrag der mitgelieferten Nährwerttabelle (je 100 g bzw. ml).
public struct Lebensmittel: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var synonyme: [String]
    public var kategorie: String
    /// `g` oder `ml`
    public var einheit: String
    public var getraenk: Bool
    public var kcal: Double
    public var eiweiss: Double
    public var kh: Double
    public var fett: Double
    public var koffeinMg: Double?
    public var quelle: String
    public var portionen: [Portion]
    /// Nur bei Gerichten: Zutaten in g bzw. ml (Werte sind daraus berechnet).
    public var zutaten: [Zutat]?
    /// Gezielte Rückfrage: `oel` (Gebratenes), `sosse`, `dressing` (Salat).
    public var rueckfrage: String?
    /// Code im Bundeslebensmittelschlüssel, wenn der Eintrag von dort stammt (`werkzeuge/bls/tabelle.py`).
    public var bls: String?

    enum CodingKeys: String, CodingKey {
        case id, name, synonyme, kategorie, einheit, getraenk, kcal, eiweiss, kh, fett
        case koffeinMg = "koffein_mg"
        case quelle, portionen, zutaten, rueckfrage, bls
    }

    public var werte: Naehrwerte100 {
        Naehrwerte100(kcal: kcal, eiweiss: eiweiss, kohlenhydrate: kh, fett: fett, koffeinMg: koffeinMg)
    }

    /// Erste (typische) Portion; ohne Angabe 100 g/ml.
    public var standardPortion: Portion { portionen.first ?? Portion(wort: "100 \(einheit)", menge: 100) }
}

/// Die mitgelieferte Nährwerttabelle (`Naehrwerte.json`, USDA FoodData Central SR Legacy, gemeinfrei).
public struct NaehrwertTabelle: Sendable {
    public var eintraege: [Lebensmittel]
    public var quelle: String
    private var nachId: [String: Int]

    public init(eintraege: [Lebensmittel], quelle: String = "") {
        self.eintraege = eintraege
        self.quelle = quelle
        var n: [String: Int] = [:]
        for (i, e) in eintraege.enumerated() { n[e.id] = i }
        nachId = n
    }

    private struct Datei: Decodable {
        var quelle: String
        var eintraege: [Lebensmittel]
    }

    public init(json: Data) throws {
        let d = try JSONFormat.dekodierer(.knapp).decode(Datei.self, from: json)
        self.init(eintraege: d.eintraege, quelle: d.quelle)
    }

    /// Aus dem App-Bundle; leer, wenn die Datei fehlt.
    public static func ausBundle(_ bundle: Bundle = .main) -> NaehrwertTabelle {
        guard let url = bundle.url(forResource: "Naehrwerte", withExtension: "json"),
              let daten = try? Data(contentsOf: url), let t = try? NaehrwertTabelle(json: daten) else {
            return NaehrwertTabelle(eintraege: [])
        }
        return t
    }

    /// Einmal geladen und geteilt.
    public static let standard: NaehrwertTabelle = ausBundle()

    /// Dieselbe Tabelle ohne die Einträge aus dem Bundeslebensmittelschlüssel (so, wie sie bis K9 war).
    public var ohneBLS: NaehrwertTabelle {
        NaehrwertTabelle(eintraege: eintraege.filter { $0.bls == nil }, quelle: quelle)
    }

    public func eintrag(_ id: String) -> Lebensmittel? { nachId[id].map { eintraege[$0] } }

    /// Eintrag mit genau diesem Namen (Groß-/Kleinschreibung egal), z. B. für Posten im Mengen-Blatt.
    public func eintrag(name: String) -> Lebensmittel? {
        let n = Textform.suche(name)
        return eintraege.first { Textform.suche($0.name) == n }
    }

    public struct Treffer: Sendable, Hashable {
        public var lebensmittel: Lebensmittel
        /// 0…1
        public var guete: Double
    }

    /// Unscharfe Suche über Name und Synonyme, beste zuerst. Nur Treffer ab `mindestens`.
    public func suche(_ text: String, mindestens: Double = 0.5, hoechstens: Int = 10) -> [Treffer] {
        let frage = Suchtext.kernWoerter(text)
        guard !frage.isEmpty else { return [] }
        var aus: [Treffer] = []
        for e in eintraege {
            var beste = Suchtext.guete(frage: frage, kandidat: Suchtext.kernWoerter(e.name))
            for s in e.synonyme where beste < 1 {
                // Synonyme zählen minimal weniger als der Name, damit „Brot“ beim eigentlichen Brot landet.
                beste = max(beste, Suchtext.guete(frage: frage, kandidat: Suchtext.kernWoerter(s)) - 0.01)
            }
            if beste >= mindestens { aus.append(Treffer(lebensmittel: e, guete: beste)) }
        }
        aus.sort { $0.guete != $1.guete ? $0.guete > $1.guete : $0.lebensmittel.name.count < $1.lebensmittel.name.count }
        return Array(aus.prefix(hoechstens))
    }

    /// Bester Treffer, wenn er gut genug ist.
    public func besterTreffer(_ text: String, mindestens: Double = 0.6) -> Treffer? {
        suche(text, mindestens: mindestens, hoechstens: 1).first
    }

    /// Werte eines Gerichts ohne Zutaten der genannten Kategorien („ohne Soße“). `nil`, wenn das Gericht keine
    /// solchen Zutaten hat. Liefert Werte je 100 g und die neue Menge der Standardportion.
    public func gericht(_ e: Lebensmittel, ohneKategorien: Set<String>) -> (werte: Naehrwerte100, faktorMenge: Double)? {
        guard let zutaten = e.zutaten, !zutaten.isEmpty else { return nil }
        let teile = zutaten.compactMap { z in eintrag(z.id).map { ($0, z.menge) } }
        let bleiben = teile.filter { !ohneKategorien.contains($0.0.kategorie) }
        guard bleiben.count < teile.count, !bleiben.isEmpty else { return nil }
        let summeAlt = teile.reduce(0) { $0 + $1.1 }
        let summe = bleiben.reduce(0) { $0 + $1.1 }
        func s(_ k: KeyPath<Lebensmittel, Double>) -> Double {
            bleiben.reduce(0) { $0 + $1.0[keyPath: k] * $1.1 / 100 } * 100 / summe
        }
        let koffein = bleiben.reduce(0) { $0 + ($1.0.koffeinMg ?? 0) * $1.1 / 100 } * 100 / summe
        return (Naehrwerte100(kcal: s(\.kcal), eiweiss: s(\.eiweiss), kohlenhydrate: s(\.kh), fett: s(\.fett),
                              koffeinMg: koffein > 0 ? koffein : nil), summe / summeAlt)
    }
}

/// Wörter für die Suche (Form `Textform.suche`).
public enum Suchtext {
    static let fuellwoerter: Set<String> = ["mit", "und", "der", "die", "das", "den", "dem", "ein", "eine", "einen",
                                            "einem", "einer", "von", "vom", "zum", "zur", "am", "an", "im", "in",
                                            "auf", "dazu", "plus", "noch", "etwas", "bisschen", "aus", "nach", "art"]

    /// Wörter des normierten Texts (Satzzeichen am Rand entfernt).
    public static func woerter(_ text: String) -> [String] {
        Textform.suche(text).split(separator: " ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",.")) }
            .filter { !$0.isEmpty }
    }

    /// Wörter ohne Füllwörter und ohne reine Zahlen.
    public static func kernWoerter(_ text: String) -> [String] {
        woerter(text).filter { !fuellwoerter.contains($0) && Double($0.replacingOccurrences(of: ",", with: ".")) == nil }
    }

    /// Zwei Wörter gelten als gleich, wenn sie gleich sind oder sich nur in einer Plural-/Beugungsendung
    /// unterscheiden („Banane“/„Bananen“, „Scheibe“/„Scheiben“, „Ei“/„Eier“).
    public static func gleich(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let (k, l) = a.count <= b.count ? (a, b) : (b, a)
        guard l.hasPrefix(k), k.count >= 2 else { return false }
        let rest = String(l.dropFirst(k.count))
        // Kurze Wörter nur mit „-er“ („Ei“/„Eier“), sonst würde „Eis“ zum „Ei“.
        if k.count < 4 && rest != "er" { return false }
        return ["n", "en", "e", "s", "er", "es", "r"].contains(rest)
    }

    /// Güte 0…1 zwischen den Wörtern einer Anfrage und eines Kandidaten.
    public static func guete(frage: [String], kandidat: [String]) -> Double {
        guard !frage.isEmpty, !kandidat.isEmpty else { return 0 }
        let kandidatGefunden = kandidat.filter { k in frage.contains { gleich($0, k) } }.count
        let frageGefunden = frage.filter { f in kandidat.contains { gleich(f, $0) } }.count
        if kandidatGefunden == kandidat.count && frageGefunden == frage.count { return 1 }
        if kandidatGefunden == kandidat.count {
            // Anfrage enthält den Kandidaten ganz („Cola Zero 0,5 groß“ ⊇ „Cola Zero“).
            return 0.6 + 0.35 * Double(kandidat.count) / Double(frage.count)
        }
        if frageGefunden == frage.count {
            // Kandidat enthält die Anfrage ganz („yfood Happy Banana“ ⊆ „yfood Happy Banana Drink“).
            return 0.55 + 0.4 * Double(frage.count) / Double(kandidat.count)
        }
        let gemeinsam = Double(min(kandidatGefunden, frageGefunden))
        return 0.5 * gemeinsam / Double(Set(frage).union(kandidat).count)
    }
}
