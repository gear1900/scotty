import Foundation

// Polar Loop (Band ohne Display) direkt per Bluetooth, ohne Polar-App. Diese Datei kennt das Polar-SDK nicht:
// hier stehen nur die eigenen Typen, die Datei für den Mac (`Gesundheit/band.json`, Vertrag 1.5) und die Rechnung.

/// Ein in der Nähe gefundenes Band (Suche beim Koppeln).
public struct BandFund: Sendable, Hashable, Identifiable {
    /// Geräte-Kennung von Polar (steht auch auf dem Band), z. B. „A1B2C3D4“.
    public let id: String
    public let name: String
    /// Empfangsstärke in dBm (näher an 0 = näher am iPhone).
    public let rssi: Int

    public init(id: String, name: String, rssi: Int) {
        self.id = id; self.name = name; self.rssi = rssi
    }
}

/// Ein Live-Messwert vom Band.
public struct PulsProbe: Sendable, Hashable {
    public let zeit: Date
    /// Schläge pro Minute; `nil`, wenn das Band gerade nichts misst (kein Hautkontakt).
    public let puls: Int?

    public init(zeit: Date, puls: Int?) {
        self.zeit = zeit; self.puls = puls
    }
}

/// Was der Treiber dem `Band` meldet.
public enum BandEreignis: Sendable, Equatable {
    case bluetooth(an: Bool)
    case verbindet(id: String)
    case verbunden(id: String, name: String)
    /// `hinweis`: Klartext, wenn der Nutzer etwas tun muss (z. B. Kopplung neu), sonst `nil`.
    case getrennt(id: String, hinweis: String?)
    /// Das Band kann jetzt Live-Puls liefern.
    case pulsBereit(id: String)
    /// Das Band kann jetzt gespeicherte Tage (Schlaf, Schritte, Puls) liefern.
    case datenBereit(id: String)
    case akku(prozent: Int)
    case laedt(Bool)
    /// Version der Software auf dem Band, z. B. „1.0.12“.
    case firmware(version: String)
}

/// Körperdaten, mit denen das Band rechnet (Kalorien, Aktivität, Schlafziel). Ohne Polar-App pflegt sie Scotty.
public struct BandKoerper: Sendable, Equatable {
    public var groesseCm: Int
    public var gewichtKg: Double
    public var schlafzielMin: Int
    public var geburt: Date
    public var maennlich: Bool
    public var pulsMax: Int
    public var ruhepuls: Int
    public var vo2Max: Int
    /// Polars Stufen 10 … 60 (gelegentlich … Profi).
    public var trainingsstufe: Int
    /// 1 meist sitzend, 2 meist stehend, 3 meist in Bewegung.
    public var alltag: Int

    public init(groesseCm: Int, gewichtKg: Double, schlafzielMin: Int, geburt: Date, maennlich: Bool, pulsMax: Int,
                ruhepuls: Int, vo2Max: Int, trainingsstufe: Int, alltag: Int) {
        self.groesseCm = groesseCm; self.gewichtKg = gewichtKg; self.schlafzielMin = schlafzielMin
        self.geburt = geburt; self.maennlich = maennlich; self.pulsMax = pulsMax; self.ruhepuls = ruhepuls
        self.vo2Max = vo2Max; self.trainingsstufe = trainingsstufe; self.alltag = alltag
    }

    /// Auf die Grenzen gestutzt, die das Band annimmt (sonst bricht das SDK ab).
    public var gestutzt: BandKoerper {
        var k = self
        k.groesseCm = min(240, max(90, groesseCm))
        k.gewichtKg = min(300, max(15, gewichtKg))
        k.schlafzielMin = min(660, max(300, schlafzielMin))
        k.pulsMax = min(240, max(100, pulsMax))
        k.ruhepuls = min(120, max(20, ruhepuls))
        k.vo2Max = min(95, max(10, vo2Max))
        k.trainingsstufe = [10, 20, 30, 40, 50, 60].min { abs($0 - trainingsstufe) < abs($1 - trainingsstufe) } ?? 10
        k.alltag = min(3, max(1, alltag))
        return k
    }
}

/// Kurze Rückmeldung auf „Größe aufs Band schreiben“ (F33, Gerätetest 1.12.: Bei Erfolg verschwand nur der Knopf,
/// bei Fehler blieb er stehen, eine Meldung gab es nie).
public struct BandMeldung: Sendable, Equatable {
    public var ok: Bool
    public var text: String

    public static func koerper(ok: Bool, groesseCm: Int) -> BandMeldung {
        ok ? BandMeldung(ok: true, text: "Gespeichert: Das Band rechnet jetzt mit \(groesseCm) cm.")
            : BandMeldung(ok: false, text: "Das Band hat die Größe nicht übernommen. Halte das iPhone nah ans Band und versuche es noch einmal.")
    }

    /// Schreiben gerade nicht möglich: nicht verbunden, Abgleich oder Update läuft.
    public static let koerperBesetzt = BandMeldung(
        ok: false, text: "Gerade geht das nicht: Das Band ist nicht verbunden oder gleicht ab. Versuche es gleich noch einmal.")
}

/// Ergebnis der Frage „Gibt es neue Software fürs Band?“.
public enum BandFirmwareStand: Sendable, Equatable {
    case aktuell
    case verfuegbar(version: String)
    case unklar(String)
}

/// Schritt eines laufenden Software-Updates.
public enum BandUpdateSchritt: Sendable, Equatable {
    case laedt
    case sichert
    case schreibt
    case schliesstAb
    case fertig
    case nichtNoetig
    case fehlgeschlagen(String)

    public var text: String {
        switch self {
        case .laedt: "Update wird bei Polar geladen"
        case .sichert: "Band wird gesichert und vorbereitet"
        case .schreibt: "Update wird aufs Band geschrieben"
        case .schliesstAb: "Band startet neu und spielt die Sicherung zurück"
        case .fertig: "Update fertig"
        case .nichtNoetig: "Das Band ist schon aktuell"
        case .fehlgeschlagen(let t): "Update fehlgeschlagen: \(t)"
        }
    }

    public var beendet: Bool {
        switch self {
        case .fertig, .nichtNoetig, .fehlgeschlagen: true
        default: false
        }
    }
}

/// Eine Nacht, wie das Band sie gespeichert hat.
public struct BandNacht: Sendable, Hashable {
    public var von: Date
    public var bis: Date
    /// Tag, zu dem die Nacht gehört (Tag des Aufwachens), `JJJJ-MM-TT`.
    public var datum: String
    /// Phasenwechsel: Sekunden seit `von` und die Phase, die dort beginnt.
    public var phasen: [(sekunden: Int, phase: Schlafphase)]

    public init(von: Date, bis: Date, datum: String, phasen: [(sekunden: Int, phase: Schlafphase)]) {
        self.von = von; self.bis = bis; self.datum = datum; self.phasen = phasen
    }

    public static func == (a: BandNacht, b: BandNacht) -> Bool {
        a.von == b.von && a.bis == b.bis && a.datum == b.datum
            && a.phasen.map(\.sekunden) == b.phasen.map(\.sekunden) && a.phasen.map(\.phase) == b.phasen.map(\.phase)
    }

    public func hash(into h: inout Hasher) {
        h.combine(von); h.combine(bis); h.combine(datum)
    }
}

public enum Schlafphase: String, Sendable, Hashable {
    case wach, leicht, tief, rem, unbekannt
}

/// Erholung über Nacht (Polar „Nightly Recharge“).
public struct BandErholung: Sendable, Hashable {
    public var datum: String
    /// Herzfrequenzvariabilität (RMSSD) in Millisekunden, Mittel der Nacht.
    public var hrvMs: Int?
    /// Mittlerer Abstand zwischen zwei Herzschlägen in Millisekunden.
    public var schlagAbstandMs: Int?
    /// Mittlerer Abstand zwischen zwei Atemzügen in Millisekunden.
    public var atemAbstandMs: Int?
    /// Polars Erholungsstufe 1 (sehr schlecht) bis 6 (sehr gut).
    public var stufe: Int?

    public init(datum: String, hrvMs: Int? = nil, schlagAbstandMs: Int? = nil, atemAbstandMs: Int? = nil, stufe: Int? = nil) {
        self.datum = datum; self.hrvMs = hrvMs; self.schlagAbstandMs = schlagAbstandMs
        self.atemAbstandMs = atemAbstandMs; self.stufe = stufe
    }
}

/// Ein gespeicherter Pulswert des Tages (das Band misst rund um die Uhr, meist alle 5 Minuten).
public struct BandPulsPunkt: Sendable, Hashable, Codable {
    /// Minute des Tages (0 … 1439).
    public var minute: Int
    public var puls: Int

    public init(minute: Int, puls: Int) {
        self.minute = minute; self.puls = puls
    }
}

/// Eine Trainingseinheit, die das Band von selbst erkannt und aufgezeichnet hat (Vertrag 1.13).
public struct BandEinheit: Codable, Hashable, Sendable {
    public var von: Date
    /// Dauer in Minuten.
    public var min: Int
    public var pulsMittel: Int?
    public var pulsMax: Int?
    /// Schritte während der Einheit (aus der Minuten-Aktivität des Bandes; `nil`: nicht gelesen).
    public var schritte: Int?
    /// In diese Zeit fällt mindestens ein Trainings-Eintrag aus Scotty (Gerätefoto, Sätze).
    public var mitTraining: Bool?

    public init(von: Date, min: Int, pulsMittel: Int? = nil, pulsMax: Int? = nil, schritte: Int? = nil,
                mitTraining: Bool? = nil) {
        self.von = von; self.min = min; self.pulsMittel = pulsMittel; self.pulsMax = pulsMax; self.schritte = schritte
        self.mitTraining = mitTraining
    }

    public enum Art: String, Sendable { case training, weg, bewegung }

    /// Ab so vielen Schritten je Minute im Schnitt gilt die Einheit als Weg. Reines Gehen liegt bei rund 100 je
    /// Minute; mit Ampeln und Pausen deutlich darunter. Faustwert aus eigenen Einheiten vom 22./23.11. (28–53 je Minute
    /// außerhalb des Studios, 23 im Studio), nicht an bekannten Wegen geeicht.
    public static let wegAbSchritteJeMinute = 30.0

    /// Training, wenn der Nutzer in dieser Zeit in Scotty trainiert hat (das weiß nur Scotty, nicht das Band). Sonst Weg bei
    /// vielen Schritten, sonst schlicht Bewegung. `nil`, solange weder Einträge noch Schritte bekannt sind.
    public var art: Art? {
        if mitTraining == true { return .training }
        guard let schritte, min > 0 else { return nil }
        return Double(schritte) / Double(min) >= Self.wegAbSchritteJeMinute ? .weg : .bewegung
    }

    public var bis: Date { von.addingTimeInterval(Double(min) * 60) }

    enum CodingKeys: String, CodingKey {
        case von, min, pulsMittel = "puls_mittel", pulsMax = "puls_max", schritte, art
        case mitTraining = "mit_training"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let v = c.zeit(.von) else {
            throw DecodingError.dataCorruptedError(forKey: .von, in: c, debugDescription: "von fehlt")
        }
        von = v
        min = c.ganz(.min) ?? 0
        pulsMittel = c.ganz(.pulsMittel); pulsMax = c.ganz(.pulsMax)
        schritte = c.ganz(.schritte)
        mitTraining = try? c.decodeIfPresent(Bool.self, forKey: .mitTraining)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(VertragsZeit.text(von), forKey: .von)
        try c.encode(min, forKey: .min)
        try c.encode(pulsMittel, forKey: .pulsMittel)
        try c.encode(pulsMax, forKey: .pulsMax)
        try c.encode(schritte, forKey: .schritte)
        try c.encode(mitTraining, forKey: .mitTraining)
        try c.encode(art?.rawValue, forKey: .art)
    }
}

/// Die Pulskurve einer Einheit in voller Auflösung. Sie liegt sonst nur auf dem Band und wird dort nach drei Tagen
/// gelöscht; Scotty legt sie als `Gesundheit/band_sekunden/<Beginn>.json` ab (Vertrag 1.15).
public struct BandSekunden: Codable, Sendable, Hashable {
    public var von: Date
    public var sekundenJeWert: Double
    /// 0 = keine Messung.
    public var werte: [Int]

    public init(von: Date, sekundenJeWert: Double, werte: [Int]) {
        self.von = von; self.sekundenJeWert = sekundenJeWert; self.werte = werte
    }

    /// `2026-11-23T05-50-48.json` (Ortszeit des Geräts, ohne Doppelpunkte).
    public func dateiname(zone: TimeZone) -> String {
        String(VertragsZeit.text(von, zone: zone).prefix(19)).replacingOccurrences(of: ":", with: "-") + ".json"
    }

    enum CodingKeys: String, CodingKey { case von, sekundenJeWert = "sekunden_je_wert", werte }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        von = c.zeit(.von) ?? Date(timeIntervalSince1970: 0)
        sekundenJeWert = c.zahl(.sekundenJeWert) ?? 1
        werte = (try? c.decode([Int].self, forKey: .werte)) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(VertragsZeit.text(von), forKey: .von)
        try c.encode(sekundenJeWert, forKey: .sekundenJeWert)
        try c.encode(werte, forKey: .werte)
    }
}

/// Puls einer Runde im Krafttraining (ein Satz, im Supersatz beide Sätze zusammen).
public struct PulsRunde: Sendable, Hashable {
    /// Zeit vom Abhaken der vorigen Runde bis der Puls wieder steigt (`nil` in der ersten Runde).
    public var pauseSek: Int?
    /// Tiefster Puls vor der Runde.
    public var start: Int
    public var spitze: Int

    public init(pauseSek: Int?, start: Int, spitze: Int) {
        self.pauseSek = pauseSek; self.start = start; self.spitze = spitze
    }
}

/// Eine Minute einer Einheit: mittlerer und höchster Puls, Schritte (`nil`: nicht gemessen bzw. nicht gelesen).
public struct BandMinute: Sendable, Hashable {
    public var puls: Int?
    public var pulsMax: Int?
    public var schritte: Int?

    public init(puls: Int? = nil, pulsMax: Int? = nil, schritte: Int? = nil) {
        self.puls = puls; self.pulsMax = pulsMax; self.schritte = schritte
    }
}

/// Alles, was ein Abgleich vom Band liest (Tage als `JJJJ-MM-TT`).
public struct BandRohdaten: Sendable {
    public var schritte: [String: Int] = [:]
    public var aktiveKcal: [String: Int] = [:]
    public var trainingKcal: [String: Int] = [:]
    public var grundKcal: [String: Int] = [:]
    public var naechte: [BandNacht] = []
    public var erholung: [BandErholung] = []
    public var puls: [String: [BandPulsPunkt]] = [:]
    /// Teile, die das Band nicht geliefert hat (für die Anzeige „Schlaf fehlt noch“), z. B. „Schlaf“.
    public var fehlt: [String] = []
    /// Vom Band erkannte und aufgezeichnete Trainingseinheiten je Tag.
    public var einheiten: [String: [BandEinheit]] = [:]
    /// Die Pulswerte der Einheiten, wie das Band sie aufgezeichnet hat (ein Wert je Sekunde).
    public var einheitSekunden: [BandSekunden] = []
    /// Puls je Minute der Einheiten (Schlüssel = Beginn der Einheit), um Wege vom Training zu trennen.
    public var einheitVerlauf: [Date: [BandMinute]] = [:]
    /// Schritte je Minute, wie das Band sie ablegt (`beginn` je Abschnitt, Schritte je `sekunden`).
    public var schrittAbschnitte: [(beginn: Date, sekunden: Int, schritte: [Int])] = []
    /// Hauttemperatur je Tagesdatei des Bandes: Sekunden seit Beginn der Messung und Grad Celsius.
    public var hautTemperatur: [String: [(sekunde: Int, grad: Double)]] = [:]
    /// Was das Band an Pulsdaten geliefert hat, als Klartext für die Anzeige (z. B. „Puls 2 Werte · Herzschläge 18.400“).
    public var gelesen: String?

    public init() {}
}

extension BandRechnung {
    /// Nachts speichert das Band keine fertigen Pulswerte, sondern die Abstände von Schlag zu Schlag (ms).
    /// Daraus wird der Puls in Schritten von fünf Minuten: Mittel der gültigen Abstände je Abschnitt.
    /// Ungültige Abstände (kein Hautkontakt, Lücke) zählen für die Zeit, aber nicht für den Puls.
    public static func pulsAusAbstaenden(startSekunde: Int, abstaende: [(ms: Int, gueltig: Bool)],
                                         raster: Int = 5) -> [BandPulsPunkt] {
        var summe: [Int: (ms: Int, n: Int)] = [:]
        var zeitMs = startSekunde * 1000
        for a in abstaende {
            guard a.ms > 0 else { continue }
            let minute = zeitMs / 60_000
            zeitMs += a.ms
            guard a.gueltig, (300...2000).contains(a.ms), minute < 1440 else { continue }
            let fach = minute / raster * raster
            let alt = summe[fach] ?? (0, 0)
            summe[fach] = (alt.ms + a.ms, alt.n + 1)
        }
        // Ein Abschnitt braucht genug Schläge, sonst ist das Mittel Zufall.
        return summe.filter { $0.value.n >= 20 }
            .map { BandPulsPunkt(minute: $0.key, puls: Int((60_000 / (Double($0.value.ms) / Double($0.value.n))).rounded())) }
            .sorted { $0.minute < $1.minute }
    }

    /// Gespeicherter Puls des Tages aus den Blöcken des Bandes. In Ruhe legt das Band alle fünf Minuten einen Block
    /// mit einem Wert ab; bei Belastung einen langen Block mit einem Wert je Sekunde (Polar-Doku: „60 samples/minute
    /// when high activity is detected“), der nur seine Startzeit trägt. Die Werte werden deshalb ab der Startzeit
    /// über die Dauer des Blocks verteilt (ein Punkt je Minute) – bis 2026-11-23 wurde der ganze Block zu einem
    /// einzigen Punkt gemittelt, und das Training fehlte in der Kurve.
    /// Ein Block reicht nie über den Beginn des nächsten hinaus: Dann lagen die Werte dichter als angenommen.
    /// Werte von 0 (keine Messung) zählen für die Zeit, aber nicht für den Puls.
    public static func pulsAusBloecken(_ bloecke: [(startSekunde: Int, werte: [Int])],
                                       sekundenJeWert: Double = 1) -> [BandPulsPunkt] {
        let sortiert = bloecke.filter { !$0.werte.isEmpty }.sorted { $0.startSekunde < $1.startSekunde }
        var summe: [Int: (puls: Int, n: Int)] = [:]
        for (i, b) in sortiert.enumerated() {
            var schritt = sekundenJeWert
            if b.werte.count > 1, i + 1 < sortiert.count {
                let platz = Double(sortiert[i + 1].startSekunde - b.startSekunde)
                if platz > 0, Double(b.werte.count) * schritt > platz { schritt = platz / Double(b.werte.count) }
            }
            for (j, w) in b.werte.enumerated() where w > 0 {
                let minute = Int((Double(b.startSekunde) + Double(j) * schritt) / 60)
                guard (0..<1440).contains(minute) else { continue }
                let alt = summe[minute] ?? (0, 0)
                summe[minute] = (alt.puls + w, alt.n + 1)
            }
        }
        return summe.map { BandPulsPunkt(minute: $0.key, puls: Int((Double($0.value.puls) / Double($0.value.n)).rounded())) }
            .sorted { $0.minute < $1.minute }
    }

    /// Werte aus Unterschieden von Wert zu Wert: An einem Stützpunkt (Stelle → Wert) beginnt die Zählung neu.
    /// Unsinnige Ergebnisse (außerhalb 1 … 250) werden zu 0 = keine Messung.
    public static func ausUnterschieden(_ unterschiede: [Int], stuetzen: [Int: Int]) -> [Int] {
        var wert = 0
        return unterschiede.enumerated().map { i, d in
            wert = (stuetzen[i] ?? wert) + d
            return (1...250).contains(wert) ? wert : 0
        }
    }

    /// Hauttemperatur der Nacht: Median der plausiblen Werte (25 … 40 °C). Reicht die Messung über mehr als zwölf
    /// Stunden (das Band misst den ganzen Tag, gezählt ab Mitternacht), zählen nur die Werte im Schlaf; ohne
    /// bekannte Nacht dann die Zeit von 1 bis 6 Uhr. Kürzere Messungen gelten ganz als Nacht.
    /// Zu wenige Werte (unter 6) ergeben nichts.
    public static func hautNacht(_ proben: [(sekunde: Int, grad: Double)], tagesbeginn: Date?,
                                 nacht: (von: Date, bis: Date)?) -> Double? {
        var werte = proben
        if let letzte = proben.map(\.sekunde).max(), letzte > 12 * 3600 {
            var von = 3600, bis = 6 * 3600
            if let nacht, let tagesbeginn {
                von = max(0, Int(nacht.von.timeIntervalSince(tagesbeginn)))
                bis = Int(nacht.bis.timeIntervalSince(tagesbeginn))
            }
            werte = proben.filter { $0.sekunde >= von && $0.sekunde <= bis }
        }
        let grad = werte.map(\.grad).filter { (25...40).contains($0) }.sorted()
        guard grad.count >= 6 else { return nil }
        let mitte = grad.count % 2 == 1 ? grad[grad.count / 2] : (grad[grad.count / 2 - 1] + grad[grad.count / 2]) / 2
        return (mitte * 100).rounded() / 100
    }

    /// So viele frühere Nächte braucht der Normalwert mindestens; mehr als vier Wochen zählen nicht.
    public static let hautNaechteMin = 7
    public static let hautNaechteMax = 28

    /// Abweichung der Nacht `datum` vom eigenen Normalwert (Median der bis zu 28 Nächte davor).
    /// `abweichung == nil`: Scotty lernt noch (`naechte` von `hautNaechteMin` vorhanden).
    public static func hautAbweichung(tage: [BandTag], datum: String) -> (abweichung: Double?, naechte: Int) {
        let davor = tage.filter { $0.datum < datum }.compactMap(\.hautTemp).suffix(hautNaechteMax).sorted()
        guard let heute = tage.first(where: { $0.datum == datum })?.hautTemp, davor.count >= hautNaechteMin else {
            return (nil, davor.count)
        }
        let normal = davor.count % 2 == 1 ? davor[davor.count / 2] : (davor[davor.count / 2 - 1] + davor[davor.count / 2]) / 2
        return (((heute - normal) * 10).rounded() / 10, davor.count)
    }

    /// Schritte in einem Zeitraum aus der Minuten-Aktivität (`beginn` je Abschnitt, Schritte je `sekunden`).
    public static func schritte(von: Date, bis: Date, abschnitte: [(beginn: Date, sekunden: Int, schritte: [Int])]) -> Int? {
        var summe = 0, getroffen = false
        for a in abschnitte where a.sekunden > 0 {
            for (i, s) in a.schritte.enumerated() {
                let t = a.beginn.addingTimeInterval(Double(i * a.sekunden))
                if t >= von, t < bis { summe += s; getroffen = true }
            }
        }
        return getroffen ? summe : nil
    }

    /// Schritte des Bands für Apple Health: in Stücken von `stueckSekunden` (Beginn als Sekunden seit 1970), nur Stücke
    /// mit Schritten. Wo das Band nichts zählte (abgelegt, am Ladekabel), bleibt eine Lücke, die Health mit dem iPhone
    /// füllt. Nie eine Tagessumme: Ein Eintrag über den ganzen Tag würde das iPhone in Health auch dort verdrängen.
    public static let stueckSekunden = 300

    public static func schrittStuecke(_ abschnitte: [(beginn: Date, sekunden: Int, schritte: [Int])],
                                      bis: Date? = nil) -> [Int: Int] {
        var aus: [Int: Int] = [:]
        for a in abschnitte where a.sekunden > 0 {
            for (i, s) in a.schritte.enumerated() where s > 0 {
                let t = a.beginn.addingTimeInterval(Double(i * a.sekunden))
                if let bis, t >= bis { continue }
                let stueck = Int(t.timeIntervalSince1970) / stueckSekunden * stueckSekunden
                aus[stueck, default: 0] += s
            }
        }
        return aus
    }

    public static let schrittDateiName = "band_schritte.json"

    public static func schrittStueckeLesen(_ datei: URL) -> [Int: Int] {
        guard let d = try? Data(contentsOf: datei), let m = try? JSONFormat.dekodierer(.knapp).decode([String: Int].self, from: d) else { return [:] }
        return m.reduce(into: [Int: Int]()) { if let k = Int($1.key) { $0[k] = $1.value } }
    }

    /// Neue Stücke über die gemerkten legen (neu gewinnt), ältere als `tage` fallen weg.
    public static func schrittStueckeMischen(_ alt: [Int: Int], _ neu: [Int: Int], jetzt: Date, tage: Int = 14) -> [Int: Int] {
        let grenze = Int(jetzt.timeIntervalSince1970) - tage * 86_400
        return alt.merging(neu) { _, n in n }.filter { $0.key >= grenze }
    }

    /// Vor dem Abhaken der ersten Runde gibt es keine Uhrzeit: So weit zurück sucht Scotty den Beginn höchstens.
    public static let ersteRundeSekunden = 240
    /// Der Puls steigt nach dem Satz oft noch kurz weiter: so lange nach dem Abhaken zählt die Spitze noch.
    public static let spitzeNachlaufSekunden = 20
    /// Geglättet wird über so viele Sekunden (einzelne Ausreißer sind keine Spitze).
    public static let rundenGlaettung = 15

    /// Abhak-Zeit je Runde: im Supersatz die spätere der beiden Übungen (oft werden beide nach dem zweiten Satz abgehakt).
    /// `nil`, wo keine Uhrzeit gespeichert ist.
    public static func rundenZeiten(_ t: TrainingsAngabe) -> [Date?] {
        let zweite = t.zweite?.saetze ?? []
        return (0..<Swift.max(t.saetze.count, zweite.count)).map { i in
            [i < t.saetze.count ? t.saetze[i].um : nil, i < zweite.count ? zweite[i].um : nil].compactMap { $0 }.max()
        }
    }

    /// Puls je Runde aus der Sekundenkurve des Bandes. Die Uhrzeit des Abhakens sagt nur, wo ungefähr die Runde
    /// liegt; gemessen wird an der Kurve selbst: Im Fenster von der Spitze der vorigen Runde bis kurz nach dem
    /// Abhaken sucht Scotty den größten Anstieg – sein Fuß ist der Start, sein Gipfel die Spitze. Die Pause ist die
    /// Zeit von der vorigen Spitze (Ende des Satzes) bis zum Start. So verfälscht spätes Abhaken nichts.
    /// `nil`, wo Uhrzeit oder Kurve fehlen.
    public static func pulsRunden(zeiten: [Date?], kurven: [BandSekunden], beginn: Date?) -> [PulsRunde?] {
        var vorher: Date?          // Abhaken der vorigen Runde
        var vorSpitze: Date?       // Zeitpunkt ihrer Spitze
        return zeiten.map { ende in
            guard let ende else { return nil }
            defer { vorher = ende }
            let fruehest = ende.addingTimeInterval(-Double(ersteRundeSekunden))
            let von = vorSpitze ?? vorher ?? Swift.max(beginn ?? fruehest, fruehest)
            guard von < ende, let k = kurven.first(where: {
                $0.von <= von && $0.von.addingTimeInterval(Double($0.werte.count) * $0.sekundenJeWert) >= ende
            }), k.sekundenJeWert > 0 else { vorSpitze = nil; return nil }
            func stelle(_ d: Date) -> Int { Int(d.timeIntervalSince(k.von) / k.sekundenJeWert) }
            let a = Swift.max(0, stelle(von))
            let z = Swift.min(k.werte.count - 1, stelle(ende.addingTimeInterval(Double(spitzeNachlaufSekunden))))
            guard a < z else { vorSpitze = nil; return nil }
            // Gleitendes Mittel über gültige Werte.
            let halb = Swift.max(1, Int(Double(rundenGlaettung) / k.sekundenJeWert / 2))
            func glatt(_ i: Int) -> Double? {
                let fenster = k.werte[Swift.max(0, i - halb)...Swift.min(k.werte.count - 1, i + halb)].filter { $0 > 0 }
                return fenster.isEmpty ? nil : Double(fenster.reduce(0, +)) / Double(fenster.count)
            }
            // Größter Anstieg: zu jedem Punkt der tiefste davor.
            var tief: (i: Int, wert: Double)?
            var bester: (tal: Int, talWert: Double, spitze: Int, spitzeWert: Double)?
            for i in a...z {
                guard let g = glatt(i) else { continue }
                if g < (tief?.wert ?? .infinity) { tief = (i, g) }
                if let t = tief, g - t.wert > (bester.map { $0.spitzeWert - $0.talWert } ?? -1) { bester = (t.i, t.wert, i, g) }
            }
            guard let r = bester else { vorSpitze = nil; return nil }
            let pause = (vorSpitze ?? vorher) == nil ? nil : Int((Double(r.tal - a) * k.sekundenJeWert).rounded())
            vorSpitze = k.von.addingTimeInterval(Double(r.spitze) * k.sekundenJeWert)
            return PulsRunde(pauseSek: pause, start: Int(r.talWert.rounded()), spitze: Int(r.spitzeWert.rounded()))
        }
    }

    /// Pulswerte einer Einheit je Minute zusammenfassen (Mittel und Höchstwert; 0 = keine Messung).
    public static func minuten(werte: [Int], sekundenJeWert: Double) -> [BandMinute] {
        guard sekundenJeWert > 0, !werte.isEmpty else { return [] }
        let anzahl = Int((Double(werte.count) * sekundenJeWert / 60).rounded(.up))
        var summe = Array(repeating: (s: 0, n: 0, hoch: 0), count: anzahl)
        for (i, w) in werte.enumerated() where w > 0 {
            let m = Swift.min(Int(Double(i) * sekundenJeWert / 60), anzahl - 1)
            summe[m] = (summe[m].s + w, summe[m].n + 1, Swift.max(summe[m].hoch, w))
        }
        return summe.map { $0.n > 0 ? BandMinute(puls: Int((Double($0.s) / Double($0.n)).rounded()), pulsMax: $0.hoch) : BandMinute() }
    }

    /// Ab so vielen Schritten je Minute (Mittel über drei Minuten) gilt eine Minute als Gehen.
    public static let gehtAbSchritte = 50.0
    /// So weit darf das Training über den ersten und letzten Eintrag hinausreichen (Umziehen, Aufwärmen, die Sätze
    /// nach dem letzten Foto, Dehnen), solange der Nutzer dabei nicht geht.
    public static let trainingsRandMinuten = 20
    /// Ohne Schritte ist der Rand geschätzt: wenig davor, die Sätze der letzten Übung danach.
    public static let randOhneSchritteVor = 5
    public static let randOhneSchritteNach = 15
    /// Aufwärmen: So weit darf der Puls einer Gehminute unter dem Mittel des Trainings liegen (Faustwert vom 23.11.:
    /// Hinweg um 110, Laufband 135–160, Trainingsmittel 145).
    public static let aufwaermenUnterMittel = 15
    /// Kürzere Reste am Anfang oder Ende sind kein eigener Weg.
    public static let wegMindestMinuten = 5

    /// Teilt eine Einheit des Bandes in Weg davor, Training und Weg danach. Das Training reicht vom ersten bis zum
    /// letzten Trainings-Eintrag aus Scotty (`zeiten`) und wird an beiden Rändern so weit verlängert, wie der Nutzer nicht
    /// geht – höchstens `trainingsRandMinuten`. Ohne Eintrag in der Einheit oder ohne Verlauf bleibt sie ganz.
    public static func teile(_ e: BandEinheit, verlauf: [BandMinute], zeiten: [Date]) -> [BandEinheit] {
        let drin = zeiten.filter { $0 >= e.von && $0 <= e.bis }
        let n = verlauf.count
        guard let erste = drin.min(), let letzte = drin.max(), n >= 2 * wegMindestMinuten else { return [e] }
        func stelle(_ d: Date) -> Int { Swift.min(Swift.max(Int(d.timeIntervalSince(e.von) / 60), 0), n - 1) }
        let hatSchritte = verlauf.contains { $0.schritte != nil }
        func geht(_ i: Int) -> Bool {
            let fenster = (Swift.max(0, i - 1)...Swift.min(n - 1, i + 1)).compactMap { verlauf[$0].schritte }
            guard !fenster.isEmpty else { return false }
            return Double(fenster.reduce(0, +)) / Double(fenster.count) >= gehtAbSchritte
        }
        var a = stelle(erste), b = stelle(letzte)
        var schritt = 0
        while a > 0, schritt < (hatSchritte ? trainingsRandMinuten : randOhneSchritteVor), !geht(a - 1) { a -= 1; schritt += 1 }
        schritt = 0
        while b < n - 1, schritt < (hatSchritte ? trainingsRandMinuten : randOhneSchritteNach), !geht(b + 1) { b += 1; schritt += 1 }
        // Aufwärmen auf dem Laufband sieht für das Band wie Gehen aus. Der Puls verrät es: Gehminuten direkt vor dem
        // Training, in denen der Puls schon nahe am Trainingsmittel liegt, gehören dazu (wieder höchstens 20 min).
        let kern = verlauf[a...b].compactMap(\.puls)
        if !kern.isEmpty {
            let grenze = kern.reduce(0, +) / kern.count - aufwaermenUnterMittel
            schritt = 0
            while a > 0, schritt < trainingsRandMinuten, let p = verlauf[a - 1].puls, p >= grenze { a -= 1; schritt += 1 }
        }
        if a < wegMindestMinuten { a = 0 }
        if n - 1 - b < wegMindestMinuten { b = n - 1 }
        func teil(_ bereich: Range<Int>, training: Bool) -> BandEinheit? {
            guard !bereich.isEmpty else { return nil }
            let m = verlauf[bereich]
            let puls = m.compactMap(\.puls), schritte = m.compactMap(\.schritte)
            return BandEinheit(von: e.von.addingTimeInterval(Double(bereich.lowerBound) * 60), min: bereich.count,
                               pulsMittel: puls.isEmpty ? nil : Int((Double(puls.reduce(0, +)) / Double(puls.count)).rounded()),
                               pulsMax: m.compactMap(\.pulsMax).max(),
                               schritte: schritte.isEmpty ? nil : schritte.reduce(0, +), mitTraining: training)
        }
        return [teil(0..<a, training: false), teil(a..<(b + 1), training: true), teil((b + 1)..<n, training: false)]
            .compactMap { $0 }
    }

    /// Wendet `teile` auf die frisch gelesenen Einheiten an und ersetzt in den Tagen alles, was in deren Zeit liegt.
    /// Fehlen Scottys Einträge inzwischen (aus der App geräumt), bleibt eine frühere Teilung stehen.
    public static func teileEinheiten(_ tage: [BandTag], roh: BandRohdaten, zeiten: [Date]) -> [BandTag] {
        tage.map { t in
            guard let frisch = roh.einheiten[t.datum], !frisch.isEmpty else { return t }
            var t = t
            for e in frisch {
                var verlauf = roh.einheitVerlauf[e.von] ?? []
                for i in verlauf.indices {
                    let beginn = e.von.addingTimeInterval(Double(i) * 60)
                    verlauf[i].schritte = schritte(von: beginn, bis: beginn.addingTimeInterval(60), abschnitte: roh.schrittAbschnitte)
                }
                let teile = teile(e, verlauf: verlauf, zeiten: zeiten)
                let vorhanden = t.einheiten.filter { $0.von >= e.von && $0.von < e.bis }
                if teile.count == 1, vorhanden.contains(where: { $0.mitTraining == true }),
                   !zeiten.contains(where: { $0 >= e.von && $0 <= e.bis }) { continue }
                var neu = teile
                if neu.count == 1 { neu[0] = vorhanden.first { $0.von == e.von } ?? e }
                t.einheiten = (t.einheiten.filter { !($0.von >= e.von && $0.von < e.bis) } + neu).sorted { $0.von < $1.von }
            }
            return t
        }
    }

    /// Wortstämme, an denen Scotty einen Text-Eintrag als Training erkennt: Ausdauer, Aufwärmen, Dehnen – alles,
    /// wozu es kein Gerätefoto und keine Sätze gibt. Verglichen wird ohne Groß-/Kleinschreibung und Umlaute.
    public static let trainingsWoerter = ["laufban", "warm lauf", "warmlauf", "warmgelauf", "warm gelauf", "einlauf", "auslauf",
                                          "aufwarm", "aufgewarm", "warm up", "warmup", "cooldown", "cool down", "dehn", "stretch",
                                          "mobili", "faszien", "blackroll", "cardio", "crosstrainer", "ergometer",
                                          "ruderger", "stepper", "seilspring", "joggen", "gejoggt", "ausradeln"]

    /// Ist ein Text ohne Foto ein Trainings-Eintrag (Laufband, Dehnen …)? Auch Namen aus dem Übungskatalog zählen.
    public static func istTrainingsText(_ text: String, uebungen: [String] = []) -> Bool {
        let t = Textform.glatt(text)
        return trainingsWoerter.contains { t.contains($0) }
            || uebungen.contains { let n = Textform.glatt($0); return n.count >= 5 && t.contains(n) }
    }

    /// Merkt an den Einheiten, ob der Nutzer in dieser Zeit in Scotty trainiert hat (`zeiten` = Trainings-Einträge).
    /// Ein einmal gesetztes „ja“ bleibt, auch wenn die Einträge später aus der App verschwinden.
    public static func mitTraining(_ tage: [BandTag], zeiten: [Date]) -> [BandTag] {
        tage.map { t in
            var t = t
            t.einheiten = t.einheiten.map { e in
                var e = e
                if zeiten.contains(where: { $0 >= e.von && $0 <= e.bis }) { e.mitTraining = true }
                else if e.mitTraining == nil { e.mitTraining = false }
                return e
            }
            return t
        }
    }

    /// Fasst die Pulswerte einer aufgezeichneten Einheit zusammen (Dauer, Mittel, Höchstwert). Werte von 0 zählen
    /// für die Dauer, nicht für den Puls. Unter einer Minute ist es keine Einheit.
    public static func einheit(von: Date, werte: [Int], sekundenJeWert: Double) -> BandEinheit? {
        let minuten = Int((Double(werte.count) * sekundenJeWert / 60).rounded())
        guard minuten >= 1 else { return nil }
        let gut = werte.filter { $0 > 0 }
        return BandEinheit(von: von, min: minuten,
                           pulsMittel: gut.isEmpty ? nil : Int((Double(gut.reduce(0, +)) / Double(gut.count)).rounded()),
                           pulsMax: gut.max())
    }

    /// Gespeicherte Pulswerte und Werte aus Schlagabständen zusammenführen: je Fünf-Minuten-Abschnitt gewinnt der
    /// gespeicherte Wert.
    public static func mischePuls(_ gespeichert: [BandPulsPunkt], _ ausAbstaenden: [BandPulsPunkt],
                                  raster: Int = 5) -> [BandPulsPunkt] {
        let belegt = Set(gespeichert.map { $0.minute / raster })
        return (gespeichert + ausAbstaenden.filter { !belegt.contains($0.minute / raster) }).sorted { $0.minute < $1.minute }
    }

    /// Genau ein Wert je Fünf-Minuten-Abschnitt (Mittel aller Punkte darin). Ohne das liegen mehrere Punkte im
    /// selben Abschnitt (mehrere Messungen, zwei Blöcke von Schlagabständen) und die Kurve zackt.
    public static func pulsRaster(_ punkte: [BandPulsPunkt], raster: Int = 5) -> [BandPulsPunkt] {
        var summe: [Int: (puls: Int, n: Int)] = [:]
        for p in punkte where (0..<1440).contains(p.minute) && p.puls > 0 {
            let fach = p.minute / raster * raster
            let alt = summe[fach] ?? (0, 0)
            summe[fach] = (alt.puls + p.puls, alt.n + 1)
        }
        return summe.map { BandPulsPunkt(minute: $0.key, puls: Int((Double($0.value.puls) / Double($0.value.n)).rounded())) }
            .sorted { $0.minute < $1.minute }
    }

    /// Lücken ohne Messung, die als Schätzung gezeichnet werden: länger als ein fehlender Wert, aber nicht so lang,
    /// dass eine Linie dazwischen nichts mehr aussagt (Band abgelegt).
    public static let lueckeAb = 10
    public static let lueckeBis = 240

    public static func pulsLuecken(_ punkte: [BandPulsPunkt]) -> [(von: BandPulsPunkt, bis: BandPulsPunkt)] {
        zip(punkte, punkte.dropFirst()).compactMap { a, b in
            let d = b.minute - a.minute
            return d > lueckeAb && d <= lueckeBis ? (a, b) : nil
        }
    }

    /// Wert an einer Minute: der nächste echte Messwert oder, mitten in einer Lücke, die gerade Linie dazwischen.
    /// `geschaetzt` sagt, ob es eine Schätzung ist. Sie kennt nur die Werte davor und danach, keine Belastung.
    public static func pulsAn(minute: Int, _ punkte: [BandPulsPunkt]) -> (punkt: BandPulsPunkt, geschaetzt: Bool)? {
        if let l = pulsLuecken(punkte).first(where: { minute > $0.von.minute + 5 && minute < $0.bis.minute - 5 }) {
            let anteil = Double(minute - l.von.minute) / Double(l.bis.minute - l.von.minute)
            let puls = Double(l.von.puls) + anteil * Double(l.bis.puls - l.von.puls)
            return (BandPulsPunkt(minute: minute, puls: Int(puls.rounded())), true)
        }
        return punkte.min { abs($0.minute - minute) < abs($1.minute - minute) }.map { ($0, false) }
    }

    /// Neue Lesung in die gemerkte Tageskurve einfügen: Abschnitte der neuen Lesung gewinnen, alle anderen bleiben.
    /// So verschwindet nichts, wenn das Band beim nächsten Abgleich nur noch einen Teil des Tages liefert.
    public static func pulsErgaenzen(_ gemerkt: [BandPulsPunkt], _ neu: [BandPulsPunkt], raster: Int = 5) -> [BandPulsPunkt] {
        let frisch = pulsRaster(neu, raster: raster)
        let belegt = Set(frisch.map { $0.minute / raster })
        return (pulsRaster(gemerkt, raster: raster).filter { !belegt.contains($0.minute / raster) } + frisch)
            .sorted { $0.minute < $1.minute }
    }
}

// MARK: - Datei für den Mac

/// `Gesundheit/band.json` nach Vertrag 1.5 (schreibt nur die App): die letzten 100 Tage vom Band, älteste zuerst.
public struct BandDatei: Codable, Hashable, Sendable {
    public var vertrag: Int
    public var erzeugt: Date
    public var geraet: String?
    public var akkuProzent: Int?
    /// Der eingestellte Schlafbedarf je Nacht (für die Schlafschuld).
    public var schlafbedarfMin: Int?
    public var tage: [BandTag]

    public init(erzeugt: Date, geraet: String?, akkuProzent: Int?, schlafbedarfMin: Int? = nil, tage: [BandTag]) {
        vertrag = vertragsVersion
        self.erzeugt = erzeugt; self.geraet = geraet; self.akkuProzent = akkuProzent
        self.schlafbedarfMin = schlafbedarfMin; self.tage = tage
    }

    enum CodingKeys: String, CodingKey {
        case vertrag, erzeugt, geraet, akkuProzent = "akku_prozent", schlafbedarfMin = "schlafbedarf_min", tage
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vertrag = c.ganz(.vertrag) ?? vertragsVersion
        erzeugt = c.zeit(.erzeugt) ?? Date(timeIntervalSince1970: 0)
        geraet = c.text(.geraet)
        akkuProzent = c.ganz(.akkuProzent)
        schlafbedarfMin = c.ganz(.schlafbedarfMin)
        tage = c.liste(.tage)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(vertrag, forKey: .vertrag)
        try c.encode(VertragsZeit.text(erzeugt), forKey: .erzeugt)
        try c.encode(geraet, forKey: .geraet)
        try c.encode(akkuProzent, forKey: .akkuProzent)
        try c.encode(schlafbedarfMin, forKey: .schlafbedarfMin)
        try c.encode(tage, forKey: .tage)
    }
}

/// Ein Tag in `band.json`. Schlaf und Erholung gehören zu dem Tag, an dem man aufwacht.
public struct BandTag: Codable, Hashable, Sendable, Identifiable {
    public var datum: String
    public var schritte: Int?
    public var aktiveKcal: Int?
    public var schlafMin: Int?
    public var schlafVon: Date?
    public var schlafBis: Date?
    public var leichtMin: Int?
    public var tiefMin: Int?
    public var remMin: Int?
    public var wachMin: Int?
    /// Herzfrequenzvariabilität der Nacht (RMSSD, ms).
    public var hrvMs: Int?
    /// Mittlerer Puls in der Nacht.
    public var pulsNacht: Int?
    public var atemProMin: Double?
    /// Polars Erholungsstufe 1 … 6.
    public var erholung: Int?
    public var pulsMin: Int?
    public var pulsMax: Int?
    public var pulsMittel: Int?
    /// Trainingseinheiten, die das Band an diesem Tag aufgezeichnet hat (älteste zuerst).
    public var einheiten: [BandEinheit] = []
    /// Hauttemperatur am Handgelenk in der Nacht (Median, °C). Aussagekräftig ist nur die Abweichung vom eigenen
    /// Normalwert (`BandRechnung.hautAbweichung`), nicht die Zahl selbst.
    public var hautTemp: Double?
    /// Kalorien laut Band neben `aktiveKcal`: aufgezeichnete Trainings und Grundumsatz (Vertrag 1.17).
    public var trainingKcal: Int?
    public var grundKcal: Int?

    public var id: String { datum }
    public var tag: Date? { VertragsZeit.tag(datum) }

    public init(datum: String) { self.datum = datum }

    enum CodingKeys: String, CodingKey {
        case datum, schritte, erholung
        case aktiveKcal = "aktive_kcal", schlafMin = "schlaf_min", schlafVon = "schlaf_von", schlafBis = "schlaf_bis"
        case leichtMin = "leicht_min", tiefMin = "tief_min", remMin = "rem_min", wachMin = "wach_min"
        case hrvMs = "hrv_ms", pulsNacht = "puls_nacht", atemProMin = "atem_pro_min"
        case pulsMin = "puls_min", pulsMax = "puls_max", pulsMittel = "puls_mittel", einheiten
        case hautTemp = "haut_temp", trainingKcal = "training_kcal", grundKcal = "grund_kcal"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        datum = c.text(.datum) ?? ""
        einheiten = c.liste(.einheiten)
        hautTemp = c.zahl(.hautTemp)
        trainingKcal = c.ganz(.trainingKcal); grundKcal = c.ganz(.grundKcal)
        schritte = c.ganz(.schritte); aktiveKcal = c.ganz(.aktiveKcal)
        schlafMin = c.ganz(.schlafMin); schlafVon = c.zeit(.schlafVon); schlafBis = c.zeit(.schlafBis)
        leichtMin = c.ganz(.leichtMin); tiefMin = c.ganz(.tiefMin); remMin = c.ganz(.remMin); wachMin = c.ganz(.wachMin)
        hrvMs = c.ganz(.hrvMs); pulsNacht = c.ganz(.pulsNacht); atemProMin = c.zahl(.atemProMin)
        erholung = c.ganz(.erholung)
        pulsMin = c.ganz(.pulsMin); pulsMax = c.ganz(.pulsMax); pulsMittel = c.ganz(.pulsMittel)
    }

    /// Schreibt alle Schlüssel, unbekannte Werte als `null`.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(datum, forKey: .datum)
        try c.encode(schritte, forKey: .schritte)
        try c.encode(aktiveKcal, forKey: .aktiveKcal)
        try c.encode(schlafMin, forKey: .schlafMin)
        try c.encode(schlafVon.map { VertragsZeit.text($0) }, forKey: .schlafVon)
        try c.encode(schlafBis.map { VertragsZeit.text($0) }, forKey: .schlafBis)
        try c.encode(leichtMin, forKey: .leichtMin)
        try c.encode(tiefMin, forKey: .tiefMin)
        try c.encode(remMin, forKey: .remMin)
        try c.encode(wachMin, forKey: .wachMin)
        try c.encode(hrvMs, forKey: .hrvMs)
        try c.encode(pulsNacht, forKey: .pulsNacht)
        try c.encode(atemProMin, forKey: .atemProMin)
        try c.encode(erholung, forKey: .erholung)
        try c.encode(pulsMin, forKey: .pulsMin)
        try c.encode(pulsMax, forKey: .pulsMax)
        try c.encode(pulsMittel, forKey: .pulsMittel)
        try c.encode(einheiten, forKey: .einheiten)
        try c.encode(hautTemp, forKey: .hautTemp)
        try c.encode(trainingKcal, forKey: .trainingKcal)
        try c.encode(grundKcal, forKey: .grundKcal)
    }

    public var istLeer: Bool {
        schritte == nil && aktiveKcal == nil && schlafMin == nil && hrvMs == nil && pulsNacht == nil
            && atemProMin == nil && erholung == nil && pulsMittel == nil && einheiten.isEmpty
    }
}

// MARK: - Rechnung

public enum BandRechnung {
    /// So viele Tage stehen in `band.json`.
    /// So viele Tage (heute mitgezählt) bleiben auf dem Band, wenn Scotty aufräumt.
    public static let behalteTage = 3
    /// So viele Tage hebt Scotty vom Band auf (für Schlaf und HRV im „Verlauf“ über drei Monate).
    public static let anzahlTage = 100
    /// Zwischen zwei Abgleichen mit dem Band liegen mindestens 15 Minuten (außer auf Knopfdruck).
    public static let abstand: TimeInterval = 15 * 60
    /// Ein Live-Wert gilt so lange als „jetzt“.
    public static let frischSekunden: TimeInterval = 8
    /// So lange zurück reicht die Live-Kurve.
    public static let verlaufSekunden: TimeInterval = 180

    public static func sollAbgleichen(zuletzt: Date?, jetzt: Date, erzwingen: Bool) -> Bool {
        guard !erzwingen, let zuletzt else { return true }
        return jetzt.timeIntervalSince(zuletzt) >= abstand
    }

    /// Minuten je Phase einer Nacht. Die letzte Phase läuft bis zum Aufwachen.
    public static func phasenMinuten(_ n: BandNacht) -> [Schlafphase: Int] {
        let gesamt = max(0, Int(n.bis.timeIntervalSince(n.von)))
        let sortiert = n.phasen.sorted { $0.sekunden < $1.sekunden }
        var sekunden: [Schlafphase: Int] = [:]
        for (i, p) in sortiert.enumerated() {
            let ende = i + 1 < sortiert.count ? sortiert[i + 1].sekunden : gesamt
            let dauer = max(0, min(ende, gesamt) - max(0, p.sekunden))
            sekunden[p.phase, default: 0] += dauer
        }
        return sekunden.mapValues { Int((Double($0) / 60).rounded()) }
    }

    /// Mischt frisch gelesene Rohdaten in die vorhandenen Tage: neue Werte ersetzen alte, was das Band nicht
    /// (mehr) liefert, bleibt stehen. Ergebnis: die letzten 100 Tage bis `jetzt`, älteste zuerst, ohne leere Tage.
    public static func tage(aus roh: BandRohdaten, vorhandene: [BandTag], jetzt: Date, kalender: Calendar) -> [BandTag] {
        var nach: [String: BandTag] = [:]
        for t in vorhandene where !t.datum.isEmpty { nach[t.datum] = t }
        func tag(_ d: String, _ aendere: (inout BandTag) -> Void) {
            var t = nach[d] ?? BandTag(datum: d)
            aendere(&t)
            nach[d] = t
        }
        for (d, s) in roh.schritte { tag(d) { $0.schritte = s } }
        for (d, k) in roh.aktiveKcal { tag(d) { $0.aktiveKcal = k } }
        for (d, k) in roh.trainingKcal { tag(d) { $0.trainingKcal = k } }
        for (d, k) in roh.grundKcal { tag(d) { $0.grundKcal = k } }
        // Je Tag zählt die längste Nacht (ein Mittagsschlaf überschreibt die Nacht nicht).
        let naechte = Dictionary(grouping: roh.naechte, by: \.datum)
            .compactMapValues { $0.max { $0.bis.timeIntervalSince($0.von) < $1.bis.timeIntervalSince($1.von) } }
        for (d, n) in naechte {
            let m = phasenMinuten(n)
            let wach = m[.wach] ?? 0
            let imBett = Int((n.bis.timeIntervalSince(n.von) / 60).rounded())
            tag(d) {
                $0.schlafVon = n.von; $0.schlafBis = n.bis
                $0.wachMin = wach
                $0.leichtMin = m[.leicht] ?? 0; $0.tiefMin = m[.tief] ?? 0; $0.remMin = m[.rem] ?? 0
                $0.schlafMin = max(0, imBett - wach)
            }
        }
        for e in roh.erholung {
            tag(e.datum) {
                if let h = e.hrvMs, h > 0 { $0.hrvMs = h }
                if let a = e.schlagAbstandMs, a > 0 { $0.pulsNacht = Int((60_000 / Double(a)).rounded()) }
                if let a = e.atemAbstandMs, a > 0 { $0.atemProMin = (600_000 / Double(a)).rounded() / 10 }
                if let s = e.stufe, s > 0 { $0.erholung = s }
            }
        }
        for (d, punkte) in roh.puls {
            let werte = punkte.map(\.puls).filter { $0 > 0 }
            guard !werte.isEmpty else { continue }
            tag(d) {
                $0.pulsMin = werte.min(); $0.pulsMax = werte.max()
                $0.pulsMittel = Int((Double(werte.reduce(0, +)) / Double(werte.count)).rounded())
            }
        }
        for (d, proben) in roh.hautTemperatur {
            let nacht = nach[d].flatMap { t in t.schlafVon.flatMap { v in t.schlafBis.map { (v, $0) } } }
            let beginn = VertragsZeit.tag(d).map { kalender.startOfDay(for: $0) }
            if let wert = hautNacht(proben, tagesbeginn: beginn, nacht: nacht) { tag(d) { $0.hautTemp = wert } }
        }
        // Einheiten: neu gelesene ersetzen die mit gleichem Beginn, alle anderen bleiben (das Band wird aufgeräumt).
        // Der Höchstpuls des Tages kommt aus den Einheiten, wenn er dort höher liegt als in den Fünf-Minuten-Mitteln.
        for (d, neu) in roh.einheiten where !neu.isEmpty {
            tag(d) {
                let beginne = Set(neu.map(\.von))
                let alt = Dictionary($0.einheiten.map { ($0.von, $0) }, uniquingKeysWith: { a, _ in a })
                // Schritte, die diesmal nicht gelesen wurden (älterer Tag), bleiben stehen.
                // Liegt schon ein Teil mitten in einer neu gelesenen Einheit, wurde sie früher geteilt (Weg/Training):
                // Dann bleibt die Teilung, bis `teileEinheiten` sie neu rechnet.
                let bisher = $0.einheiten
                let geteilt = Set(neu.filter { n in bisher.contains { $0.von > n.von && $0.von < n.bis } }.map(\.von))
                let frisch = neu.filter { !geteilt.contains($0.von) }.map { e -> BandEinheit in
                    var e = e
                    if e.schritte == nil { e.schritte = alt[e.von]?.schritte }
                    if e.mitTraining == nil { e.mitTraining = alt[e.von]?.mitTraining }
                    return e
                }
                $0.einheiten = ($0.einheiten.filter { !beginne.contains($0.von) || geteilt.contains($0.von) } + frisch)
                    .sorted { $0.von < $1.von }
                if let hoch = $0.einheiten.compactMap(\.pulsMax).max(), hoch > ($0.pulsMax ?? 0) { $0.pulsMax = hoch }
            }
        }
        let heute = kalender.startOfDay(for: jetzt)
        guard let start = kalender.date(byAdding: .day, value: -(anzahlTage - 1), to: heute) else { return [] }
        let von = VertragsZeit.tagText(start, zone: kalender.timeZone)
        let bis = VertragsZeit.tagText(heute, zone: kalender.timeZone)
        return nach.values.filter { $0.datum >= von && $0.datum <= bis && !$0.istLeer }.sorted { $0.datum < $1.datum }
    }

    // MARK: Schlafschuld

    /// Eine Nacht im 14-Tage-Fenster (`schlafMin == nil`: keine Messung).
    public struct SchuldNacht: Sendable, Equatable, Identifiable {
        public var datum: String
        public var schlafMin: Int?
        public var id: String { datum }
    }

    public struct Schlafschuld: Sendable, Equatable {
        /// Fehlender Schlaf über die gemessenen Nächte, nie unter 0.
        public var minuten: Int
        /// Nächte mit Messung im Fenster.
        public var naechte: Int
        public var bedarfMin: Int
        /// Die 14 Tage, älteste zuerst.
        public var fenster: [SchuldNacht]
        /// Unter drei Nächten ist die Zahl nicht aussagekräftig.
        public var belastbar: Bool { naechte >= 3 }
    }

    public static let schuldTage = 14

    /// Schlafschuld = Summe aus (Bedarf − geschlafen) über die letzten 14 Nächte. Nächte mit mehr Schlaf als Bedarf
    /// bauen ab, Nächte ohne Messung zählen nicht mit. Bewusst einfach, damit man die Zahl nachrechnen kann.
    public static func schlafschuld(tage: [BandTag], bedarfMin: Int, jetzt: Date, kalender: Calendar) -> Schlafschuld {
        let nach = Dictionary(tage.map { ($0.datum, $0) }, uniquingKeysWith: { _, neu in neu })
        let heute = kalender.startOfDay(for: jetzt)
        var fenster: [SchuldNacht] = []
        for zurueck in stride(from: schuldTage - 1, through: 0, by: -1) {
            guard let tag = kalender.date(byAdding: .day, value: -zurueck, to: heute) else { continue }
            let datum = VertragsZeit.tagText(tag, zone: kalender.timeZone)
            fenster.append(SchuldNacht(datum: datum, schlafMin: nach[datum]?.schlafMin))
        }
        let gemessen = fenster.compactMap(\.schlafMin)
        let summe = gemessen.reduce(0) { $0 + (bedarfMin - $1) }
        return Schlafschuld(minuten: max(0, summe), naechte: gemessen.count, bedarfMin: bedarfMin, fenster: fenster)
    }

    // MARK: Schlafbedarf lernen

    public struct GelernterBedarf: Sendable, Equatable {
        /// Geschätzter Bedarf (auf Viertelstunden gerundet); `nil`, solange zu wenige Nächte da sind.
        public var minuten: Int?
        /// Gemessene Nächte im Fenster und wie viele davon mit guter Erholung.
        public var naechte: Int
        public var gute: Int
    }

    public static let bedarfTage = 28
    public static let bedarfMindestNaechte = 14
    public static let bedarfMindestGute = 5

    /// Schlafbedarf aus den eigenen Nächten (letzte 28 Tage): Mittel der Schlafdauer in den Nächten, nach denen die
    /// Erholung gut war. „Gut“ heißt: Polars Erholungsstufe mindestens 4 von 6; fehlt sie, HRV mindestens am eigenen
    /// Median. Erst ab 14 gemessenen Nächten, davon 5 gute; Ergebnis zwischen 6,5 und 9,5 Stunden. Ein Faustverfahren
    /// nach dem Muster von Whoop und Garmin (Grundwert aus dem eigenen Verlauf), keine Messung.
    public static func schlafbedarf(tage: [BandTag], jetzt: Date, kalender: Calendar) -> GelernterBedarf {
        let heute = kalender.startOfDay(for: jetzt)
        guard let start = kalender.date(byAdding: .day, value: -(bedarfTage - 1), to: heute) else {
            return GelernterBedarf(minuten: nil, naechte: 0, gute: 0)
        }
        let von = VertragsZeit.tagText(start, zone: kalender.timeZone)
        let bis = VertragsZeit.tagText(heute, zone: kalender.timeZone)
        // Unter drei Stunden ist es ein Nickerchen oder eine kaputte Messung.
        let naechte = tage.filter { $0.datum >= von && $0.datum <= bis && ($0.schlafMin ?? 0) >= 180 }
        let hrv = naechte.compactMap(\.hrvMs).sorted()
        let hrvMedian = hrv.isEmpty ? nil : hrv[hrv.count / 2]
        let gute = naechte.filter { n in
            if let e = n.erholung { return e >= 4 }
            if let h = n.hrvMs, let m = hrvMedian { return h >= m }
            return false
        }
        guard naechte.count >= bedarfMindestNaechte, gute.count >= bedarfMindestGute else {
            return GelernterBedarf(minuten: nil, naechte: naechte.count, gute: gute.count)
        }
        let mittel = Double(gute.compactMap(\.schlafMin).reduce(0, +)) / Double(gute.count)
        let gerundet = Int((mittel / 15).rounded()) * 15
        return GelernterBedarf(minuten: min(570, max(390, gerundet)), naechte: naechte.count, gute: gute.count)
    }

    public static func schuldEinordnung(minuten: Int) -> String {
        switch minuten {
        case ..<60: "ausgeschlafen"
        case ..<300: "leicht im Minus"
        case ..<600: "deutlich im Minus"
        default: "stark im Minus"
        }
    }

    // MARK: Live-Puls

    public struct PulsSpanne: Sendable, Equatable {
        public var min: Int
        public var max: Int
        public var mittel: Int
    }

    /// Hält nur die letzten `verlaufSekunden` und hängt den neuen Wert an (Aussetzer ohne Wert bleiben als Lücke).
    public static func verlauf(_ alt: [PulsProbe], plus neu: PulsProbe) -> [PulsProbe] {
        let grenze = neu.zeit.addingTimeInterval(-verlaufSekunden)
        var r = alt.filter { $0.zeit >= grenze && $0.zeit <= neu.zeit }
        r.append(neu)
        return r
    }

    public static func spanne(_ proben: [PulsProbe]) -> PulsSpanne? {
        let werte = proben.compactMap(\.puls)
        guard let lo = werte.min(), let hi = werte.max() else { return nil }
        return PulsSpanne(min: lo, max: hi, mittel: Int((Double(werte.reduce(0, +)) / Double(werte.count)).rounded()))
    }

    /// Der letzte Wert, wenn er noch frisch ist.
    public static func aktuell(_ proben: [PulsProbe], jetzt: Date) -> Int? {
        guard let letzte = proben.last, jetzt.timeIntervalSince(letzte.zeit) <= frischSekunden else { return nil }
        return letzte.puls
    }

    /// Einordnung des Live-Pulses gegen den eigenen Nachtpuls: Klartext statt Zonen-Nummern.
    public static func einordnung(puls: Int, nachtpuls: Int?) -> String {
        let ruhe = nachtpuls ?? 58
        switch puls - ruhe {
        case ..<8: return "Ruhe"
        case ..<25: return "entspannt"
        case ..<50: return "in Bewegung"
        case ..<80: return "angestrengt"
        default: return "sehr hoch"
        }
    }
}

// MARK: - Puls der Nacht

/// Ein Pulswert der Nacht mit echter Uhrzeit (die Nacht geht über Mitternacht, `BandPulsPunkt` kennt nur den Tag).
public struct NachtPulsPunkt: Codable, Hashable, Sendable, Identifiable {
    public var zeit: Date
    public var puls: Int
    public var id: Date { zeit }

    public init(zeit: Date, puls: Int) { self.zeit = zeit; self.puls = puls }
}

extension BandRechnung {
    /// So viele Nächte hebt Scotty als Kurve auf.
    public static let nachtPulsNaechte = 14

    /// Die Pulswerte zwischen Einschlafen und Aufwachen, aus den Tageskurven beider Tage (`puls`: Datum → Werte).
    public static func nachtPuls(von: Date, bis: Date, puls: [String: [BandPulsPunkt]], kalender: Calendar) -> [NachtPulsPunkt] {
        guard bis > von else { return [] }
        var aus: [NachtPulsPunkt] = []
        var tag = kalender.startOfDay(for: von)
        while tag <= bis {
            for p in puls[VertragsZeit.tagText(tag, zone: kalender.timeZone)] ?? [] where p.puls > 0 {
                guard let zeit = kalender.date(byAdding: .minute, value: p.minute, to: tag), zeit >= von, zeit <= bis else { continue }
                aus.append(NachtPulsPunkt(zeit: zeit, puls: p.puls))
            }
            guard let naechster = kalender.date(byAdding: .day, value: 1, to: tag) else { break }
            tag = naechster
        }
        return nachtPulsErgaenzen([], aus)
    }

    /// Neue Lesung in die gemerkte Nachtkurve einfügen: je Fünf-Minuten-Abschnitt gewinnt die neue Lesung, alle
    /// anderen bleiben (das Band liefert den Vortag später nur noch teilweise oder gar nicht mehr).
    public static func nachtPulsErgaenzen(_ gemerkt: [NachtPulsPunkt], _ neu: [NachtPulsPunkt], raster: Int = 5) -> [NachtPulsPunkt] {
        func fach(_ p: NachtPulsPunkt) -> Int { Int(p.zeit.timeIntervalSince1970) / (raster * 60) }
        var summe: [Int: (puls: Int, n: Int)] = [:]
        for p in neu { let a = summe[fach(p)] ?? (0, 0); summe[fach(p)] = (a.puls + p.puls, a.n + 1) }
        var jeFach: [Int: Int] = [:]
        for p in gemerkt where summe[fach(p)] == nil { jeFach[fach(p)] = p.puls }
        for (f, s) in summe { jeFach[f] = Int((Double(s.puls) / Double(s.n)).rounded()) }
        return jeFach.map { NachtPulsPunkt(zeit: Date(timeIntervalSince1970: Double($0.key * raster * 60)), puls: $0.value) }
            .sorted { $0.zeit < $1.zeit }
    }

    /// Gemerkte Kurven nachführen: jede Nacht mit Einschlaf- und Aufwachzeit bekommt die Werte der neuen Lesung,
    /// Werte außerhalb der (inzwischen vielleicht geänderten) Schlafzeit fallen weg, es bleiben die letzten Nächte.
    public static func nachtPulsNachfuehren(_ gemerkt: [String: [NachtPulsPunkt]], tage: [BandTag],
                                            puls: [String: [BandPulsPunkt]], kalender: Calendar) -> [String: [NachtPulsPunkt]] {
        var aus = gemerkt
        for t in tage {
            guard let von = t.schlafVon, let bis = t.schlafBis else { continue }
            let neu = nachtPuls(von: von, bis: bis, puls: puls, kalender: kalender)
            let kurve = nachtPulsErgaenzen((aus[t.datum] ?? []).filter { $0.zeit >= von && $0.zeit <= bis }, neu)
            if !kurve.isEmpty { aus[t.datum] = kurve }
        }
        let behalten = Set(aus.keys.sorted().suffix(nachtPulsNaechte))
        return aus.filter { behalten.contains($0.key) }
    }
}
