import Foundation

// Erinnerungen ohne Server (Konzept Abschnitt 1): reine Daten und reine Rechnung, ohne Gerät testbar.
// Die Regeln sind 1:1 aus `zentrale/erinnerung.py` übernommen (neutrale Fassung).

/// Die Arten von Erinnerungen. `rawValue` ist der Schlüssel im Zustand (wie in `erinnerung.py`).
public enum ErinnerungsArt: String, Codable, CaseIterable, Sendable {
    case supplement, hinweis, trinken, essen, training
    case nichtsHeute = "nichts_heute"
    /// Neu gegenüber Python: der Abendbericht um 20:30 (Mitteilung mit Text, keine Mahnung).
    case abendbericht

    /// Zählt nicht zum Tagesdeckel.
    public var ohneDeckel: Bool { self == .supplement || self == .hinweis || self == .abendbericht }

    public var titel: String {
        switch self {
        case .supplement: "Supplement"
        case .hinweis: "Scotty"
        case .trinken: "Trinken"
        case .essen: "Essen"
        case .training: "Training"
        case .nichtsHeute: "Eintrag"
        case .abendbericht: "Dein Tag"
        }
    }

    public init(from decoder: Decoder) throws {
        let roh = try decoder.singleValueContainer().decode(String.self)
        guard let a = ErinnerungsArt(rawValue: roh) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unbekannte Art \(roh)"))
        }
        self = a
    }
}

/// Wie das Kalorienziel gemeint ist (`kcal_art` im Profil).
public enum ErinnerungsKcalArt: String, Codable, Sendable {
    case mindestens, hoechstens, bereich

    /// Unbekannte Texte gelten wie in Python als „nicht höchstens“.
    public init(text: String?) {
        self = ErinnerungsKcalArt(rawValue: text ?? "") ?? .mindestens
    }
}

/// Das Supplement, an das erinnert wird (in Python `plan.json → erinnerung_supplement`).
public struct ErinnerungsSupplement: Codable, Equatable, Sendable {
    public var name: String
    public var dosis: String
    /// Uhrzeit (0–23), ab der erinnert wird.
    public var ab: Int
    /// Stündlich wiederholen (frühestens 50 min nach der letzten), bis es eingetragen ist.
    public var stuendlich: Bool

    public init(name: String, dosis: String = "", ab: Int = 8, stuendlich: Bool = false) {
        self.name = name.trimmingCharacters(in: .whitespaces)
        self.dosis = dosis.trimmingCharacters(in: .whitespaces)
        self.ab = (0...23).contains(ab) ? ab : 8
        self.stuendlich = stuendlich
    }

    public static let kreatin = ErinnerungsSupplement(name: "Kreatin", dosis: "5 g")

    /// „Kreatin 5 g“ bzw. nur der Name.
    public var mitDosis: String { dosis.isEmpty ? name : "\(name) \(dosis)" }

    /// Steht dieses Supplement in `text` (Notiz, Ergebnis, Name im Stand)? Vergleich ohne Groß/Klein und Umlaut-Tücken.
    public func passt(zu text: String) -> Bool {
        let n = Textform.suche(name)
        return !n.isEmpty && Textform.suche(text).contains(n)
    }
}

/// Ein Supplement des Tages mit seinem Stand.
public struct SupplementLage: Equatable, Sendable {
    public var supplement: ErinnerungsSupplement
    public var genommen: Bool
    public init(_ supplement: ErinnerungsSupplement, genommen: Bool = false) {
        self.supplement = supplement; self.genommen = genommen
    }
}

/// Alles, was die Regeln über den heutigen Tag wissen müssen.
public struct ErinnerungsLage: Equatable, Sendable {
    /// `JJJJ-MM-TT`
    public var tag: String
    public var trinkenMl: Double
    /// Trinkziel in ml; ohne Angabe 2500 wie in Python.
    public var trinkenZiel: Double
    public var kcal: Double
    public var kcalZiel: Double?
    public var kcalArt: ErinnerungsKcalArt
    public var eiweissG: Double
    public var eiweissZiel: Double?
    public var letztesEssen: Date?
    /// Alle Supplements, an die erinnert wird, je mit „heute schon genommen“.
    public var supplements: [SupplementLage]
    /// „Heute Abend“, „Um 21 Uhr“, „Morgen früh“ bzw. ausgesetzte Tage (F16).
    public var supplementPause = SupplementPause()
    /// Hinweis aus dem Plan für heute (leer = keiner).
    public var hinweis: String
    /// Titel des heutigen Trainings, `nil` = kein Trainingstag.
    public var trainingstag: String?
    public var trainingEingetragen: Bool
    /// Irgendein Eintrag heute (Essen, Trinken, Training, Foto …).
    public var irgendeinEintrag: Bool

    public static let trinkenStandard: Double = 2500

    public init(tag: String, trinkenMl: Double = 0, trinkenZiel: Double = ErinnerungsLage.trinkenStandard,
                kcal: Double = 0, kcalZiel: Double? = nil, kcalArt: ErinnerungsKcalArt = .mindestens,
                eiweissG: Double = 0, eiweissZiel: Double? = nil, letztesEssen: Date? = nil,
                supplement: ErinnerungsSupplement? = nil, supplementGenommen: Bool = false, hinweis: String = "",
                trainingstag: String? = nil, trainingEingetragen: Bool = false, irgendeinEintrag: Bool = false) {
        self.tag = tag; self.trinkenMl = trinkenMl; self.trinkenZiel = trinkenZiel > 0 ? trinkenZiel : Self.trinkenStandard
        self.kcal = kcal; self.kcalZiel = kcalZiel; self.kcalArt = kcalArt
        self.eiweissG = eiweissG; self.eiweissZiel = eiweissZiel; self.letztesEssen = letztesEssen
        self.supplements = supplement.map { [SupplementLage($0, genommen: supplementGenommen)] } ?? []
        self.hinweis = hinweis
        self.trainingstag = trainingstag; self.trainingEingetragen = trainingEingetragen
        self.irgendeinEintrag = irgendeinEintrag
    }

    /// Das erste (früher einzige) Supplement.
    public var supplement: ErinnerungsSupplement? {
        get { supplements.first?.supplement }
        set { supplements = newValue.map { [SupplementLage($0, genommen: supplements.first?.genommen ?? false)] } ?? [] }
    }

    /// Alle genommen? Setzen gilt für alle.
    public var supplementGenommen: Bool {
        get { !supplements.isEmpty && supplements.allSatisfy(\.genommen) }
        set { for i in supplements.indices { supplements[i].genommen = newValue } }
    }

    /// Ein Tag, an dem nur die Supplements zählen: für kommende Tage (noch nichts genommen).
    public static func nurSupplements(tag: String, _ supplements: [SupplementLage],
                                      pause: SupplementPause = SupplementPause()) -> ErinnerungsLage {
        var l = ErinnerungsLage(tag: tag, trinkenMl: trinkenStandard, irgendeinEintrag: true)
        l.supplements = supplements
        l.supplementPause = pause
        return l
    }

    /// Welche der eingestellten Supplements sind heute schon genommen?
    /// - Im Stand von heute als genommen geführt (Name passt), oder
    /// - ein Supplement-Eintrag von heute nennt es: in der Notiz oder im Ergebnis der Auswertung (`ergebnisse`,
    ///   Eintrag-id -> Text). Ein Foto ohne Notiz, das noch niemand ausgewertet hat, zählt vorerst für alle
    ///   (sonst käme die Erinnerung direkt nach dem Foto). Ein Eintrag, der etwas anderes nennt (Ibuprofen),
    ///   zählt nicht (Fund 28.11.: so galt Kreatin am 26.11. schon nachts als genommen).
    public static func supplementStand(_ liste: [ErinnerungsSupplement], stand: Stand?, eintraege: [Eintrag],
                                       ergebnisse: [String: String] = [:], jetzt: Date,
                                       kalender: Calendar = .current) -> [SupplementLage] {
        guard !liste.isEmpty else { return [] }
        let tag = VertragsZeit.tagText(jetzt, kalender: kalender)
        let h = stand?.heute.flatMap { $0.datum == tag ? $0 : nil }
        var texte: [String?] = []
        for e in eintraege where !e.geloescht && e.artVermutung == .supplement
            && kalender.isDate(e.aufgenommen, inSameDayAs: jetzt) {
            let fremd = ergebnisse[e.id] ?? stand?.verarbeitet.last { $0.id == e.id }?.ergebnis ?? ""
            // „Supplement“ allein (so beschreibt das iPhone ein Foto ohne Notiz) sagt nicht, welches es war.
            let text = Textform.suche(e.notiz + " " + fremd).replacingOccurrences(of: "supplement", with: "")
                .trimmingCharacters(in: .whitespaces)
            texte.append(text.isEmpty ? nil : text)
        }
        return liste.map { s in
            let imStand = (h?.supplements ?? []).contains { $0.genommen && s.passt(zu: $0.name) }
            let imEintrag = texte.contains { $0.map(s.passt(zu:)) ?? true }
            return SupplementLage(s, genommen: imStand || imEintrag)
        }
    }

    /// Baut die Lage aus dem Tagesstand und den Einträgen von heute. Der Stand zählt nur, wenn er von heute ist;
    /// die Einträge sind die frischere Quelle für „gibt es etwas“, „Training“, „letztes Essen“ und „Supplement“.
    /// - Parameters:
    ///   - supplement: ein einzelnes Supplement (alter Weg); `nil` = erstes Supplement mit „Kreatin“ im Namen aus
    ///     `stand.heute.supplements`. Gilt nur, wenn `supplements` fehlt.
    ///   - supplements: die eingestellte Liste (auch leer = an keins erinnern).
    ///   - ergebnisse: Eintrag-id -> Text der Auswertung, für „welches Supplement war das“.
    ///   - trainingstag: Titel, wenn heute Training ist (z. B. aus den Trainingstagen im Profil); `nil` = Titel des
    ///     Plans für heute (`stand.training.planHeute`), sonst kein Trainingstag.
    ///   - hinweis: Hinweis für heute; `nil` = Hinweis des heutigen Plans.
    ///   - supplementPause: „Heute Abend“, „Um 21 Uhr“, „Morgen früh“ bzw. ausgesetzte Tage (F16).
    public static func bauen(stand: Stand?, eintraege: [Eintrag], kcalArt: ErinnerungsKcalArt = .mindestens,
                             supplement: ErinnerungsSupplement? = nil, supplements: [ErinnerungsSupplement]? = nil,
                             ergebnisse: [String: String] = [:], trainingstag: String? = nil,
                             hinweis: String? = nil, supplementPause: SupplementPause = SupplementPause(),
                             jetzt: Date, kalender: Calendar = .current) -> ErinnerungsLage {
        let tag = VertragsZeit.tagText(jetzt, kalender: kalender)
        let heute = eintraege.filter { !$0.geloescht && kalender.isDate($0.aufgenommen, inSameDayAs: jetzt) }
        let h = stand?.heute.flatMap { $0.datum == tag ? $0 : nil }

        let mahlzeiten = (h?.mahlzeiten ?? []).filter { $0.zeit.map { kalender.isDate($0, inSameDayAs: jetzt) } ?? false }
        var essen = mahlzeiten.compactMap(\.zeit)
        essen += heute.filter { $0.artVermutung == .essen }.map(\.aufgenommen)

        let kcal = h?.kcal ?? mahlzeiten.reduce(0) { $0 + ($1.kcal ?? 0) }
        let trinken = h?.trinkenMl ?? (h?.getraenke ?? []).reduce(0) { $0 + ($1.mengeMl ?? 0) }

        let liste: [ErinnerungsSupplement] = supplements ?? (supplement ?? (h?.supplements ?? [])
            .first { $0.name.lowercased().contains("kreatin") }
            .map { ErinnerungsSupplement(name: $0.name, dosis: "5 g") }).map { [$0] } ?? []
        let supplementLagen = supplementStand(liste, stand: stand, eintraege: eintraege, ergebnisse: ergebnisse,
                                              jetzt: jetzt, kalender: kalender)

        let plan = stand?.training.planHeute
        let titel = trainingstag ?? plan.map { $0.titel.isEmpty ? "Training" : $0.titel }
        let text = (hinweis ?? plan?.hinweis ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let gesehen = h != nil && ((h?.kcal ?? 0) > 0 || (h?.trinkenMl ?? 0) > 0 || !mahlzeiten.isEmpty
                                   || !(h?.getraenke ?? []).isEmpty)
        var lage = ErinnerungsLage(
            tag: tag, trinkenMl: trinken, trinkenZiel: stand?.ziele.trinkenMl ?? 0, kcal: kcal,
            kcalZiel: stand.flatMap { $0.ziele.kcal }.flatMap { $0 > 0 ? $0 : nil }, kcalArt: kcalArt,
            eiweissG: h?.eiweissG ?? 0, eiweissZiel: stand?.ziele.eiweissG, letztesEssen: essen.max(),
            hinweis: text, trainingstag: titel,
            trainingEingetragen: heute.contains { $0.artVermutung == .training },
            irgendeinEintrag: gesehen || !heute.isEmpty)
        lage.supplements = supplementLagen
        lage.supplementPause = supplementPause
        return lage
    }
}
