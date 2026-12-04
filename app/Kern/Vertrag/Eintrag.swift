import Foundation

/// Vertragsversion, die diese App schreibt und versteht.
public let vertragsVersion = 1

/// Grob-Art eines Fotos (`art_vermutung` bzw. `verarbeitet[].art`).
public enum Art: String, Codable, CaseIterable, Sendable, Identifiable {
    case essen, getraenk, training, waage, supplement, sonstiges

    public var id: String { rawValue }

    /// Klartext für die Oberfläche.
    public var name: String {
        switch self {
        case .essen: "Essen"
        case .getraenk: "Getränk"
        case .training: "Training"
        case .waage: "Waage"
        case .supplement: "Supplement"
        case .sonstiges: "Sonstiges"
        }
    }

    /// SF Symbol für die Art.
    public var symbol: String {
        switch self {
        case .essen: "fork.knife"
        case .getraenk: "cup.and.saucer.fill"
        case .training: "dumbbell.fill"
        case .waage: "scalemass.fill"
        case .supplement: "pills.fill"
        case .sonstiges: "photo"
        }
    }

    /// Unbekannte Werte (spätere Vertragsversionen) werden zu `.sonstiges`.
    public init(from decoder: Decoder) throws {
        let roh = try decoder.singleValueContainer().decode(String.self)
        self = Art(rawValue: roh) ?? .sonstiges
    }
}

/// `art_quelle`: `geraet` = automatisch erkannt, `nutzer` = vom Nutzer gesetzt (gilt dann als Tatsache).
public enum ArtQuelle: String, Codable, Sendable {
    case geraet, nutzer

    public init(from decoder: Decoder) throws {
        let roh = try decoder.singleValueContainer().decode(String.self)
        self = ArtQuelle(rawValue: roh) ?? .geraet
    }
}

/// `training.uebung_quelle`.
public enum UebungsQuelle: String, Codable, Sendable {
    /// `offen` (Vertrag 1.2): keine Übung gewählt – Claude erkennt sie aus den Fotos.
    case aehnlichkeit, plan, nutzer, offen

    public init(from decoder: Decoder) throws {
        let roh = try decoder.singleValueContainer().decode(String.self)
        self = UebungsQuelle(rawValue: roh) ?? .nutzer
    }
}

/// Ein Satz: Gewicht in kg (0 = Körpergewicht, `nil` = steht auf dem Foto / unbekannt, Vertrag 1.2) und Wiederholungen.
/// Trainingsvolumen mehrerer Sätze: `volumenKg` (unten).
public struct Satz: Codable, Hashable, Sendable {
    public var gewichtKg: Double?
    public var wiederholungen: Int
    /// Wann der Nutzer den Satz abgehakt hat (Vertrag 1.16, optional): daraus rechnet Scotty den Puls je Runde.
    public var um: Date?

    public init(gewichtKg: Double?, wiederholungen: Int, um: Date? = nil) {
        self.gewichtKg = gewichtKg
        self.wiederholungen = wiederholungen
        self.um = um
    }

    /// Leerer Satz (0 kg, 0 Wiederholungen).
    public static let leer = Satz(gewichtKg: 0, wiederholungen: 0)

    enum CodingKeys: String, CodingKey {
        case gewichtKg = "gewicht_kg"
        case wiederholungen
        case um
    }

    /// `null` beim Gewicht bleibt `nil` (Vertrag 1.2), bei Wiederholungen 0.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gewichtKg = c.zahl(.gewichtKg)
        wiederholungen = c.ganz(.wiederholungen) ?? 0
        um = c.zeit(.um)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(gewichtKg, forKey: .gewichtKg)
        try c.encode(wiederholungen, forKey: .wiederholungen)
        // Nur wenn bekannt: Einträge ohne Uhrzeit sehen aus wie bisher.
        if let um { try c.encode(VertragsZeit.text(um), forKey: .um) }
    }
}

extension Collection where Element == Satz {
    /// Trainingsvolumen in kg: Summe aus Gewicht × Wiederholungen; Körpergewicht und unbekanntes Gewicht zählen 0.
    /// Die eine Stelle für Übungsverlauf, Wochenrückblick und Trainingsseiten (B4).
    public var volumenKg: Double { reduce(0.0) { $0 + ($1.gewichtKg ?? 0) * Double($1.wiederholungen) } }
}

/// Ausdauer und Dehnen haben keine Sätze, sondern Dauer und – wer mag – Tempo und Steigung (Vertrag 1.18).
public struct Ausdauer: Codable, Hashable, Sendable {
    public var dauerMin: Int?
    public var tempoKmh: Double?
    public var steigungProzent: Double?

    public init(dauerMin: Int? = nil, tempoKmh: Double? = nil, steigungProzent: Double? = nil) {
        self.dauerMin = dauerMin; self.tempoKmh = tempoKmh; self.steigungProzent = steigungProzent
    }

    public var leer: Bool { dauerMin == nil && tempoKmh == nil && steigungProzent == nil }

    /// Übungen ohne Sätze, erkannt am Namen (Katalog: „Laufband“, „Dehnen“, „Rudermaschine“ …).
    public static let namen = ["laufband", "crosstrainer", "ergometer", "rudermasch", "ruderger", "stepper", "dehnen",
                               "stretch", "fahrrad", "spinning", "seilspring", "cardio", "mobilis", "aufwarm"]

    public static func ist(_ uebung: String?) -> Bool {
        guard let uebung else { return false }
        let n = Textform.glatt(uebung)
        return namen.contains { n.contains($0) }
    }

    enum CodingKeys: String, CodingKey {
        case dauerMin = "dauer_min", tempoKmh = "tempo_kmh", steigungProzent = "steigung_prozent"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dauerMin = c.ganz(.dauerMin); tempoKmh = c.zahl(.tempoKmh); steigungProzent = c.zahl(.steigungProzent)
    }

    /// „20 min · 9,5 km/h · 2 % Steigung“; leer: „ohne Angaben“.
    public var text: String {
        func zahl(_ x: Double) -> String { Zahlformat.zahl(x, stellen: 1) }
        var teile: [String] = []
        if let dauerMin { teile.append("\(dauerMin) min") }
        if let tempoKmh { teile.append("\(zahl(tempoKmh)) km/h") }
        if let steigungProzent { teile.append("\(zahl(steigungProzent)) % Steigung") }
        return teile.isEmpty ? "ohne Angaben" : teile.joined(separator: " · ")
    }
}

/// Wie zwei Übungen im Wechsel zusammengehören (Vertrag 1.9).
public enum Verbundart: String, Codable, Sendable, CaseIterable {
    case supersatz, verbundsatz

    public var titel: String { self == .supersatz ? "Supersatz" : "Verbundsatz" }

    public init(from decoder: Decoder) throws {
        let roh = try decoder.singleValueContainer().decode(String.self)
        self = Verbundart(rawValue: roh) ?? .supersatz
    }
}

/// Zweite Übung eines Supersatzes oder Verbundsatzes (Vertrag 1.9, `training.zweite_uebung`).
public struct ZweiteUebungAngabe: Codable, Hashable, Sendable {
    public var art: Verbundart
    public var uebung: String?
    public var uebungQuelle: UebungsQuelle
    public var saetze: [Satz]

    public init(art: Verbundart, uebung: String?, uebungQuelle: UebungsQuelle, saetze: [Satz]) {
        let name = uebung?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.art = art
        self.uebung = (name?.isEmpty ?? true) ? nil : name
        self.uebungQuelle = self.uebung == nil ? .offen : (uebungQuelle == .offen ? .nutzer : uebungQuelle)
        self.saetze = saetze
    }

    enum CodingKeys: String, CodingKey {
        case art, uebung
        case uebungQuelle = "uebung_quelle"
        case saetze
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        art = c.objekt(.art) ?? .supersatz
        let name = c.text(.uebung)?.trimmingCharacters(in: .whitespacesAndNewlines)
        uebung = (name?.isEmpty ?? true) ? nil : name
        uebungQuelle = uebung == nil ? .offen : (c.objekt(.uebungQuelle) ?? .nutzer)
        saetze = c.liste(.saetze)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(art, forKey: .art)
        try c.encode(uebung, forKey: .uebung)
        try c.encode(uebungQuelle, forKey: .uebungQuelle)
        try c.encode(saetze, forKey: .saetze)
    }
}

/// `training` eines Eintrags. `uebung == nil` (Vertrag 1.2): Claude erkennt die Übung aus den Fotos
/// (`uebung_quelle: offen`).
public struct TrainingsAngabe: Codable, Hashable, Sendable {
    public var uebung: String?
    public var uebungQuelle: UebungsQuelle
    public var saetze: [Satz]
    /// Vertrag 1.9: zweite Übung eines Supersatzes/Verbundsatzes. Fehlt der Schlüssel, gibt es keine.
    public var zweite: ZweiteUebungAngabe?
    /// Vertrag 1.18: Ausdauer oder Dehnen statt Sätzen. Fehlt der Schlüssel, ist es eine Übung mit Sätzen.
    public var ausdauer: Ausdauer?

    public init(uebung: String?, uebungQuelle: UebungsQuelle, saetze: [Satz], zweite: ZweiteUebungAngabe? = nil,
                ausdauer: Ausdauer? = nil) {
        self.ausdauer = ausdauer
        let name = uebung?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.uebung = (name?.isEmpty ?? true) ? nil : name
        self.uebungQuelle = self.uebung == nil ? .offen : (uebungQuelle == .offen ? .nutzer : uebungQuelle)
        self.saetze = saetze
        self.zweite = zweite
    }

    /// Anzeigename: die Übung oder „Übung offen“.
    public var uebungText: String { uebung ?? "Übung offen" }

    enum CodingKeys: String, CodingKey {
        case uebung
        case uebungQuelle = "uebung_quelle"
        case saetze
        case zweite = "zweite_uebung"
        case ausdauer
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let name = c.text(.uebung)?.trimmingCharacters(in: .whitespacesAndNewlines)
        uebung = (name?.isEmpty ?? true) ? nil : name
        uebungQuelle = uebung == nil ? .offen : (c.objekt(.uebungQuelle) ?? .nutzer)
        saetze = c.liste(.saetze)
        zweite = try? c.decodeIfPresent(ZweiteUebungAngabe.self, forKey: .zweite)
        ausdauer = try? c.decodeIfPresent(Ausdauer.self, forKey: .ausdauer)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(uebung, forKey: .uebung)
        try c.encode(uebungQuelle, forKey: .uebungQuelle)
        try c.encode(saetze, forKey: .saetze)
        try c.encodeIfPresent(zweite, forKey: .zweite)
        try c.encodeIfPresent(ausdauer, forKey: .ausdauer)
    }
}

/// Ein Eintrag nach Vertrag (`Eingang/<id>.json`). Wird von der App geschrieben.
public struct Eintrag: Codable, Hashable, Sendable, Identifiable {
    public var vertrag: Int
    /// UUID in Kleinbuchstaben.
    public var id: String
    public var revision: Int
    public var aufgenommen: Date
    public var geaendert: Date
    /// Dateiname des Fotos, immer `<id>.jpg`; `nil` = Text-Eintrag ohne Foto (Vertrag 1.1).
    public var foto: String?
    public var artVermutung: Art
    public var artQuelle: ArtQuelle
    public var notiz: String
    /// `nil` = kein Standort bekannt.
    public var imStudio: Bool?
    /// `nil`, solange keine Sätze eingetragen sind.
    public var training: TrainingsAngabe?
    public var geloescht: Bool
    /// Vertrag 1.2: Fotos derselben Übung (Gerät, Stapel …) tragen dieselbe Gruppe (UUID); `nil` = keine.
    public var gruppe: String?
    /// Vertrag 1.4: auf dem Foto erkannter Text (höchstens 15 kurze Zeilen, je ≤ 60 Zeichen), optional.
    public var textImFoto: [String]?
    /// Rest-Foto: gehört zur Mahlzeit, deren erstes Foto diese id hat (29.11.: Reste fotografiert der Nutzer gezielt
    /// zur Mahlzeit; ein normales neues Foto ist nie ein Rest). `nil` = kein Rest.
    public var restZu: String?

    public init(id: String = UUID().uuidString.lowercased(),
                revision: Int = 1,
                aufgenommen: Date,
                geaendert: Date? = nil,
                artVermutung: Art,
                artQuelle: ArtQuelle = .geraet,
                notiz: String = "",
                imStudio: Bool? = nil,
                training: TrainingsAngabe? = nil,
                geloescht: Bool = false,
                mitFoto: Bool = true,
                gruppe: String? = nil) {
        self.vertrag = vertragsVersion
        self.id = id.lowercased()
        self.revision = revision
        self.aufgenommen = aufgenommen
        self.geaendert = geaendert ?? aufgenommen
        self.foto = mitFoto ? "\(id.lowercased()).jpg" : nil
        self.gruppe = gruppe?.lowercased()
        self.artVermutung = artVermutung
        self.artQuelle = artQuelle
        self.notiz = notiz
        self.imStudio = imStudio
        self.training = training
        self.geloescht = geloescht
    }

    enum CodingKeys: String, CodingKey {
        case vertrag, id, revision, aufgenommen, geaendert, foto
        case artVermutung = "art_vermutung"
        case artQuelle = "art_quelle"
        case notiz
        case imStudio = "im_studio"
        case training, geloescht, gruppe
        case textImFoto = "text_im_foto"
        case restZu = "rest_zu"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.text(.id), !id.isEmpty else {
            throw DecodingError.keyNotFound(CodingKeys.id, .init(codingPath: c.codingPath, debugDescription: "id fehlt"))
        }
        self.id = id.lowercased()
        vertrag = c.ganz(.vertrag) ?? vertragsVersion
        revision = c.ganz(.revision) ?? 1
        let auf = c.zeit(.aufgenommen) ?? Date(timeIntervalSince1970: 0)
        aufgenommen = auf
        geaendert = c.zeit(.geaendert) ?? auf
        // Vertrag 1.1: `"foto": null` = Text-Eintrag ohne Foto. Fehlt der Schlüssel ganz (älteste Fassungen),
        // gilt weiter `<id>.jpg`.
        if c.contains(.foto) {
            foto = c.text(.foto).flatMap { $0.isEmpty ? nil : $0 }
        } else {
            foto = "\(self.id).jpg"
        }
        artVermutung = c.objekt(.artVermutung) ?? .sonstiges
        artQuelle = c.objekt(.artQuelle) ?? .geraet
        notiz = c.text(.notiz) ?? ""
        imStudio = c.wahr(.imStudio)
        training = c.objekt(.training)
        geloescht = c.wahr(.geloescht) ?? false
        gruppe = c.text(.gruppe)?.lowercased()
        let t: [String] = c.liste(.textImFoto)
        textImFoto = t.isEmpty ? nil : t
        restZu = c.text(.restZu)?.lowercased()
    }

    /// Schreibt alle Vertragsschlüssel, auch `null` für `im_studio` und `training`.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(vertrag, forKey: .vertrag)
        try c.encode(id, forKey: .id)
        try c.encode(revision, forKey: .revision)
        try c.encode(VertragsZeit.text(aufgenommen), forKey: .aufgenommen)
        try c.encode(VertragsZeit.text(geaendert), forKey: .geaendert)
        try c.encode(foto, forKey: .foto)
        try c.encode(artVermutung, forKey: .artVermutung)
        try c.encode(artQuelle, forKey: .artQuelle)
        try c.encode(notiz, forKey: .notiz)
        try c.encode(imStudio, forKey: .imStudio)
        try c.encode(training, forKey: .training)
        try c.encode(geloescht, forKey: .geloescht)
        try c.encode(gruppe, forKey: .gruppe)
        // optional (1.4): nur schreiben, wenn Text erkannt wurde
        try c.encodeIfPresent(textImFoto.map { Array($0.prefix(15).map { String($0.prefix(60)) }) }, forKey: .textImFoto)
        try c.encodeIfPresent(restZu, forKey: .restZu)
    }

    /// Die Art, die für die Anzeige gilt (die eigene Wahl oder Vermutung des Geräts).
    public var art: Art { artVermutung }

    /// `true` für Text-Einträge ohne Foto („Nur Text“).
    public var istNurText: Bool { foto == nil }
}
