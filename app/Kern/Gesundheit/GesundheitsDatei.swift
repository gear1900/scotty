import Foundation

/// `Gesundheit/gesundheit.json` nach Vertrag 1.1 (schreibt nur die App). Immer die letzten 30 Tage, älteste
/// zuerst; der heutige Tag ist unvollständig; unbekannte Werte `null`. Geschrieben werden immer alle Schlüssel.
public struct GesundheitsDatei: Codable, Hashable, Sendable {
    public var vertrag: Int
    public var erzeugt: Date
    public var tage: [GesundheitsTag]

    public init(erzeugt: Date, tage: [GesundheitsTag]) {
        vertrag = vertragsVersion
        self.erzeugt = erzeugt
        self.tage = tage
    }

    enum CodingKeys: String, CodingKey { case vertrag, erzeugt, tage }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vertrag = c.ganz(.vertrag) ?? vertragsVersion
        erzeugt = c.zeit(.erzeugt) ?? Date(timeIntervalSince1970: 0)
        tage = c.liste(.tage)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(vertrag, forKey: .vertrag)
        try c.encode(VertragsZeit.text(erzeugt), forKey: .erzeugt)
        try c.encode(tage, forKey: .tage)
    }
}

/// Ein Tag in `gesundheit.json`. `schlaf_*` gehört zu dem Tag, an dem man aufwacht.
public struct GesundheitsTag: Codable, Hashable, Sendable, Identifiable {
    /// `JJJJ-MM-TT`
    public var datum: String
    public var schritte: Int?
    public var aktiveKcal: Int?
    public var streckeKm: Double?
    public var schlafMin: Int?
    public var schlafVon: Date?
    public var schlafBis: Date?
    public var ruhepuls: Int?
    public var hrvMs: Double?
    /// Letzte Messung des Tages.
    public var gewichtKg: Double?
    public var koerperfettProzent: Double?

    public var id: String { datum }
    public var tag: Date? { VertragsZeit.tag(datum) }

    public init(datum: String, schritte: Int? = nil, aktiveKcal: Int? = nil, streckeKm: Double? = nil,
                schlafMin: Int? = nil, schlafVon: Date? = nil, schlafBis: Date? = nil, ruhepuls: Int? = nil,
                hrvMs: Double? = nil, gewichtKg: Double? = nil, koerperfettProzent: Double? = nil) {
        self.datum = datum; self.schritte = schritte; self.aktiveKcal = aktiveKcal; self.streckeKm = streckeKm
        self.schlafMin = schlafMin; self.schlafVon = schlafVon; self.schlafBis = schlafBis; self.ruhepuls = ruhepuls
        self.hrvMs = hrvMs; self.gewichtKg = gewichtKg; self.koerperfettProzent = koerperfettProzent
    }

    enum CodingKeys: String, CodingKey {
        case datum, schritte
        case aktiveKcal = "aktive_kcal", streckeKm = "strecke_km", schlafMin = "schlaf_min"
        case schlafVon = "schlaf_von", schlafBis = "schlaf_bis", ruhepuls, hrvMs = "hrv_ms"
        case gewichtKg = "gewicht_kg", koerperfettProzent = "koerperfett_prozent"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        datum = c.text(.datum) ?? ""
        schritte = c.ganz(.schritte); aktiveKcal = c.ganz(.aktiveKcal); streckeKm = c.zahl(.streckeKm)
        schlafMin = c.ganz(.schlafMin); schlafVon = c.zeit(.schlafVon); schlafBis = c.zeit(.schlafBis)
        ruhepuls = c.ganz(.ruhepuls); hrvMs = c.zahl(.hrvMs); gewichtKg = c.zahl(.gewichtKg)
        koerperfettProzent = c.zahl(.koerperfettProzent)
    }

    /// Schreibt alle Schlüssel, unbekannte Werte als `null`.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(datum, forKey: .datum)
        try c.encode(schritte, forKey: .schritte)
        try c.encode(aktiveKcal, forKey: .aktiveKcal)
        try c.encode(streckeKm, forKey: .streckeKm)
        try c.encode(schlafMin, forKey: .schlafMin)
        try c.encode(schlafVon.map { VertragsZeit.text($0) }, forKey: .schlafVon)
        try c.encode(schlafBis.map { VertragsZeit.text($0) }, forKey: .schlafBis)
        try c.encode(ruhepuls, forKey: .ruhepuls)
        try c.encode(hrvMs, forKey: .hrvMs)
        try c.encode(gewichtKg, forKey: .gewichtKg)
        try c.encode(koerperfettProzent, forKey: .koerperfettProzent)
    }

    /// `true`, wenn der Tag gar keinen Wert hat.
    public var istLeer: Bool {
        schritte == nil && aktiveKcal == nil && streckeKm == nil && schlafMin == nil && ruhepuls == nil
            && hrvMs == nil && gewichtKg == nil && koerperfettProzent == nil
    }
}
