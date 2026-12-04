import Foundation

/// Was heute schon an Erinnerungen kam (in Python `erinnerung_stand.json`), dazu die zuletzt geplanten
/// Mitteilungen. Liegt im Speicher der App; die Datei-URL kommt von außen.
public struct ErinnerungsZustand: Codable, Equatable, Sendable {
    public struct Gesendet: Codable, Equatable, Sendable {
        public var art: ErinnerungsArt
        public var zeit: Date
        /// Nur bei Supplements: welches. `nil` (alte Dateien, ein einzelnes Supplement) gilt für alle.
        public var name: String?
        public init(art: ErinnerungsArt, zeit: Date, name: String? = nil) { self.art = art; self.zeit = zeit; self.name = name }
    }

    public struct Geplant: Codable, Equatable, Sendable {
        public var art: ErinnerungsArt
        public var zeit: Date
        /// Nur bei Supplements: an welche die Mitteilung erinnert.
        public var namen: [String]?
        /// Nur beim Abendbericht: der Text der Mitteilung (F32, er steht ab 20:30 auch auf „Heute“).
        public var text: String?
        public init(art: ErinnerungsArt, zeit: Date, namen: [String]? = nil, text: String? = nil) {
            self.art = art; self.zeit = zeit; self.namen = namen; self.text = text
        }

        /// So wird eine eingetragene Mitteilung gemerkt.
        public init(_ p: GeplanteErinnerung) {
            self.init(art: p.art, zeit: p.zeit, namen: p.namen.isEmpty ? nil : p.namen,
                      text: p.art == .abendbericht ? p.text : nil)
        }
    }

    /// Ein Abendbericht, wie er in der Mitteilung stand (F32).
    public struct Abendbericht: Codable, Equatable, Sendable {
        /// `JJJJ-MM-TT`
        public var tag: String
        public var zeit: Date
        public var text: String
        public init(tag: String, zeit: Date, text: String) { self.tag = tag; self.zeit = zeit; self.text = text }
    }

    public static let aufhebenTage = 14

    public var version: Int
    /// Schlüssel `JJJJ-MM-TT`.
    public var tage: [String: [Gesendet]]
    /// Bis einschließlich dieses Tages (`JJJJ-MM-TT`) gibt es keine Erinnerungen (kaputte Datei: lieber keine als Dauerfeuer).
    public var gesperrtBis: String?
    public var warnung: String?
    /// Die Mitteilungen, die beim letzten Planen im System eingetragen wurden.
    public var geplant: [Geplant]
    /// Zugestellte Abendberichte je Tag (`JJJJ-MM-TT`), F32.
    public var abendberichte: [String: Abendbericht]

    public init(tage: [String: [Gesendet]] = [:], gesperrtBis: String? = nil, warnung: String? = nil,
                geplant: [Geplant] = [], abendberichte: [String: Abendbericht] = [:]) {
        self.version = 1; self.tage = tage; self.gesperrtBis = gesperrtBis; self.warnung = warnung
        self.geplant = geplant; self.abendberichte = abendberichte
    }

    enum CodingKeys: String, CodingKey { case version, tage, gesperrtBis = "gesperrt_bis", warnung, geplant, abendberichte }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decode(Int.self, forKey: .version)) ?? 1
        // Streng wie in Python: ein kaputtes `tage` macht die Datei kaputt (siehe `ErinnerungsSpeicher.laden`).
        tage = c.contains(.tage) ? try c.decode([String: [Gesendet]].self, forKey: .tage) : [:]
        gesperrtBis = try? c.decode(String.self, forKey: .gesperrtBis)
        warnung = try? c.decode(String.self, forKey: .warnung)
        geplant = (try? c.decode([Geplant].self, forKey: .geplant)) ?? []
        abendberichte = (try? c.decode([String: Abendbericht].self, forKey: .abendberichte)) ?? [:]
    }

    // MARK: Abfragen

    public func gesendet(am tag: String) -> [ErinnerungsArt] {
        var arten: [ErinnerungsArt] = []
        for e in tage[tag] ?? [] where !arten.contains(e.art) { arten.append(e.art) }
        return arten
    }

    /// Letzte heute verbuchte Sendung dieser Art und wie oft sie kam.
    public func letzte(_ art: ErinnerungsArt, am tag: String) -> (zeit: Date?, anzahl: Int) {
        let zeiten = (tage[tag] ?? []).filter { $0.art == art }.map(\.zeit)
        return (zeiten.max(), zeiten.count)
    }

    /// Wie `letzte(.supplement, …)`, aber nur für dieses Supplement (Sendungen ohne Namen zählen für jedes).
    public func letzteSupplement(_ name: String, am tag: String) -> (zeit: Date?, anzahl: Int) {
        let zeiten = (tage[tag] ?? []).filter { $0.art == .supplement && ($0.name == nil || $0.name == name) }.map(\.zeit)
        return (zeiten.max(), zeiten.count)
    }

    public func gesperrt(am tag: String) -> Bool { (gesperrtBis ?? "") >= tag && gesperrtBis != nil }

    /// Der Abendbericht für `tag`, wie er in der Mitteilung steht (F32): zugestellt oder noch eingetragen. Der feste Text
    /// der vorausgeplanten Berichte (`ErinnerungsPlan.abendberichtVorausText`) zählt nicht, er sagt in der App nichts.
    public func abendbericht(am tag: String, kalender: Calendar) -> Abendbericht? {
        let eingetragen = geplant.last {
            $0.art == .abendbericht && VertragsZeit.tagText($0.zeit, kalender: kalender) == tag
        }
        let b = abendberichte[tag] ?? eingetragen.flatMap { g in g.text.map { Abendbericht(tag: tag, zeit: g.zeit, text: $0) } }
        guard let b, !b.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              b.text != ErinnerungsPlan.abendberichtVorausText else { return nil }
        return b
    }

    // MARK: Verbuchen

    /// Verbucht eine Sendung. Dieselbe Art am selben Tag zählt nur einmal; das Supplement darf (stündlich
    /// eingestellt) wiederkommen, aber nicht zweimal innerhalb von 50 Minuten.
    public mutating func verbuchen(_ art: ErinnerungsArt, zeit: Date, kalender: Calendar, namen: [String] = []) {
        let tag = VertragsZeit.tagText(zeit, kalender: kalender)
        var liste = tage[tag] ?? []
        if art == .supplement {
            // Eine Mitteilung kann mehrere Supplements nennen: verbucht wird jedes, außer alle kamen gerade erst.
            let ziele: [String?] = namen.isEmpty ? [nil] : namen.map { $0 }
            let frisch = ziele.allSatisfy { n in
                let letzte = liste.filter { $0.art == art && (n == nil || $0.name == nil || $0.name == n) }.map(\.zeit).max()
                return letzte.map { zeit.timeIntervalSince($0) < ErinnerungsRegeln.wiederholenNach } ?? false
            }
            if frisch { return }
            for n in ziele { liste.append(Gesendet(art: art, zeit: zeit, name: n)) }
        } else if !liste.contains(where: { $0.art == art }) {
            liste.append(Gesendet(art: art, zeit: zeit))
        }
        tage[tag] = liste
        aufraeumen(heute: tag)
    }

    /// Alles, was bis `jetzt` geplant war, gilt als zugestellt und wird als gesendet verbucht; die Planliste ist danach
    /// leer (das neue Planen füllt sie neu). Einfach und robust: Es muss nicht gemeldet werden, ob iOS wirklich
    /// angezeigt hat (Fokus, Stumm, App im Vordergrund) – lieber eine Erinnerung zu wenig als eine doppelte.
    public mutating func geplantUebernehmen(jetzt: Date, kalender: Calendar) {
        for g in geplant.sorted(by: { $0.zeit < $1.zeit }) where g.zeit <= jetzt {
            verbuchen(g.art, zeit: g.zeit, kalender: kalender, namen: g.namen ?? [])
            if g.art == .abendbericht, let text = g.text {
                let tag = VertragsZeit.tagText(g.zeit, kalender: kalender)
                abendberichte[tag] = Abendbericht(tag: tag, zeit: g.zeit, text: text)
            }
        }
        geplant = []
    }

    /// Wirft Tage heraus, die älter als 14 Tage sind.
    public mutating func aufraeumen(heute tag: String) {
        let utc = TimeZone(identifier: "UTC") ?? .gmt
        guard let datum = VertragsZeit.tag(tag, zone: utc),
              let grenze = Calendar(identifier: .gregorian).date(byAdding: .day, value: -Self.aufhebenTage, to: datum)
        else { return }
        let g = VertragsZeit.tagText(grenze, zone: utc)
        tage = tage.filter { $0.key >= g }
        abendberichte = abendberichte.filter { $0.key >= g }
    }
}

/// Liest und schreibt den Zustand als JSON-Datei (Datei-URL von außen).
public enum ErinnerungsSpeicher {
    /// Fehlt die Datei, ist der Zustand leer. Eine kaputte Datei wird nach `<name>.kaputt-<Zeit>` verschoben; für den
    /// Rest des Tages gilt der Deckel als erreicht (kein Dauerfeuer), wie in Python.
    public static func laden(_ url: URL, jetzt: Date, kalender: Calendar = .current) -> ErinnerungsZustand {
        guard let daten = try? Data(contentsOf: url) else { return ErinnerungsZustand() }
        if let z = try? JSONFormat.dekodierer(.datei).decode(ErinnerungsZustand.self, from: daten) { return z }
        let stempel = Int(jetzt.timeIntervalSince1970)
        try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("kaputt-\(stempel)"))
        let tag = VertragsZeit.tagText(jetzt, kalender: kalender)
        let z = ErinnerungsZustand(gesperrtBis: tag,
                                   warnung: "Der Erinnerungsstand war kaputt und wurde beiseitegelegt; heute keine Erinnerungen mehr")
        speichern(z, in: url)
        return z
    }

    /// Nur lesen, ohne eine kaputte Datei beiseitezulegen (für Anzeigen wie den Abendbericht auf „Heute“).
    public static func lesen(_ url: URL) -> ErinnerungsZustand? {
        guard let daten = try? Data(contentsOf: url) else { return nil }
        return try? JSONFormat.dekodierer(.datei).decode(ErinnerungsZustand.self, from: daten)
    }

    @discardableResult
    public static func speichern(_ zustand: ErinnerungsZustand, in url: URL) -> Bool {
        guard let daten = try? JSONFormat.kodierer(.datei).encode(zustand) else { return false }
        return (try? Dateien.schreibeAtomar(daten, nach: url)) != nil
    }
}
