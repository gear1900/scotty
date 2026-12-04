import Foundation

// `Stand/stand.json` nach Vertrag. Schreibt nur die Zentrale; die App liest nachsichtig:
// fehlende Schlüssel und `null` werden zu `nil` bzw. leeren Listen, unbekannte Schlüssel ignoriert.
// Alle Zahlenfelder sind `Double?` (die Zentrale darf 1470 oder 1470.0 schreiben), Zähler `Int?`.

public struct Stand: Codable, Hashable, Sendable {
    public var vertrag: Int
    public var erzeugt: Date?
    public var ziele: Ziele
    public var heute: Heute?
    public var tage: [TagesWerte]
    public var gewicht: [Gewichtsmessung]
    public var training: TrainingsStand
    public var verarbeitet: [Verarbeitet]

    public init(vertrag: Int = vertragsVersion, erzeugt: Date? = nil, ziele: Ziele = Ziele(), heute: Heute? = nil,
                tage: [TagesWerte] = [], gewicht: [Gewichtsmessung] = [], training: TrainingsStand = TrainingsStand(),
                verarbeitet: [Verarbeitet] = []) {
        self.vertrag = vertrag
        self.erzeugt = erzeugt
        self.ziele = ziele
        self.heute = heute
        self.tage = tage
        self.gewicht = gewicht
        self.training = training
        self.verarbeitet = verarbeitet
    }

    enum CodingKeys: String, CodingKey { case vertrag, erzeugt, ziele, heute, tage, gewicht, training, verarbeitet }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vertrag = c.ganz(.vertrag) ?? vertragsVersion
        erzeugt = c.zeit(.erzeugt)
        ziele = c.objekt(.ziele) ?? Ziele()
        heute = c.objekt(.heute)
        tage = c.liste(.tage)
        gewicht = c.liste(.gewicht)
        training = c.objekt(.training) ?? TrainingsStand()
        verarbeitet = c.liste(.verarbeitet)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(vertrag, forKey: .vertrag)
        try c.encode(erzeugt.map { VertragsZeit.text($0) }, forKey: .erzeugt)
        try c.encode(ziele, forKey: .ziele)
        try c.encode(heute, forKey: .heute)
        try c.encode(tage, forKey: .tage)
        try c.encode(gewicht, forKey: .gewicht)
        try c.encode(training, forKey: .training)
        try c.encode(verarbeitet, forKey: .verarbeitet)
    }

    /// `verarbeitet`-Eintrag zu einer id (falls vorhanden).
    public func verarbeitung(fuer id: String) -> Verarbeitet? {
        verarbeitet.first { $0.id == id.lowercased() }
    }

    /// Ist `heute` wirklich der heutige Tag (Gerätezeit)? Sonst zeigt die Oberfläche „Noch keine Auswertung“ für heute.
    /// Bio-Tag (Vertrag 1.5): Nach Mitternacht zählt bis zum Einschlafen noch der Vortag. Hat die Zentrale das
    /// heute (nach Mitternacht) so entschieden, gilt ihr `heute` vormittags weiter als aktuell.
    public func heuteIstAktuell(jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> Bool {
        guard let datum = heute?.datum else { return false }
        if datum == VertragsZeit.tagText(jetzt, zone: kalender.timeZone) { return true }
        guard let gestern = kalender.date(byAdding: .day, value: -1, to: jetzt),
              datum == VertragsZeit.tagText(gestern, zone: kalender.timeZone),
              kalender.component(.hour, from: jetzt) < 12,
              let erzeugt, kalender.isDate(erzeugt, inSameDayAs: jetzt) else { return false }
        return true
    }
}

public struct Ziele: Codable, Hashable, Sendable {
    public var kcal: Double?
    public var eiweissG: Double?
    public var trinkenMl: Double?
    public var koffeinMgMax: Double?
    /// Vertrag 1.1 (optional; fehlt er, gilt `ZielRechnung.schritteStandard`).
    public var schritte: Double?

    public init(kcal: Double? = nil, eiweissG: Double? = nil, trinkenMl: Double? = nil, koffeinMgMax: Double? = nil,
                schritte: Double? = nil) {
        self.kcal = kcal; self.eiweissG = eiweissG; self.trinkenMl = trinkenMl; self.koffeinMgMax = koffeinMgMax
        self.schritte = schritte
    }

    enum CodingKeys: String, CodingKey {
        case kcal, eiweissG = "eiweiss_g", trinkenMl = "trinken_ml", koffeinMgMax = "koffein_mg_max", schritte
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kcal = c.zahl(.kcal); eiweissG = c.zahl(.eiweissG); trinkenMl = c.zahl(.trinkenMl)
        koffeinMgMax = c.zahl(.koffeinMgMax); schritte = c.zahl(.schritte)
    }
}

public struct Heute: Codable, Hashable, Sendable {
    /// `JJJJ-MM-TT`
    public var datum: String
    public var kcal: Double?
    public var eiweissG: Double?
    public var kohlenhydrateG: Double?
    public var fettG: Double?
    public var trinkenMl: Double?
    public var koffeinMg: Double?
    public var letztesKoffein: Date?
    public var supplements: [SupplementStatus]
    public var scottyNotiz: String?
    public var mahlzeiten: [Mahlzeit]
    public var getraenke: [GetraenkPosten]
    /// Vertrag 1.6 (optional): Koffein-Getränke des Vortags als Übertrag (nur `zeit` und `koffein_mg` gefüllt).
    public var koffeinVortag: [GetraenkPosten] = []
    // Vertrag 1.1 (optional): aus Apple Health über die Zentrale.
    public var schritte: Double?
    public var aktiveKcal: Double?
    public var schlafMin: Double?
    public var ruhepuls: Double?

    public init(datum: String, kcal: Double? = nil, eiweissG: Double? = nil, kohlenhydrateG: Double? = nil,
                fettG: Double? = nil, trinkenMl: Double? = nil, koffeinMg: Double? = nil, letztesKoffein: Date? = nil,
                supplements: [SupplementStatus] = [], scottyNotiz: String? = nil, mahlzeiten: [Mahlzeit] = [],
                getraenke: [GetraenkPosten] = [], schritte: Double? = nil, aktiveKcal: Double? = nil,
                schlafMin: Double? = nil, ruhepuls: Double? = nil) {
        self.schritte = schritte; self.aktiveKcal = aktiveKcal; self.schlafMin = schlafMin; self.ruhepuls = ruhepuls
        self.datum = datum; self.kcal = kcal; self.eiweissG = eiweissG; self.kohlenhydrateG = kohlenhydrateG
        self.fettG = fettG; self.trinkenMl = trinkenMl; self.koffeinMg = koffeinMg; self.letztesKoffein = letztesKoffein
        self.supplements = supplements; self.scottyNotiz = scottyNotiz; self.mahlzeiten = mahlzeiten
        self.getraenke = getraenke
    }

    enum CodingKeys: String, CodingKey {
        case datum, kcal, eiweissG = "eiweiss_g", kohlenhydrateG = "kohlenhydrate_g", fettG = "fett_g"
        case trinkenMl = "trinken_ml", koffeinMg = "koffein_mg", letztesKoffein = "letztes_koffein"
        case supplements, scottyNotiz = "scotty_notiz", mahlzeiten, getraenke, koffeinVortag = "koffein_vortag"
        case schritte, aktiveKcal = "aktive_kcal", schlafMin = "schlaf_min", ruhepuls
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        datum = c.text(.datum) ?? ""
        kcal = c.zahl(.kcal); eiweissG = c.zahl(.eiweissG); kohlenhydrateG = c.zahl(.kohlenhydrateG)
        fettG = c.zahl(.fettG); trinkenMl = c.zahl(.trinkenMl); koffeinMg = c.zahl(.koffeinMg)
        letztesKoffein = c.zeit(.letztesKoffein)
        supplements = c.liste(.supplements)
        scottyNotiz = c.text(.scottyNotiz)
        mahlzeiten = c.liste(.mahlzeiten)
        getraenke = c.liste(.getraenke)
        koffeinVortag = c.liste(.koffeinVortag)
        schritte = c.zahl(.schritte); aktiveKcal = c.zahl(.aktiveKcal); schlafMin = c.zahl(.schlafMin)
        ruhepuls = c.zahl(.ruhepuls)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(datum, forKey: .datum)
        try c.encode(kcal, forKey: .kcal); try c.encode(eiweissG, forKey: .eiweissG)
        try c.encode(kohlenhydrateG, forKey: .kohlenhydrateG); try c.encode(fettG, forKey: .fettG)
        try c.encode(trinkenMl, forKey: .trinkenMl); try c.encode(koffeinMg, forKey: .koffeinMg)
        try c.encode(letztesKoffein.map { VertragsZeit.text($0) }, forKey: .letztesKoffein)
        try c.encode(supplements, forKey: .supplements)
        try c.encode(scottyNotiz, forKey: .scottyNotiz)
        try c.encode(mahlzeiten, forKey: .mahlzeiten)
        try c.encode(getraenke, forKey: .getraenke)
        if !koffeinVortag.isEmpty { try c.encode(koffeinVortag, forKey: .koffeinVortag) }
        try c.encodeIfPresent(schritte, forKey: .schritte); try c.encodeIfPresent(aktiveKcal, forKey: .aktiveKcal)
        try c.encodeIfPresent(schlafMin, forKey: .schlafMin); try c.encodeIfPresent(ruhepuls, forKey: .ruhepuls)
    }
}

public struct SupplementStatus: Codable, Hashable, Sendable {
    public var name: String
    public var genommen: Bool

    public init(name: String, genommen: Bool) { self.name = name; self.genommen = genommen }

    enum CodingKeys: String, CodingKey { case name, genommen }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.text(.name) ?? ""
        genommen = c.wahr(.genommen) ?? false
    }
}

public struct Mahlzeit: Codable, Hashable, Sendable {
    public var zeit: Date?
    public var titel: String
    public var kcal: Double?
    public var eiweissG: Double?
    public var eintragId: String?

    public init(zeit: Date?, titel: String, kcal: Double?, eiweissG: Double?, eintragId: String? = nil) {
        self.zeit = zeit; self.titel = titel; self.kcal = kcal; self.eiweissG = eiweissG; self.eintragId = eintragId
    }

    enum CodingKeys: String, CodingKey { case zeit, titel, kcal, eiweissG = "eiweiss_g", eintragId = "eintrag_id" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        zeit = c.zeit(.zeit); titel = c.text(.titel) ?? ""; kcal = c.zahl(.kcal); eiweissG = c.zahl(.eiweissG)
        eintragId = c.text(.eintragId)?.lowercased()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(zeit.map { VertragsZeit.text($0) }, forKey: .zeit)
        try c.encode(titel, forKey: .titel); try c.encode(kcal, forKey: .kcal)
        try c.encode(eiweissG, forKey: .eiweissG); try c.encode(eintragId, forKey: .eintragId)
    }
}

/// `heute.getraenke[]`
public struct GetraenkPosten: Codable, Hashable, Sendable {
    public var zeit: Date?
    public var titel: String
    public var mengeMl: Double?
    public var kcal: Double?
    public var koffeinMg: Double?
    public var eintragId: String?

    public init(zeit: Date?, titel: String, mengeMl: Double?, kcal: Double?, koffeinMg: Double?, eintragId: String? = nil) {
        self.zeit = zeit; self.titel = titel; self.mengeMl = mengeMl; self.kcal = kcal; self.koffeinMg = koffeinMg
        self.eintragId = eintragId
    }

    enum CodingKeys: String, CodingKey {
        case zeit, titel, mengeMl = "menge_ml", kcal, koffeinMg = "koffein_mg", eintragId = "eintrag_id"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        zeit = c.zeit(.zeit); titel = c.text(.titel) ?? ""; mengeMl = c.zahl(.mengeMl); kcal = c.zahl(.kcal)
        koffeinMg = c.zahl(.koffeinMg); eintragId = c.text(.eintragId)?.lowercased()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(zeit.map { VertragsZeit.text($0) }, forKey: .zeit)
        try c.encode(titel, forKey: .titel); try c.encode(mengeMl, forKey: .mengeMl); try c.encode(kcal, forKey: .kcal)
        try c.encode(koffeinMg, forKey: .koffeinMg); try c.encode(eintragId, forKey: .eintragId)
    }
}

/// `tage[]` (letzte 90 Tage, älteste zuerst).
public struct TagesWerte: Codable, Hashable, Sendable, Identifiable {
    public var datum: String
    public var kcal: Double?
    public var eiweissG: Double?
    public var trinkenMl: Double?
    public var koffeinMg: Double?
    public var trainiert: Bool?
    /// Vertrag 1.1 (optional).
    public var schritte: Double?
    public var schlafMin: Double?

    public var id: String { datum }
    public var tag: Date? { VertragsZeit.tag(datum) }

    public init(datum: String, kcal: Double? = nil, eiweissG: Double? = nil, trinkenMl: Double? = nil,
                koffeinMg: Double? = nil, trainiert: Bool? = nil, schritte: Double? = nil, schlafMin: Double? = nil) {
        self.datum = datum; self.kcal = kcal; self.eiweissG = eiweissG; self.trinkenMl = trinkenMl
        self.koffeinMg = koffeinMg; self.trainiert = trainiert; self.schritte = schritte; self.schlafMin = schlafMin
    }

    enum CodingKeys: String, CodingKey {
        case datum, kcal, eiweissG = "eiweiss_g", trinkenMl = "trinken_ml", koffeinMg = "koffein_mg", trainiert
        case schritte, schlafMin = "schlaf_min"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        datum = c.text(.datum) ?? ""; kcal = c.zahl(.kcal); eiweissG = c.zahl(.eiweissG)
        trinkenMl = c.zahl(.trinkenMl); koffeinMg = c.zahl(.koffeinMg); trainiert = c.wahr(.trainiert)
        schritte = c.zahl(.schritte); schlafMin = c.zahl(.schlafMin)
    }
}

/// `gewicht[]` (alle Messungen, älteste zuerst).
public struct Gewichtsmessung: Codable, Hashable, Sendable, Identifiable {
    public var datum: String
    public var kg: Double?
    public var koerperfettProzent: Double?

    public var id: String { datum }
    public var tag: Date? { VertragsZeit.tag(datum) }

    public init(datum: String, kg: Double?, koerperfettProzent: Double? = nil) {
        self.datum = datum; self.kg = kg; self.koerperfettProzent = koerperfettProzent
    }

    enum CodingKeys: String, CodingKey { case datum, kg, koerperfettProzent = "koerperfett_prozent" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        datum = c.text(.datum) ?? ""; kg = c.zahl(.kg); koerperfettProzent = c.zahl(.koerperfettProzent)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(datum, forKey: .datum); try c.encode(kg, forKey: .kg)
        try c.encode(koerperfettProzent, forKey: .koerperfettProzent)
    }
}

public struct TrainingsStand: Codable, Hashable, Sendable {
    /// `nil` an Tagen ohne Training.
    public var planHeute: TagesPlan?
    public var uebungen: [UebungsStand]
    public var einheiten: [Einheit]
    /// Vertrag 1.3: alle Übungen/Geräte zur Auswahl, mit Vorschlag fürs Vorbelegen.
    public var katalog: [KatalogUebung]

    public init(planHeute: TagesPlan? = nil, uebungen: [UebungsStand] = [], einheiten: [Einheit] = [],
                katalog: [KatalogUebung] = []) {
        self.planHeute = planHeute; self.uebungen = uebungen; self.einheiten = einheiten; self.katalog = katalog
    }

    enum CodingKeys: String, CodingKey { case planHeute = "plan_heute", uebungen, einheiten, katalog }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        planHeute = c.objekt(.planHeute); uebungen = c.liste(.uebungen); einheiten = c.liste(.einheiten)
        katalog = c.liste(.katalog)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(planHeute, forKey: .planHeute); try c.encode(uebungen, forKey: .uebungen)
        try c.encode(einheiten, forKey: .einheiten)
        if !katalog.isEmpty { try c.encode(katalog, forKey: .katalog) }
    }

    /// Katalog-Eintrag zu einer Übung.
    public func katalogEintrag(_ name: String?) -> KatalogUebung? {
        guard let name else { return nil }
        return katalog.first { Uebungsname.gleich($0.uebung, name) }
    }

    /// Stand einer Übung (Vergleich ohne Groß-/Kleinschreibung und Randleerzeichen).
    public func uebung(_ name: String) -> UebungsStand? {
        let n = Uebungsname.schluessel(name)
        return uebungen.first { Uebungsname.schluessel($0.uebung) == n }
    }
}

public struct TagesPlan: Codable, Hashable, Sendable {
    public var titel: String
    public var hinweis: String?
    public var uebungen: [PlanUebung]

    public init(titel: String, hinweis: String? = nil, uebungen: [PlanUebung] = []) {
        self.titel = titel; self.hinweis = hinweis; self.uebungen = uebungen
    }

    enum CodingKeys: String, CodingKey { case titel, hinweis, uebungen }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        titel = c.text(.titel) ?? ""; hinweis = c.text(.hinweis); uebungen = c.liste(.uebungen)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(titel, forKey: .titel); try c.encode(hinweis, forKey: .hinweis)
        try c.encode(uebungen, forKey: .uebungen)
    }
}

public struct PlanUebung: Codable, Hashable, Sendable, Identifiable {
    public var uebung: String
    public var saetze: Int?
    public var wiederholungen: Int?
    public var gewichtKg: Double?

    public var id: String { uebung }

    public init(uebung: String, saetze: Int? = nil, wiederholungen: Int? = nil, gewichtKg: Double? = nil) {
        self.uebung = uebung; self.saetze = saetze; self.wiederholungen = wiederholungen; self.gewichtKg = gewichtKg
    }

    enum CodingKeys: String, CodingKey { case uebung, saetze, wiederholungen, gewichtKg = "gewicht_kg" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uebung = c.text(.uebung) ?? ""; saetze = c.ganz(.saetze); wiederholungen = c.ganz(.wiederholungen)
        gewichtKg = c.zahl(.gewichtKg)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(uebung, forKey: .uebung); try c.encode(saetze, forKey: .saetze)
        try c.encode(wiederholungen, forKey: .wiederholungen); try c.encode(gewichtKg, forKey: .gewichtKg)
    }
}

public struct UebungsStand: Codable, Hashable, Sendable, Identifiable {
    public var uebung: String
    public var muskelgruppe: String?
    public var letzte: LetzteEinheit?
    public var verlauf: [VerlaufsPunkt]

    public var id: String { uebung }

    public init(uebung: String, muskelgruppe: String? = nil, letzte: LetzteEinheit? = nil, verlauf: [VerlaufsPunkt] = []) {
        self.uebung = uebung; self.muskelgruppe = muskelgruppe; self.letzte = letzte; self.verlauf = verlauf
    }

    enum CodingKeys: String, CodingKey { case uebung, muskelgruppe, letzte, verlauf }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uebung = c.text(.uebung) ?? ""; muskelgruppe = c.text(.muskelgruppe); letzte = c.objekt(.letzte)
        verlauf = c.liste(.verlauf)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(uebung, forKey: .uebung); try c.encode(muskelgruppe, forKey: .muskelgruppe)
        try c.encode(letzte, forKey: .letzte); try c.encode(verlauf, forKey: .verlauf)
    }
}

public struct LetzteEinheit: Codable, Hashable, Sendable {
    public var datum: String
    public var saetze: [Satz]

    public init(datum: String, saetze: [Satz]) { self.datum = datum; self.saetze = saetze }

    enum CodingKeys: String, CodingKey { case datum, saetze }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        datum = c.text(.datum) ?? ""; saetze = c.liste(.saetze)
    }
}

public struct VerlaufsPunkt: Codable, Hashable, Sendable, Identifiable {
    public var datum: String
    public var bestesGewichtKg: Double?
    public var besteWiederholungen: Int?
    public var volumenKg: Double?

    public var id: String { datum }
    public var tag: Date? { VertragsZeit.tag(datum) }

    public init(datum: String, bestesGewichtKg: Double?, besteWiederholungen: Int?, volumenKg: Double?) {
        self.datum = datum; self.bestesGewichtKg = bestesGewichtKg; self.besteWiederholungen = besteWiederholungen
        self.volumenKg = volumenKg
    }

    enum CodingKeys: String, CodingKey {
        case datum, bestesGewichtKg = "bestes_gewicht_kg", besteWiederholungen = "beste_wiederholungen"
        case volumenKg = "volumen_kg"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        datum = c.text(.datum) ?? ""; bestesGewichtKg = c.zahl(.bestesGewichtKg)
        besteWiederholungen = c.ganz(.besteWiederholungen); volumenKg = c.zahl(.volumenKg)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(datum, forKey: .datum); try c.encode(bestesGewichtKg, forKey: .bestesGewichtKg)
        try c.encode(besteWiederholungen, forKey: .besteWiederholungen); try c.encode(volumenKg, forKey: .volumenKg)
    }
}

public struct Einheit: Codable, Hashable, Sendable, Identifiable {
    public var datum: String
    public var titel: String?
    public var uebungen: [EinheitsUebung]

    public var id: String { datum + (titel ?? "") }
    public var tag: Date? { VertragsZeit.tag(datum) }

    public init(datum: String, titel: String?, uebungen: [EinheitsUebung]) {
        self.datum = datum; self.titel = titel; self.uebungen = uebungen
    }

    enum CodingKeys: String, CodingKey { case datum, titel, uebungen }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        datum = c.text(.datum) ?? ""; titel = c.text(.titel); uebungen = c.liste(.uebungen)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(datum, forKey: .datum); try c.encode(titel, forKey: .titel); try c.encode(uebungen, forKey: .uebungen)
    }
}

public struct EinheitsUebung: Codable, Hashable, Sendable, Identifiable {
    public var uebung: String
    public var saetze: [Satz]
    /// Vertrag 1.19 (alle optional): Beginn „HH:MM“, Partner eines Supersatzes/Verbundsatzes, Dauer ohne Sätze.
    public var uhrzeit: String?
    public var verbund: Verbundart?
    public var partner: String?
    public var dauerMin: Int?
    /// Vertrag 1.29 (optional): Workout einer anderen Uhr aus Apple Health, Quelle im Klartext („Apple Watch“, „Zepp“).
    /// Fehlt bei allem, was in Scotty selbst erfasst ist.
    public var quelle: String?
    /// Vertrag 1.32 (optional): genaue Dauer eines Uhr-Workouts in Sekunden (`dauerMin` ist gerundet, für die Anzeige).
    public var dauerSek: Int?

    public var id: String { uebung }

    public init(uebung: String, saetze: [Satz], uhrzeit: String? = nil, verbund: Verbundart? = nil, partner: String? = nil,
                dauerMin: Int? = nil, quelle: String? = nil, dauerSek: Int? = nil) {
        self.uebung = uebung; self.saetze = saetze
        self.uhrzeit = uhrzeit; self.verbund = verbund; self.partner = partner; self.dauerMin = dauerMin
        self.quelle = quelle; self.dauerSek = dauerSek
    }

    enum CodingKeys: String, CodingKey {
        case uebung, saetze, uhrzeit, verbund, partner, dauerMin = "dauer_min", quelle, dauerSek = "dauer_sek"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uebung = c.text(.uebung) ?? ""; saetze = c.liste(.saetze)
        uhrzeit = c.text(.uhrzeit); partner = c.text(.partner); dauerMin = c.ganz(.dauerMin); quelle = c.text(.quelle)
        dauerSek = c.ganz(.dauerSek)
        verbund = c.text(.verbund).flatMap(Verbundart.init(rawValue:))
    }
}

/// `verarbeitet[]`: von der Zentrale ausgewertete Einträge der letzten 30 Tage.
public struct Verarbeitet: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var revision: Int
    /// Endgültige Art.
    public var art: Art
    /// Kurzer Klartext für die Eintragsliste.
    public var ergebnis: String

    public init(id: String, revision: Int, art: Art, ergebnis: String) {
        self.id = id.lowercased(); self.revision = revision; self.art = art; self.ergebnis = ergebnis
    }

    enum CodingKeys: String, CodingKey { case id, revision, art, ergebnis }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.text(.id) else {
            throw DecodingError.keyNotFound(CodingKeys.id, .init(codingPath: c.codingPath, debugDescription: "id fehlt"))
        }
        self.id = id.lowercased()
        revision = c.ganz(.revision) ?? 0
        art = c.objekt(.art) ?? .sonstiges
        ergebnis = c.text(.ergebnis) ?? ""
    }
}

/// Vergleich von Übungsnamen („Bankdrücken“ = „bankdrücken “).
public enum Uebungsname {
    public static func schluessel(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "de_DE"))
    }

    public static func gleich(_ a: String, _ b: String) -> Bool { schluessel(a) == schluessel(b) }

    /// Bis zu `anzahl` Katalogübungen, die einem Tippfehler nahekommen (nur als Vorschlag, nie automatisch).
    public static func aehnliche(_ getippt: String, katalog: [KatalogUebung], anzahl: Int = 3) -> [KatalogUebung] {
        let k = Textform.kompakt(getippt)
        guard k.count >= 4 else { return [] }
        let grenze = min(3, max(1, k.count / 4))
        let treffer = katalog.compactMap { u -> (KatalogUebung, Int)? in
            let d = ([u.uebung] + u.synonyme).map { abstand(k, Textform.kompakt($0)) }.min() ?? .max
            return d <= grenze ? (u, d) : nil
        }
        return treffer.sorted { $0.1 < $1.1 }.prefix(anzahl).map(\.0)
    }

    /// Bearbeitungsabstand (Levenshtein).
    static func abstand(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty || y.isEmpty { return max(x.count, y.count) }
        var zeile = Array(0...y.count)
        for i in 1...x.count {
            var links = i, diagonal = zeile[0]
            zeile[0] = i
            for j in 1...y.count {
                let oben = zeile[j]
                links = min(oben + 1, links + 1, diagonal + (x[i - 1] == y[j - 1] ? 0 : 1))
                diagonal = oben
                zeile[j] = links
            }
        }
        return zeile[y.count]
    }

    /// Echter Katalogname zu einem getippten Namen: gleich geschrieben, bekannte Schreibweise oder vom Mac gelernt.
    /// Sonst `nil` (nie raten).
    public static func echterName(_ getippt: String, katalog: [KatalogUebung], gelernt: [String: String]) -> KatalogUebung? {
        let k = Textform.kompakt(getippt)
        guard !k.isEmpty else { return nil }
        if let t = katalog.first(where: { Textform.kompakt($0.uebung) == k }) { return t }
        if let t = katalog.first(where: { $0.synonyme.contains { Textform.kompakt($0) == k } }) { return t }
        guard let name = gelernt[k] else { return nil }
        return katalog.first { gleich($0.uebung, name) }
    }

    /// Mit offener Übung (`nil`): nie gleich mit einem Namen, zwei offene auch nicht.
    public static func gleich(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b, !a.isEmpty, !b.isEmpty else { return false }
        return gleich(a, b)
    }
}


/// `training.katalog[]` (Vertrag 1.3).
public struct KatalogUebung: Codable, Hashable, Sendable, Identifiable {
    public enum Geraet: String, Codable, Sendable, CaseIterable {
        case maschine, kabel, kurzhantel, langhantel, koerper, maschineUnterstuetzt = "maschine_unterstuetzt"
    }

    public struct Vorschlag: Codable, Hashable, Sendable {
        public var saetze: Int?
        public var wiederholungen: Int?
        public var gewichtKg: Double?
        /// `letztes_mal` | `schaetzung`
        public var quelle: String?

        public init(saetze: Int? = nil, wiederholungen: Int? = nil, gewichtKg: Double? = nil, quelle: String? = nil) {
            self.saetze = saetze; self.wiederholungen = wiederholungen; self.gewichtKg = gewichtKg; self.quelle = quelle
        }

        enum CodingKeys: String, CodingKey { case saetze, wiederholungen, gewichtKg = "gewicht_kg", quelle }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            saetze = c.ganz(.saetze); wiederholungen = c.ganz(.wiederholungen); gewichtKg = c.zahl(.gewichtKg)
            quelle = c.text(.quelle)
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(saetze, forKey: .saetze); try c.encode(wiederholungen, forKey: .wiederholungen)
            try c.encode(gewichtKg, forKey: .gewichtKg); try c.encode(quelle, forKey: .quelle)
        }

        /// Beim ersten Mal nur geschätzt.
        public var geschaetzt: Bool { quelle != "letztes_mal" }
    }

    public var uebung: String
    public var muskelgruppe: String?
    public var geraet: Geraet?
    /// `mo` | `mi` | `fr`
    public var tag: String?
    public var schrittKg: Double?
    public var vorschlag: Vorschlag?
    /// Vertrag 1.10: andere Schreibweisen derselben Übung (auch frühere Eingaben vom Nutzer).
    public var synonyme: [String]
    /// Vertrag 1.20: Hauptmuskeln und mitarbeitende Muskeln (Schlüssel wie `Muskel.schluessel`, z. B. `oberer_ruecken`).
    /// `nil`: der Katalog macht keine Angabe, die App erkennt die Muskeln dann am Namen der Übung.
    public var muskelnHaupt: [String]?
    public var muskelnNeben: [String]?
    /// Vertrag 1.20: Ein Satz zu Muskeln, die in der Figur nicht eingezeichnet sind (z. B. Hüftbeuger).
    public var muskelHinweis: String?
    /// Vertrag 1.20: kurze Hinweise zur Ausführung und typische Fehler.
    public var tipps: [String]
    public var fehler: [String]
    /// Vertrag 1.22: Name der Animation zur Ausführung (Datei in der App, z. B. `latzug`); `nil`: noch keine.
    public var film: String?

    public var id: String { uebung }

    public init(uebung: String, muskelgruppe: String? = nil, geraet: Geraet? = nil, tag: String? = nil,
                schrittKg: Double? = nil, vorschlag: Vorschlag? = nil, synonyme: [String] = [],
                muskelnHaupt: [String]? = nil, muskelnNeben: [String]? = nil, muskelHinweis: String? = nil,
                tipps: [String] = [], fehler: [String] = [], film: String? = nil) {
        self.uebung = uebung; self.muskelgruppe = muskelgruppe; self.geraet = geraet; self.tag = tag
        self.schrittKg = schrittKg; self.vorschlag = vorschlag; self.synonyme = synonyme
        self.muskelnHaupt = muskelnHaupt; self.muskelnNeben = muskelnNeben; self.muskelHinweis = muskelHinweis
        self.tipps = tipps; self.fehler = fehler; self.film = film
    }

    enum CodingKeys: String, CodingKey {
        case uebung, muskelgruppe, geraet, tag, schrittKg = "schritt_kg", vorschlag, synonyme
        case muskelnHaupt = "muskeln_haupt", muskelnNeben = "muskeln_neben", muskelHinweis = "muskel_hinweis", tipps, fehler, film
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uebung = c.text(.uebung) ?? ""
        muskelgruppe = c.text(.muskelgruppe)
        geraet = c.text(.geraet).flatMap(Geraet.init(rawValue:))
        tag = c.text(.tag)?.lowercased()
        schrittKg = c.zahl(.schrittKg)
        vorschlag = c.objekt(.vorschlag)
        synonyme = (try? c.decodeIfPresent([String].self, forKey: .synonyme)) ?? []
        muskelnHaupt = try? c.decodeIfPresent([String].self, forKey: .muskelnHaupt)
        muskelnNeben = try? c.decodeIfPresent([String].self, forKey: .muskelnNeben)
        muskelHinweis = c.text(.muskelHinweis)
        tipps = (try? c.decodeIfPresent([String].self, forKey: .tipps)) ?? []
        fehler = (try? c.decodeIfPresent([String].self, forKey: .fehler)) ?? []
        film = c.text(.film)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(uebung, forKey: .uebung); try c.encode(muskelgruppe, forKey: .muskelgruppe)
        try c.encode(geraet?.rawValue, forKey: .geraet); try c.encode(tag, forKey: .tag)
        try c.encode(schrittKg, forKey: .schrittKg); try c.encode(vorschlag, forKey: .vorschlag)
        if !synonyme.isEmpty { try c.encode(synonyme, forKey: .synonyme) }
        try c.encodeIfPresent(muskelnHaupt, forKey: .muskelnHaupt)
        try c.encodeIfPresent(muskelnNeben, forKey: .muskelnNeben)
        try c.encodeIfPresent(muskelHinweis, forKey: .muskelHinweis)
        if !tipps.isEmpty { try c.encode(tipps, forKey: .tipps) }
        if !fehler.isEmpty { try c.encode(fehler, forKey: .fehler) }
        try c.encodeIfPresent(film, forKey: .film)
    }
}
