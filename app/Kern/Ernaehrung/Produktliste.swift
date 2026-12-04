import Foundation

/// Ein verpacktes Produkt der eigenen Produktliste (Werte je 100 g bzw. 100 ml).
/// Gegenstück zu `produkte.csv` am Mac (`zentrale/produkt.py`).
public struct ProduktEintrag: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var marke: String
    public var name: String
    public var sorte: String?
    /// Andere Schreibweisen der Marke („Elite Sports Nutrition“ für ESN).
    public var markenAlias: [String]?
    public var ean: String?
    /// `g` oder `ml`
    public var einheit: String
    public var kcal: Double
    public var eiweiss: Double
    public var kh: Double
    public var fett: Double
    public var zucker: Double?
    public var koffeinMg: Double?
    /// Inhalt einer Packung in g bzw. ml (500 bei yfood).
    public var packung: Double?
    /// Art des Produkts in den Kategorien der Nährwerttabelle (`sosse`, `beilage`, `gericht`, `fleisch`, `suess` …),
    /// bei Restaurant-Produkten gesetzt: Erkennt das Modell eine „Soße“, stehen nur die Soßen zur Auswahl.
    public var kategorie: String?
    /// Woher die Werte stammen (Herstellerseite, Open Food Facts mit EAN, Etikett auf dem Foto, Nutzer).
    public var quelle: String
    /// `JJJJ-MM-TT`
    public var geprueftAm: String?
    /// Werte nicht belegt (Nutzereintrag einer Nährwert-Seite oder Schätzung): Das Ergebnis gilt höchstens als
    /// mittel sicher. Entscheid 27.11.: lieber unbestätigte Werte für den Bäcker als Durchschnittsware aus der Tabelle.
    public var unbestaetigt: Bool?

    public init(id: String? = nil, marke: String, name: String, sorte: String? = nil, markenAlias: [String]? = nil,
                ean: String? = nil, einheit: String, kcal: Double, eiweiss: Double, kh: Double, fett: Double,
                zucker: Double? = nil, koffeinMg: Double? = nil, packung: Double? = nil, kategorie: String? = nil,
                quelle: String, geprueftAm: String? = nil, unbestaetigt: Bool? = nil) {
        self.unbestaetigt = unbestaetigt
        self.marke = marke; self.name = name; self.sorte = sorte; self.markenAlias = markenAlias; self.ean = ean
        self.einheit = einheit; self.kcal = kcal; self.eiweiss = eiweiss; self.kh = kh; self.fett = fett
        self.zucker = zucker; self.koffeinMg = koffeinMg; self.packung = packung; self.kategorie = kategorie
        self.quelle = quelle
        self.geprueftAm = geprueftAm
        self.id = id ?? ProduktEintrag.schluessel(marke: marke, name: name, sorte: sorte)
    }

    enum CodingKeys: String, CodingKey {
        case id, marke, name, sorte
        case markenAlias = "marken_alias"
        case ean, einheit, kcal, eiweiss, kh, fett, zucker
        case koffeinMg = "koffein_mg"
        case packung, kategorie, quelle
        case geprueftAm = "geprueft_am"
        case unbestaetigt
    }

    public static func schluessel(marke: String, name: String, sorte: String?) -> String {
        Suchtext.woerter([marke, name, sorte ?? ""].joined(separator: " ")).joined(separator: "-")
    }

    /// „yfood Happy Banana Drink“
    public var anzeigeName: String {
        let teile = [marke, name, sorte ?? ""].filter { !$0.isEmpty }
        // Marke nicht doppeln, wenn sie schon im Namen steht („Coca-Cola Original“).
        if Textform.suche(name).contains(Textform.suche(marke)) { return [name, sorte ?? ""].filter { !$0.isEmpty }.joined(separator: " ") }
        return teile.joined(separator: " ")
    }

    public var istGetraenk: Bool { einheit == "ml" }

    public var werte: Naehrwerte100 {
        Naehrwerte100(kcal: kcal, eiweiss: eiweiss, kohlenhydrate: kh, fett: fett, koffeinMg: koffeinMg)
    }

    /// Portionen für das Mengen-Blatt.
    public var portionen: [Portion] {
        var p: [Portion] = []
        if let pk = packung, pk > 0 {
            let wort = einheit == "ml" ? "1 Flasche \(ProduktEintrag.mengeText(pk, einheit))"
                                       : "1 Packung \(ProduktEintrag.mengeText(pk, einheit))"
            p.append(Portion(wort: wort, menge: pk))
            if pk >= 200 { p.append(Portion(wort: "1/2 \(einheit == "ml" ? "Flasche" : "Packung")", menge: pk / 2)) }
        }
        p.append(Portion(wort: "100 \(einheit)", menge: 100))
        return p
    }

    static func mengeText(_ m: Double, _ einheit: String) -> String {
        if einheit == "ml" && m >= 1000 { return "\(Naehrwerte100.runde(m / 1000, 2)) l".replacingOccurrences(of: ".", with: ",") }
        if einheit == "ml" && m >= 100 { return "\(Naehrwerte100.runde(m / 1000, 2)) l".replacingOccurrences(of: ".", with: ",") }
        return "\(Int(m.rounded())) \(einheit)"
    }

    /// Wörter, unter denen das Produkt gefunden wird (mit und ohne Marke, auch über Marken-Alias).
    var suchVarianten: [[String]] {
        var v: [[String]] = []
        for m in [marke] + (markenAlias ?? []) {
            v.append(Suchtext.kernWoerter([m, name, sorte ?? ""].joined(separator: " ")))
        }
        return v
    }
}

/// Die eigene Produktliste der App (`Ablageort.produkteDatei`), ergänzt um einen mitgelieferten Grundstock.
public struct Produktliste: Sendable, Equatable {
    public var eintraege: [ProduktEintrag]

    public init(eintraege: [ProduktEintrag]) { self.eintraege = eintraege }

    /// Grundstock plus gespeicherte Einträge (gespeicherte gewinnen bei gleicher id oder EAN).
    public static func mitGrundstock(_ eigene: [ProduktEintrag]) -> Produktliste {
        var l = Produktliste(eintraege: grundstock)
        for e in eigene { l.merken(e) }
        return l
    }

    public func zuEAN(_ ean: String) -> ProduktEintrag? {
        let e = ean.trimmingCharacters(in: .whitespaces)
        guard !e.isEmpty else { return nil }
        return eintraege.first { $0.ean == e || ($0.ean.map { ProduktEintrag.gleicheEAN($0, e) } ?? false) }
    }

    public struct Treffer: Sendable, Hashable {
        public var produkt: ProduktEintrag
        public var guete: Double
    }

    /// Alle Produkte einer Marke bzw. eines Restaurants („McDonald's“, auch „Mc Donalds“).
    public func vonMarke(_ marke: String) -> [ProduktEintrag] {
        let m = Textform.suche(marke).replacingOccurrences(of: " ", with: "")
        guard !m.isEmpty else { return [] }
        // Eigene Liste zuerst, dann die eingebauten Restaurant-Produkte (nur über die Marke erreichbar, damit eine
        // Notiz „Cola“ zu Hause nicht zum McDonald's-Becher wird).
        let eigene = Set(eintraege.map { Textform.suche($0.anzeigeName) })
        return (eintraege + Self.restaurants.filter { !eigene.contains(Textform.suche($0.anzeigeName)) }).filter { p in
            ([p.marke] + (p.markenAlias ?? [])).contains { Textform.suche($0).replacingOccurrences(of: " ", with: "") == m }
        }
    }

    /// Unscharfe Suche über Marke, Name und Sorte.
    public func suche(_ text: String, mindestens: Double = 0.5) -> [Treffer] {
        let frage = Suchtext.kernWoerter(text)
        guard !frage.isEmpty else { return [] }
        var aus: [Treffer] = []
        for p in eintraege {
            let g = p.suchVarianten.map { Suchtext.guete(frage: frage, kandidat: $0) }.max() ?? 0
            if g >= mindestens { aus.append(Treffer(produkt: p, guete: g)) }
        }
        return aus.sorted { $0.guete > $1.guete }
    }

    public func besterTreffer(_ text: String, mindestens: Double = 0.7) -> Treffer? {
        suche(text, mindestens: mindestens).first
    }

    /// Eintragen oder ersetzen (gleiche id oder gleiche EAN).
    public mutating func merken(_ p: ProduktEintrag) {
        eintraege.removeAll { $0.id == p.id || (p.ean != nil && $0.ean != nil && ProduktEintrag.gleicheEAN($0.ean!, p.ean!)) }
        eintraege.append(p)
        eintraege.sort { ($0.marke.lowercased(), $0.name.lowercased()) < ($1.marke.lowercased(), $1.name.lowercased()) }
    }

    public mutating func entfernen(id: String) { eintraege.removeAll { $0.id == id } }

    // MARK: Datei

    struct Datei: Codable {
        var vertrag: Int = 1
        var produkte: [ProduktEintrag]
    }

    /// Nur die Einträge, die nicht unverändert aus dem Grundstock stammen.
    public var eigene: [ProduktEintrag] {
        let basis = Set(Produktliste.grundstock)
        return eintraege.filter { !basis.contains($0) }
    }

    public func json() throws -> Data {
        try JSONFormat.kodierer(.geraet).encode(Datei(produkte: eigene))
    }

    public static func aus(json: Data) throws -> Produktliste {
        mitGrundstock(try JSONFormat.dekodierer(.geraet).decode(Datei.self, from: json).produkte)
    }

    /// Lädt die Liste (fehlt die Datei: nur Grundstock).
    public static func laden(_ ort: Ablageort) -> Produktliste {
        guard Dateien.existiert(ort.produkteDatei), let d = try? Dateien.koordiniertLesen(ort.produkteDatei),
              let l = try? aus(json: d) else { return mitGrundstock([]) }
        return l
    }

    public func speichern(_ ort: Ablageort) throws {
        try Dateien.koordiniertSchreiben(try json(), nach: ort.produkteDatei)
    }
}

extension ProduktEintrag {
    /// EAN-13 und UPC-A (12 Stellen) mit führender Null gelten als gleich.
    static func gleicheEAN(_ a: String, _ b: String) -> Bool {
        let x = a.drop { $0 == "0" }, y = b.drop { $0 == "0" }
        return !x.isEmpty && x == y
    }
}

extension Produktliste {
    /// Mitgelieferter Grundstock: nur Produkte, deren Werte belegt sind (Herstellerseite oder Open Food Facts mit
    /// EAN, geprüft 18.–26.11.2026, aus einer eigenen Produktliste).
    public static let grundstock: [ProduktEintrag] = [
        ProduktEintrag(marke: "yfood", name: "Happy Banana", sorte: "Drink", einheit: "ml", kcal: 100, eiweiss: 6.0,
                       kh: 7.2, fett: 4.8, zucker: 4.7, packung: 500,
                       quelle: "yfood.com Produktseite (Herstellertabelle)", geprueftAm: "2026-11-18"),
        ProduktEintrag(marke: "yfood", name: "Smooth Vanilla", sorte: "Drink", einheit: "ml", kcal: 100, eiweiss: 6.0,
                       kh: 7.2, fett: 4.9, zucker: 4.6, packung: 500,
                       quelle: "yfood.com Produktseite (Herstellertabelle)", geprueftAm: "2026-11-18"),
        ProduktEintrag(marke: "yfood", name: "Cold Brew Coffee", sorte: "Drink", einheit: "ml", kcal: 100, eiweiss: 6.0,
                       kh: 8.1, fett: 4.4, zucker: 4.6, koffeinMg: 20, packung: 500,
                       quelle: "yfood.com Produktseite (Herstellertabelle); Koffein 20 mg/100 ml laut Etikett "
                           + "(Händlerseiten, 2.12.; F35)", geprueftAm: "2026-11-18"),
        ProduktEintrag(marke: "yfood", name: "Fresh Berry", sorte: "Drink", einheit: "ml", kcal: 100, eiweiss: 6.0,
                       kh: 7.4, fett: 4.8, zucker: 4.6, packung: 500,
                       quelle: "yfood.com Produktseite (drink-fresh-berry-de)", geprueftAm: "2026-11-25"),
        ProduktEintrag(marke: "yfood", name: "Fruity Mango", sorte: "Drink", einheit: "ml", kcal: 100, eiweiss: 5.3,
                       kh: 7.9, fett: 4.9, zucker: 4.6, packung: 500,
                       quelle: "yfood.com Produktseite (drink-fruity-mango-de)", geprueftAm: "2026-11-24"),
        ProduktEintrag(marke: "yfood", name: "Fruity Strawberry", sorte: "Drink", einheit: "ml", kcal: 100, eiweiss: 5.3,
                       kh: 7.7, fett: 4.9, zucker: 4.4, packung: 500,
                       quelle: "yfood.com Produktseite (drink-fruity-strawberry-de)", geprueftAm: "2026-11-25"),
        ProduktEintrag(marke: "yfood", name: "Vegan Berry", sorte: "Drink", einheit: "ml", kcal: 100, eiweiss: 5.5,
                       kh: 5.9, fett: 5.4, zucker: 0.31, packung: 500,
                       quelle: "yfood.com Produktseite (drink-vegan-berry)", geprueftAm: "2026-11-25"),
        ProduktEintrag(marke: "yfood", name: "Vegan Choco", sorte: "Drink", einheit: "ml", kcal: 100, eiweiss: 5.5,
                       kh: 5.5, fett: 5.5, zucker: 0.31, packung: 500,
                       quelle: "yfood.com Produktseite (drink-vegan-choco)", geprueftAm: "2026-11-25"),
        ProduktEintrag(marke: "yfood", name: "Fudge Brownie", sorte: "Drink", einheit: "ml", kcal: 100, eiweiss: 6.0,
                       kh: 7.4, fett: 4.6, zucker: 4.5, packung: 500,
                       quelle: "yfood.com Produktseite (drink-fudge-brownie-de)", geprueftAm: "2026-11-28"),
        ProduktEintrag(marke: "yfood", name: "Classic Choco", sorte: "Drink", einheit: "ml", kcal: 100, eiweiss: 6.7,
                       kh: 7.2, fett: 4.5, zucker: 4.4, packung: 500,
                       quelle: "shop-apotheke.com (Herstellerangaben; yfood.com nicht erreichbar, Open Food Facts: 6,0 E / 7,4 KH / 4,8 F)",
                       geprueftAm: "2026-11-28"),
        ProduktEintrag(marke: "ESN", name: "Isoclear Whey Protein Isolate", sorte: "Pulver",
                       markenAlias: ["Elite Sports Nutrition"], ean: "4250519652825", einheit: "g", kcal: 343,
                       eiweiss: 76.7, kh: 2.33, fett: 0, zucker: 1.67, packung: 30,
                       quelle: "Open Food Facts (Isoclear Green Apple, EAN 4250519652825; Sorten fast gleich); Packung = Portion 30 g",
                       geprueftAm: "2026-11-26"),
        ProduktEintrag(marke: "Paulaner", name: "Spezi Zero", ean: "4066600204404", einheit: "ml", kcal: 1, eiweiss: 0,
                       kh: 0.5, fett: 0, zucker: 0.5, koffeinMg: 6, packung: 500,
                       quelle: "Open Food Facts (EAN 4066600204404); Koffein 6 mg/100 ml Richtwert Paulaner Spezi",
                       geprueftAm: "2026-11-26"),
        ProduktEintrag(marke: "Red Bull", name: "Orange Edition", ean: "90424878", einheit: "ml", kcal: 45, eiweiss: 0,
                       kh: 11, fett: 0, zucker: 11, koffeinMg: 32, packung: 250,
                       quelle: "Open Food Facts (EAN 90424878)", geprueftAm: "2026-11-26"),
        ProduktEintrag(marke: "Coca-Cola", name: "Coca-Cola Original", einheit: "ml", kcal: 42, eiweiss: 0, kh: 10.6,
                       fett: 0, zucker: 10.6, koffeinMg: 10, packung: 330,
                       quelle: "Open Food Facts (Coca-Cola Classic); Koffein 10 mg/100 ml Richtwert", geprueftAm: "2026-11-21"),
        ProduktEintrag(marke: "Haydi", name: "Ayran", ean: "4099936000839", einheit: "ml", kcal: 38, eiweiss: 2.0,
                       kh: 2.6, fett: 2.0, zucker: 2.6, packung: 250,
                       quelle: "Open Food Facts (EAN 4099936000839)", geprueftAm: "2026-11-22"),
        ProduktEintrag(marke: "Körfez", name: "Ayran", ean: "4008534040000", einheit: "ml", kcal: 34, eiweiss: 1.7,
                       kh: 2.6, fett: 1.9, zucker: 2.6, packung: 500,
                       quelle: "Nährwerttabelle auf der Packung (Foto 2026-11-21)", geprueftAm: "2026-11-21"),
        ProduktEintrag(marke: "Bürger", name: "Gemüse Maultaschen", einheit: "g", kcal: 178, eiweiss: 6.9, kh: 27,
                       fett: 4.1, zucker: 2.6, packung: 360,
                       quelle: "Herstellerseite buerger.de/produkte/gemuese-maultaschen-360g", geprueftAm: "2026-11-25"),
        ProduktEintrag(marke: "true fruits", name: "Smoothie green", sorte: "Matcha Ingwer", einheit: "ml", kcal: 54,
                       eiweiss: 0.7, kh: 12, fett: 0.2, zucker: 9, koffeinMg: 3, packung: 250,
                       quelle: "true-fruits.com (Herstellertabelle); Koffein geschätzt aus 0,1 % Matcha",
                       geprueftAm: "2026-11-24"),
    ]
}
