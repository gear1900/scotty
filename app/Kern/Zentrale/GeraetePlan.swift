import Foundation

// Spur E (Vertrag 1.28): Plan und Übungskatalog für den Tagesstand auf dem Gerät. Gleiches Format wie `plan.json`
// der Zentrale am Mac (snake_case, `uebungen_katalog` als Objekt Name -> Angaben), damit später auch ein eigener
// Plan des Nutzers oder seiner KI gelesen werden kann. Mitgeliefert wird `Startplan.json` (neutral, aus
// `zentrale/plan.beispiel.json`). Gelesen wird nachsichtig: Schlüssel mit `_` und kaputte Teile fallen weg.

/// Plan, Supplements und Übungskatalog (Ausschnitt von `plan.json`, den der Tagesstand braucht).
public struct GeraetePlan: Codable, Hashable, Sendable {
    /// Supplements, die täglich genommen werden sollen (z. B. „Kreatin“).
    public var supplements: [String]
    /// Feste Notiz aus dem Plan (in `stand.py` `plan.scotty_notiz`); `nil` = keine.
    public var scottyNotiz: String?
    public var training: PlanTraining
    /// Kanonischer Name -> Angaben.
    public var katalog: [String: PlanKatalogUebung]

    public init(supplements: [String] = [], scottyNotiz: String? = nil, training: PlanTraining = PlanTraining(),
                katalog: [String: PlanKatalogUebung] = [:]) {
        self.supplements = supplements; self.scottyNotiz = scottyNotiz; self.training = training; self.katalog = katalog
    }

    /// Leerer Plan (kein Wochenplan, kein Katalog).
    public static let leer = GeraetePlan()

    enum CodingKeys: String, CodingKey {
        case supplements, scottyNotiz = "scotty_notiz", training, katalog = "uebungen_katalog"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        supplements = (c.liste(.supplements) as [String]).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        scottyNotiz = c.text(.scottyNotiz).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        training = c.objekt(.training) ?? PlanTraining()
        let roh = (try? c.decodeIfPresent([String: Nachsichtig<PlanKatalogUebung>].self, forKey: .katalog)) ?? nil
        var k: [String: PlanKatalogUebung] = [:]
        for (name, wert) in roh ?? [:] where !name.hasPrefix("_") {
            let n = name.trimmingCharacters(in: .whitespaces)
            if !n.isEmpty, let w = wert.wert { k[n] = w }
        }
        katalog = k
    }

    // MARK: Startplan

    /// Mitgelieferter Startplan (`Kern/Zentrale/Startplan.json` im App-Bundle); fehlt er, der leere Plan.
    public static let start: GeraetePlan = startplan()

    /// Lädt `Startplan.json` aus `bundle`; fehlt die Datei oder ist sie kaputt: `.leer`.
    public static func startplan(bundle: Bundle = .main) -> GeraetePlan {
        guard let url = bundle.url(forResource: "Startplan", withExtension: "json"),
              let plan = try? laden(url) else { return .leer }
        return plan
    }

    /// Liest einen Plan im Format von `plan.json`.
    public static func laden(_ url: URL) throws -> GeraetePlan {
        try JSONFormat.dekodierer(.knapp).decode(GeraetePlan.self, from: Data(contentsOf: url))
    }

    /// Liest einen Plan aus Daten im Format von `plan.json`.
    public static func lesen(_ daten: Data) throws -> GeraetePlan {
        try JSONFormat.dekodierer(.knapp).decode(GeraetePlan.self, from: daten)
    }
}

/// `plan.json → training`.
public struct PlanTraining: Codable, Hashable, Sendable {
    public var standardSaetze: Int?
    public var steigerungKg: Double?
    /// Wochentag (`mo` … `so`) -> Tagesplan.
    public var wochenplan: [String: PlanTag]

    public init(standardSaetze: Int? = nil, steigerungKg: Double? = nil, wochenplan: [String: PlanTag] = [:]) {
        self.standardSaetze = standardSaetze; self.steigerungKg = steigerungKg; self.wochenplan = wochenplan
    }

    enum CodingKeys: String, CodingKey {
        case standardSaetze = "standard_saetze", steigerungKg = "steigerung_kg", wochenplan
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        standardSaetze = c.ganz(.standardSaetze)
        steigerungKg = c.zahl(.steigerungKg)
        let roh = (try? c.decodeIfPresent([String: Nachsichtig<PlanTag>].self, forKey: .wochenplan)) ?? nil
        var w: [String: PlanTag] = [:]
        for (tag, wert) in roh ?? [:] where !tag.hasPrefix("_") {
            if let t = wert.wert { w[tag.lowercased()] = t }
        }
        wochenplan = w
    }
}

/// Ein Tag im Wochenplan.
public struct PlanTag: Codable, Hashable, Sendable {
    public var titel: String?
    public var hinweis: String?
    public var uebungen: [PlanUebung]

    public init(titel: String? = nil, hinweis: String? = nil, uebungen: [PlanUebung] = []) {
        self.titel = titel; self.hinweis = hinweis; self.uebungen = uebungen
    }

    enum CodingKeys: String, CodingKey { case titel, hinweis, uebungen }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        titel = c.text(.titel); hinweis = c.text(.hinweis)
        uebungen = (c.liste(.uebungen) as [PlanUebung]).filter { !$0.uebung.isEmpty }
    }
}

/// `plan.json → uebungen_katalog[<Name>]`.
public struct PlanKatalogUebung: Codable, Hashable, Sendable {
    public struct Start: Codable, Hashable, Sendable {
        public var gewichtKg: Double?
        public var wiederholungen: Int?
        public init(gewichtKg: Double? = nil, wiederholungen: Int? = nil) {
            self.gewichtKg = gewichtKg; self.wiederholungen = wiederholungen
        }
        enum CodingKeys: String, CodingKey { case gewichtKg = "gewicht_kg", wiederholungen }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            gewichtKg = c.zahl(.gewichtKg); wiederholungen = c.ganz(.wiederholungen)
        }
    }

    public struct Muskeln: Codable, Hashable, Sendable {
        public var haupt: [String]
        public var neben: [String]
        public var hinweis: String?
        public init(haupt: [String] = [], neben: [String] = [], hinweis: String? = nil) {
            self.haupt = haupt; self.neben = neben; self.hinweis = hinweis
        }
        enum CodingKeys: String, CodingKey { case haupt, neben, hinweis }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            haupt = c.liste(.haupt); neben = c.liste(.neben); hinweis = c.text(.hinweis)
        }
    }

    public var muskelgruppe: String?
    public var synonyme: [String]
    public var geraet: String?
    public var schrittKg: Double?
    public var tag: String?
    public var start: Start?
    public var muskeln: Muskeln?
    public var tipps: [String]
    public var fehler: [String]
    public var film: String?

    public init(muskelgruppe: String? = nil, synonyme: [String] = [], geraet: String? = nil, schrittKg: Double? = nil,
                tag: String? = nil, start: Start? = nil, muskeln: Muskeln? = nil, tipps: [String] = [],
                fehler: [String] = [], film: String? = nil) {
        self.muskelgruppe = muskelgruppe; self.synonyme = synonyme; self.geraet = geraet; self.schrittKg = schrittKg
        self.tag = tag; self.start = start; self.muskeln = muskeln; self.tipps = tipps; self.fehler = fehler
        self.film = film
    }

    enum CodingKeys: String, CodingKey {
        case muskelgruppe, synonyme, geraet, schrittKg = "schritt_kg", tag, start, muskeln, tipps, fehler, film
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        muskelgruppe = c.text(.muskelgruppe)
        synonyme = (c.liste(.synonyme) as [String]).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        geraet = c.text(.geraet)
        schrittKg = c.zahl(.schrittKg)
        tag = c.text(.tag)?.lowercased()
        start = c.objekt(.start)
        muskeln = c.objekt(.muskeln)
        tipps = (c.liste(.tipps) as [String]).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        fehler = (c.liste(.fehler) as [String]).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        film = c.text(.film)
    }
}
