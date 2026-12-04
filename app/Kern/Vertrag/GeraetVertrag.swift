import Foundation

// Vertrag 1.28 (2026-11-26): Consumer-Fassung „Scotty ohne Claude“.
// Gemeinsame Typen aller Bausteine (Essen, Texte, Tagesstand, Erinnerungen, Tresor). Nur die Hauptsitzung ändert
// diese Datei. Siehe docs/CONSUMER.md und docs/CONSUMER-BAU.md.

/// Wie Scotty betrieben wird.
/// - `allein`: Standard. Alles bleibt auf dem iPhone, die App wertet selbst aus und schreibt `Stand/stand.json` selbst.
/// - `tresor`: wie `allein`, zusätzlich verschlüsselte Kopie in einem vom Nutzer gewählten Ordner für Sicherung,
///   zweites Gerät und eine eigene KI (über `scotty-tresor`).
public enum Betriebsart: String, Codable, CaseIterable, Sendable, Identifiable {
    case allein, tresor
    public var id: String { rawValue }

    public var titel: String {
        switch self {
        case .allein: "Nur auf diesem iPhone"
        case .tresor: "Mit verschlüsseltem Tresor"
        }
    }
}

/// Woher ein Nährwert stammt. Reihenfolge = Vertrauen (oben am höchsten).
public enum NaehrwertQuelle: String, Codable, Sendable, CaseIterable {
    /// Vom Nutzer eingetippt bzw. bestätigt.
    case nutzer
    /// Nährwerttabelle auf dem Foto gelesen.
    case etikett
    /// Strichcode → Produktliste oder Open Food Facts.
    case strichcode
    /// Eigene Produktliste (früher gemerkt).
    case produktliste
    /// Mitgelieferte Nährwerttabelle (je 100 g).
    case tabelle
    /// Nur geschätzt (letzter Ausweg, Sicherheit niedrig).
    case schaetzung
    /// Von Claude (Kontrolle jedes Fotos, nur mit Einwilligung). Unsicher nur, wenn Claude es selbst sagt.
    case claude
}

/// Welchen Weg die Auswertung auf dem Gerät genommen hat.
public enum GeraetWeg: String, Codable, Sendable, CaseIterable {
    case strichcode, etikett, bestandteile, text, keiner
}

/// Ein Posten (Lebensmittel oder Getränk) mit Menge und Nährwerten für genau diese Menge.
public struct GeraetPosten: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// Menge in Gramm bzw. Milliliter (`einheit`).
    public var menge: Double?
    public var einheit: String
    public var kcal: Double?
    public var eiweissG: Double?
    public var kohlenhydrateG: Double?
    public var fettG: Double?
    public var koffeinMg: Double?
    /// Getränk (zählt zum Trinken)?
    public var istGetraenk: Bool
    public var quelle: NaehrwertQuelle
    /// Wie sicher Erkennung und Menge dieses Teils sind: 0 niedrig, 1 mittel, 2 hoch (`nil` = unbekannt).
    public var sicherheit: Int?

    /// Unsicher (oranges Ausrufezeichen): niedrige Sicherheit oder nur geschätzt.
    public var istUnsicher: Bool { quelle != .nutzer && ((sicherheit ?? 1) == 0 || quelle == .schaetzung) }

    public init(id: String = UUID().uuidString.lowercased(), name: String, menge: Double?, einheit: String = "g",
                kcal: Double?, eiweissG: Double? = nil, kohlenhydrateG: Double? = nil, fettG: Double? = nil,
                koffeinMg: Double? = nil, istGetraenk: Bool = false, quelle: NaehrwertQuelle) {
        self.id = id; self.name = name; self.menge = menge; self.einheit = einheit; self.kcal = kcal
        self.eiweissG = eiweissG; self.kohlenhydrateG = kohlenhydrateG; self.fettG = fettG
        self.koffeinMg = koffeinMg; self.istGetraenk = istGetraenk; self.quelle = quelle
    }

    enum CodingKeys: String, CodingKey {
        case id, name, menge, einheit, kcal
        case eiweissG = "eiweiss_g"
        case kohlenhydrateG = "kohlenhydrate_g"
        case fettG = "fett_g"
        case koffeinMg = "koffein_mg"
        case istGetraenk = "ist_getraenk"
        case quelle, sicherheit
    }
}

/// Befinden aus einem Text („Bauchweh“, „total müde“).
public struct BefindenAngabe: Codable, Hashable, Sendable {
    /// `durchfall`, `bauchschmerzen`, `blaehungen`, `uebelkeit`, `sodbrennen`, `verstopfung`, `muede`,
    /// `kopfschmerzen`, `energie_gut`, `krank` oder ein kurzes eigenes Wort.
    public var art: String
    /// 1 leicht, 2 mittel, 3 stark; `nil` = unbekannt.
    public var staerke: Int?
    public init(art: String, staerke: Int?) { self.art = art; self.staerke = staerke }
}

/// Auswertung eines Eintrags auf dem Gerät: `Geraet/eintraege/<id>.json` (schreibt nur die App, in jeder Betriebsart).
public struct GeraetAuswertung: Codable, Hashable, Sendable {
    public var vertrag: Int = 1
    public var eintragId: String
    /// Revision des Eintrags, für die ausgewertet wurde.
    public var revision: Int
    public var erzeugt: Date
    public var art: Art
    public var weg: GeraetWeg
    public var posten: [GeraetPosten]
    /// `hoch` | `mittel` | `niedrig`
    public var sicherheit: String
    /// Kurzer Satz, was erkannt wurde (für die Anzeige „Ergebnis“).
    public var beschreibung: String
    /// Hat der Nutzer die Mengen bestätigt?
    public var mengeBestaetigt: Bool
    public var befinden: BefindenAngabe?
    /// Dauer bei Text-Trainings („Laufband 10 min“).
    public var trainingDauerMin: Int?
    /// z. B. „SystemLanguageModel iOS 27.2“ bzw. „ohne Modell“.
    public var modell: String
    public var sekunden: Double
    /// Notiz des Eintrags, mit der ausgewertet wurde (ändert sie sich, wird neu ausgewertet, auch nach bestätigter Menge).
    public var notiz: String?
    /// Teile der übrigen Fotos derselben Mahlzeit, mit denen ausgewertet wurde (ändern sie sich, wird neu bewertet).
    public var umfeld: [String]?
    /// Notiz zur ganzen Mahlzeit, mit der ausgewertet wurde.
    public var mahlzeitNotiz: String?
    /// Kontrolle durch Claude: Dann stehen Claudes Posten in `posten`, die des iPhones in `claude.iphonePosten`.
    public var claude: ClaudePruefung?

    public init(eintragId: String, revision: Int, erzeugt: Date = Zeitgeber.jetzt, art: Art, weg: GeraetWeg,
                posten: [GeraetPosten], sicherheit: String, beschreibung: String, mengeBestaetigt: Bool = false,
                befinden: BefindenAngabe? = nil, trainingDauerMin: Int? = nil, modell: String, sekunden: Double) {
        self.eintragId = eintragId; self.revision = revision; self.erzeugt = erzeugt; self.art = art; self.weg = weg
        self.posten = posten; self.sicherheit = sicherheit; self.beschreibung = beschreibung
        self.mengeBestaetigt = mengeBestaetigt; self.befinden = befinden; self.trainingDauerMin = trainingDauerMin
        self.modell = modell; self.sekunden = sekunden
    }

    public var kcal: Double { posten.compactMap(\.kcal).reduce(0, +) }

    enum CodingKeys: String, CodingKey {
        case vertrag
        case eintragId = "eintrag_id"
        case revision, erzeugt, art, weg, posten, sicherheit, beschreibung
        case mengeBestaetigt = "menge_bestaetigt"
        case befinden
        case trainingDauerMin = "training_dauer_min"
        case modell, sekunden, notiz, umfeld
        case mahlzeitNotiz = "mahlzeit_notiz"
        case claude
    }
}

/// Was Claude zu einem Eintrag gesagt hat. Beide Werte bleiben gespeichert: Claudes Posten gelten im Tag, die des
/// iPhones stehen hier (für den Vergleich und die Durchsicht am Mac).
public struct ClaudePruefung: Codable, Hashable, Sendable {
    /// Antwortendes Modell, z. B. „claude-sonnet-5-5“.
    public var modell: String
    public var erzeugt: Date
    /// Revision des Eintrags, die Claude gesehen hat.
    public var revision: Int
    public var sekunden: Double
    /// Claudes Satz, was zu sehen ist.
    public var beschreibung: String
    /// Was das iPhone vorher erkannt hatte.
    public var iphonePosten: [GeraetPosten]
    public var iphoneBeschreibung: String
    /// Spanne, in der der wahre Wert laut Claude zu 80 % liegt.
    public var kcalVon: Double
    public var kcalBis: Double
    /// Claudes eigene Einschätzung, 1 (kaum zu erkennen) bis 5 (bekanntes Produkt, Menge klar).
    public var stufe: Int
    /// Ein Satz, was unklar ist.
    public var grund: String
    /// Ausrufezeichen: Claude ist sich ganz unsicher (`ClaudeKontrolle.istUnsicher`).
    public var unsicher: Bool
    /// Der Nutzer hat „Passt“ getippt.
    public var geprueft: Bool = false
    /// Posten, die Claude einem schon bekannten Produkt zugeordnet hat (Namen; fehlt = keiner).
    public var bekannt: [String]?
    /// Posten, die Claude auf einem früheren Foto derselben Mahlzeit schon gezählt sah und darum hier weggelassen hat
    /// (Schritt „Was ist neu?“, 29.11.). „Neu, zählen“ in der Durchsicht holt sie zurück. Fehlt = nichts weggelassen.
    public var weggelassen: [GeraetPosten]?
    /// Wie sicher Claude bei „schon gezählt“ war (1 bis 5); fehlt = Schritt lief nicht.
    public var neuStufe: Int?
    /// Uhrzeit des früheren Fotos, auf dem das Weggelassene zu sehen war (für die Frage in der Durchsicht).
    public var schonAuf: Date?

    public init(modell: String, erzeugt: Date, revision: Int, sekunden: Double, beschreibung: String,
                iphonePosten: [GeraetPosten], iphoneBeschreibung: String, kcalVon: Double, kcalBis: Double,
                stufe: Int, grund: String, unsicher: Bool) {
        self.modell = modell; self.erzeugt = erzeugt; self.revision = revision; self.sekunden = sekunden
        self.beschreibung = beschreibung; self.iphonePosten = iphonePosten; self.iphoneBeschreibung = iphoneBeschreibung
        self.kcalVon = kcalVon; self.kcalBis = kcalBis; self.stufe = stufe; self.grund = grund; self.unsicher = unsicher
    }

    public var iphoneKcal: Double { iphonePosten.compactMap(\.kcal).reduce(0, +) }

    enum CodingKeys: String, CodingKey {
        case modell, erzeugt, revision, sekunden, beschreibung
        case iphonePosten = "iphone_posten"
        case iphoneBeschreibung = "iphone_beschreibung"
        case kcalVon = "kcal_von"
        case kcalBis = "kcal_bis"
        case stufe, grund, unsicher, geprueft, bekannt, weggelassen
        case neuStufe = "neu_stufe"
        case schonAuf = "schon_auf"
    }
}

/// Rückmeldung einer eigenen KI (z. B. Claude über `scotty-tresor`): `Rueckmeldung/<name>.json`.
/// Schreibt nur die externe KI; die App liest und übernimmt (Schalter „Änderungen von außen immer übernehmen“)
/// oder zeigt sie als Vorschlag.
public struct Rueckmeldung: Codable, Hashable, Sendable {
    public var vertrag: Int = 1
    public var erzeugt: Date
    /// z. B. „Claude“.
    public var quelle: String
    public var eintraege: [RueckmeldungEintrag]
    /// Optional: Satz für „Von Scotty“ (ersetzt die Notiz der App für diesen Tag).
    public var scottyNotiz: String?
    /// Tag von Scottys Notiz (`JJJJ-MM-TT`).
    public var datum: String?

    public init(erzeugt: Date = Zeitgeber.jetzt, quelle: String, eintraege: [RueckmeldungEintrag], scottyNotiz: String? = nil,
                datum: String? = nil) {
        self.erzeugt = erzeugt; self.quelle = quelle; self.eintraege = eintraege
        self.scottyNotiz = scottyNotiz; self.datum = datum
    }

    enum CodingKeys: String, CodingKey {
        case vertrag, erzeugt, quelle, eintraege
        case scottyNotiz = "scotty_notiz"
        case datum
    }
}

public struct RueckmeldungEintrag: Codable, Hashable, Sendable {
    public var eintragId: String
    /// Revision, die die KI gesehen hat (`nil` = egal).
    public var revision: Int?
    public var art: Art?
    public var posten: [GeraetPosten]?
    /// Kurzer Satz fürs Ergebnis.
    public var ergebnis: String?

    public init(eintragId: String, revision: Int? = nil, art: Art? = nil, posten: [GeraetPosten]? = nil,
                ergebnis: String? = nil) {
        self.eintragId = eintragId; self.revision = revision; self.art = art; self.posten = posten
        self.ergebnis = ergebnis
    }

    enum CodingKeys: String, CodingKey {
        case eintragId = "eintrag_id"
        case revision, art, posten, ergebnis
    }
}

extension Ablageort {
    /// Vertrag 1.28: Auswertungen der App je Eintrag.
    public var geraetOrdner: URL { documents.appendingPathComponent("Geraet", isDirectory: true) }
    public var geraetEintraegeOrdner: URL { geraetOrdner.appendingPathComponent("eintraege", isDirectory: true) }
    public func geraetDatei(_ id: String) -> URL { geraetEintraegeOrdner.appendingPathComponent("\(id).json") }
    /// Vertrag 1.28: eigene Produktliste der App (je 100 g/ml).
    public var produkteDatei: URL { geraetOrdner.appendingPathComponent("produkte.json") }
    /// Vertrag 1.28: Rückmeldungen einer eigenen KI.
    public var rueckmeldungOrdner: URL { documents.appendingPathComponent("Rueckmeldung", isDirectory: true) }
    /// Vertrag 1.28: angenommene Vorschläge (ids), wenn „immer übernehmen“ aus ist.
    public var angenommenDatei: URL { geraetOrdner.appendingPathComponent("angenommen.json") }
}
