import Foundation

/// Wer die App benutzt und was er erreichen will. Daraus leitet Scotty die Tageswerte ab (`ZielRechnung`).
///
/// Solange kein Hauptziel gewählt ist, gelten weiter die Ziele aus `stand.json` (schreibt der Mac) – wer nichts
/// einstellt, für den ändert sich nichts. Liegt in den lokalen Einstellungen und zusätzlich als
/// `Profil/profil.json` im Ablageort (Vertrag 1.23), damit die Auswertung am Mac dieselben Ziele kennt.
public struct Profil: Codable, Hashable, Sendable {
    /// Die Richtung fürs Essen. Genau eins.
    public enum Hauptziel: String, Codable, CaseIterable, Sendable {
        case aufbauen, abnehmen, halten

        public var titel: String {
            switch self {
            case .aufbauen: "Muskeln aufbauen"
            case .abnehmen: "Fett verlieren"
            case .halten: "Gewicht halten"
            }
        }

        public var text: String {
            switch self {
            case .aufbauen: "Kalorien etwas über deinem Verbrauch, viel Eiweiß"
            case .abnehmen: "Kalorien etwas unter deinem Verbrauch, Muskeln halten"
            case .halten: "Kalorien auf Höhe deines Verbrauchs"
            }
        }
    }

    /// Was zusätzlich zählt. Beliebig viele.
    public enum Nebenziel: String, Codable, CaseIterable, Sendable {
        case uebung, energie, schlaf

        /// Was zur Wahl steht: alle drei. „Mehr Energie“ und „Besser schlafen“ geben je eine Karte mit Tipp im
        /// Wochenrückblick (`WochenKarten.schlafKarte`/`energieKarte`).
        public static var waehlbar: [Nebenziel] { allCases }

        public var titel: String {
            switch self {
            case .uebung: "Eine Übung schaffen"
            case .energie: "Mehr Energie"
            case .schlaf: "Besser schlafen"
            }
        }

        public var text: String {
            switch self {
            case .uebung: "zum Beispiel ein Klimmzug oder 100 kg Bankdrücken"
            case .energie: "ein Tipp je Woche zu Schlaf, Trinken und Koffein"
            case .schlaf: "ein Tipp je Woche zu Schlafdauer und festen Zeiten"
            }
        }
    }

    public enum Geschlecht: String, Codable, CaseIterable, Sendable {
        case weiblich, maennlich
        case keineAngabe = "keine_angabe"

        public var titel: String {
            switch self {
            case .weiblich: "weiblich"
            case .maennlich: "männlich"
            case .keineAngabe: "keine Angabe"
            }
        }
    }

    /// Wie schnell es gehen soll. „sanft“ ist die Hälfte von „normal“.
    public enum Tempo: String, Codable, CaseIterable, Sendable {
        case sanft, normal

        public var titel: String { self == .sanft ? "sanft" : "normal" }
    }

    public var name: String?
    public var hauptziel: Hauptziel?
    public var nebenziele: Set<Nebenziel>
    /// Name der Übung zum Nebenziel „Eine Übung schaffen“ (frei, z. B. „Muscle-up“).
    public var zieluebung: String?
    public var tempo: Tempo
    public var groesseCm: Int?
    /// Eigene Angabe, solange es noch keine Messung gibt.
    public var gewichtKg: Double?
    public var geburtsjahr: Int?
    public var geschlecht: Geschlecht?
    /// Von Hand gesetzte Tageswerte. Ein gesetztes Feld geht vor dem abgeleiteten Wert.
    public var eigeneWerte: Ziele?
    /// Wann der erste Start abgeschlossen oder übersprungen wurde (`nil` = noch nie gesehen).
    public var eingerichtet: Date?

    public init(name: String? = nil, hauptziel: Hauptziel? = nil, nebenziele: Set<Nebenziel> = [], zieluebung: String? = nil,
                tempo: Tempo = .normal, groesseCm: Int? = nil, gewichtKg: Double? = nil, geburtsjahr: Int? = nil,
                geschlecht: Geschlecht? = nil, eigeneWerte: Ziele? = nil, eingerichtet: Date? = nil) {
        self.name = name; self.hauptziel = hauptziel; self.nebenziele = nebenziele; self.zieluebung = zieluebung
        self.tempo = tempo; self.groesseCm = groesseCm; self.gewichtKg = gewichtKg; self.geburtsjahr = geburtsjahr
        self.geschlecht = geschlecht; self.eigeneWerte = eigeneWerte; self.eingerichtet = eingerichtet
    }

    /// `true`, sobald ein Hauptziel gewählt ist – erst dann rechnet Scotty eigene Tageswerte.
    public var hatZiel: Bool { hauptziel != nil }

    /// Anfangsbuchstabe für den Knopf „Ich“.
    public var initiale: String? {
        guard let erster = name?.trimmingCharacters(in: .whitespacesAndNewlines).first else { return nil }
        return String(erster).uppercased()
    }

    /// Alle gewählten Ziele als kurze Titel, Hauptziel zuerst.
    public var zielTitel: [String] {
        var liste: [String] = []
        if let hauptziel { liste.append(hauptziel.titel) }
        for n in Nebenziel.allCases where nebenziele.contains(n) {
            if n == .uebung, let u = zieluebung?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty {
                liste.append("\(u) schaffen")
            } else {
                liste.append(n.titel)
            }
        }
        return liste
    }

    enum CodingKeys: String, CodingKey {
        case name, hauptziel, nebenziele, zieluebung, tempo, geburtsjahr, geschlecht, eingerichtet
        case groesseCm = "groesse_cm"
        case gewichtKg = "gewicht_kg"
        case eigeneWerte = "eigene_werte"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        hauptziel = try? c.decodeIfPresent(Hauptziel.self, forKey: .hauptziel)
        let neben = (try? c.decodeIfPresent([String].self, forKey: .nebenziele)) ?? []
        nebenziele = Set(neben.compactMap(Nebenziel.init(rawValue:)))
        zieluebung = try? c.decodeIfPresent(String.self, forKey: .zieluebung)
        tempo = (try? c.decodeIfPresent(Tempo.self, forKey: .tempo)) ?? .normal
        groesseCm = try? c.decodeIfPresent(Int.self, forKey: .groesseCm)
        gewichtKg = try? c.decodeIfPresent(Double.self, forKey: .gewichtKg)
        geburtsjahr = try? c.decodeIfPresent(Int.self, forKey: .geburtsjahr)
        geschlecht = try? c.decodeIfPresent(Geschlecht.self, forKey: .geschlecht)
        eigeneWerte = try? c.decodeIfPresent(Ziele.self, forKey: .eigeneWerte)
        eingerichtet = try? c.decodeIfPresent(Date.self, forKey: .eingerichtet)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(hauptziel, forKey: .hauptziel)
        try c.encode(nebenziele.map(\.rawValue).sorted(), forKey: .nebenziele)
        try c.encodeIfPresent(zieluebung, forKey: .zieluebung)
        try c.encode(tempo, forKey: .tempo)
        try c.encodeIfPresent(groesseCm, forKey: .groesseCm)
        try c.encodeIfPresent(gewichtKg, forKey: .gewichtKg)
        try c.encodeIfPresent(geburtsjahr, forKey: .geburtsjahr)
        try c.encodeIfPresent(geschlecht, forKey: .geschlecht)
        try c.encodeIfPresent(eigeneWerte, forKey: .eigeneWerte)
        try c.encodeIfPresent(eingerichtet, forKey: .eingerichtet)
    }
}

/// `Profil/profil.json` (Vertrag 1.23, schreibt nur die App): das Profil und die Tageswerte, die gerade gelten.
/// Die Auswertung am Mac übernimmt `ziele` unverändert, statt eigene Werte zu führen.
public struct ProfilDatei: Codable, Sendable {
    public var vertrag: Int
    public var geaendert: Date
    public var profil: Profil
    /// Die Tageswerte, die die App gerade anzeigt.
    public var ziele: Ziele
    /// `mindestens`, `hoechstens` oder `bereich` – wie das Kalorienziel gemeint ist.
    public var kcalArt: String
    /// `profil` (aus den Zielen abgeleitet) oder `mac` (aus `stand.json` übernommen).
    public var herkunft: String
    /// Verbrauch, mit dem gerechnet wurde, und ob er gemessen (`true`) oder aus Formel geschätzt ist.
    public var verbrauchKcal: Double?
    public var verbrauchGemessen: Bool
    public var trainingstage: [Int]
    /// Vertrag 1.28: `einschlafen` (Bio-Tag, Standard) oder `mitternacht` – wann ein Tag endet.
    public var tagEndet: String? = nil

    enum CodingKeys: String, CodingKey {
        case vertrag, geaendert, profil, ziele, herkunft, trainingstage
        case tagEndet = "tag_endet"
        case kcalArt = "kcal_art"
        case verbrauchKcal = "verbrauch_kcal"
        case verbrauchGemessen = "verbrauch_gemessen"
    }
}
