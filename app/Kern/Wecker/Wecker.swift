import Foundation
import Observation

/// Ein Wecker, wie man ihn in Scotty plant. Klingeln lässt ihn das System (AlarmKit, siehe `WeckerPlaner`).
public struct Wecker: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// Weckzeit als Minuten nach Mitternacht.
    public var minuten: Int
    /// Wochentage (`Calendar`-Zählung: 1 = Sonntag … 7 = Samstag). Leer = einmalig am nächsten passenden Morgen.
    public var tage: Set<Int>
    public var an: Bool
    public var name: String?
    /// Stufe 2 (noch ohne Wirkung): so viele Minuten vor der Weckzeit darf Scotty im Leichtschlaf früher wecken.
    public var fensterMin: Int

    public init(id: UUID = UUID(), minuten: Int, tage: Set<Int>, an: Bool = true, name: String? = nil, fensterMin: Int = 0) {
        self.id = id; self.minuten = minuten; self.tage = tage; self.an = an; self.name = name; self.fensterMin = fensterMin
    }

    enum CodingKeys: String, CodingKey {
        case id, minuten, tage, an, name
        case fensterMin = "fenster_min"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        minuten = (try? c.decode(Int.self, forKey: .minuten)) ?? 7 * 60
        tage = Set((try? c.decode([Int].self, forKey: .tage)) ?? [])
        an = (try? c.decode(Bool.self, forKey: .an)) ?? true
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        fensterMin = (try? c.decode(Int.self, forKey: .fensterMin)) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(minuten, forKey: .minuten)
        try c.encode(tage.sorted(), forKey: .tage)
        try c.encode(an, forKey: .an)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encode(fensterMin, forKey: .fensterMin)
    }

    /// „06:30“
    public var uhrzeit: String { String(format: "%02d:%02d", minuten / 60, minuten % 60) }

    /// „Mo, Mi, Fr“, „Jeden Tag“, „Werktags“, „Wochenende“, „Einmalig“.
    public var tageText: String {
        if tage.isEmpty { return "Einmalig" }
        if tage.count == 7 { return "Jeden Tag" }
        if tage == [2, 3, 4, 5, 6] { return "Werktags" }
        if tage == [1, 7] { return "Wochenende" }
        return Wochentage.reihenfolge.filter(tage.contains).map(Wochentage.kurz).joined(separator: ", ")
    }
}

/// Wie eine Nacht endete.
public enum Aufwachart: String, Codable, Sendable {
    /// Aufgewacht, bevor der Wecker klingelte, oder es war gar keiner gestellt.
    case selbst
    /// Aufgewacht zur Weckzeit.
    case wecker
    /// Der Wecker klingelte, das Band sah aber noch deutlich länger Schlaf.
    case weitergeschlafen

    public var text: String {
        switch self {
        case .selbst: "von selbst"
        case .wecker: "vom Wecker"
        case .weitergeschlafen: "nach dem Wecker weitergeschlafen"
        }
    }

    public var symbol: String {
        switch self {
        case .selbst: "sun.max"
        case .wecker: "alarm"
        case .weitergeschlafen: "zzz"
        }
    }
}

/// Eine Nacht im Protokoll: wann aufgewacht, welcher Wecker stand, wie sie endete. Einmal festgehalten, nie neu
/// gerechnet – spätere Änderungen an den Weckern ändern alte Nächte nicht.
public struct AufwachNacht: Codable, Hashable, Identifiable, Sendable {
    /// Tag des Aufwachens, `JJJJ-MM-TT`.
    public var datum: String
    public var aufgewacht: Date
    /// Weckzeit, die an dem Morgen galt (`nil`: kein Wecker).
    public var weckzeit: Date?
    public var art: Aufwachart

    public var id: String { datum }

    public init(datum: String, aufgewacht: Date, weckzeit: Date?, art: Aufwachart) {
        self.datum = datum; self.aufgewacht = aufgewacht; self.weckzeit = weckzeit; self.art = art
    }
}

public enum WeckerRechnung {

    /// Faustwert: Wer bis zu so vielen Minuten vor der Weckzeit wach wird, gilt als „vom Wecker“ geweckt
    /// (das Band setzt das Schlafende nicht auf die Sekunde).
    public static let toleranzMin = 5.0
    /// Faustwert: Sieht das Band mehr als so viele Minuten nach der Weckzeit noch Schlaf, wurde weitergeschlafen.
    public static let weiterMin = 30.0

    /// Die früheste Weckzeit an einem Kalendertag (`nil`: an dem Tag klingelt nichts).
    public static func weckzeit(am tag: Date, wecker: [Wecker], kalender: Calendar) -> Date? {
        let wochentag = kalender.component(.weekday, from: tag)
        let start = kalender.startOfDay(for: tag)
        return wecker
            .filter { $0.an && $0.tage.contains(wochentag) }
            .compactMap { kalender.date(byAdding: .minute, value: $0.minuten, to: start) }
            .min()
    }

    /// Der nächste Wecker ab `jetzt` (bis zu acht Tage voraus). Einmalige Wecker klingeln am nächsten Morgen, an dem
    /// ihre Uhrzeit noch nicht vorbei ist.
    public static func naechster(_ wecker: [Wecker], jetzt: Date, kalender: Calendar) -> (wecker: Wecker, zeit: Date)? {
        var bester: (Wecker, Date)?
        for w in wecker where w.an {
            for versatz in 0...7 {
                guard let tag = kalender.date(byAdding: .day, value: versatz, to: kalender.startOfDay(for: jetzt)),
                      let zeit = kalender.date(byAdding: .minute, value: w.minuten, to: tag), zeit > jetzt else { continue }
                if !w.tage.isEmpty, !w.tage.contains(kalender.component(.weekday, from: tag)) { continue }
                if bester == nil || zeit < bester!.1 { bester = (w, zeit) }
                break
            }
        }
        return bester.map { (wecker: $0.0, zeit: $0.1) }
    }

    /// Wecker oder von selbst? Scotty kennt die Weckzeit und das Aufwachen laut Band, mehr braucht es nicht.
    public static func aufwachart(aufgewacht: Date, weckzeit: Date?) -> Aufwachart {
        guard let weckzeit else { return .selbst }
        let abstand = aufgewacht.timeIntervalSince(weckzeit) / 60
        if abstand < -toleranzMin { return .selbst }
        return abstand > weiterMin ? .weitergeschlafen : .wecker
    }

    /// Wann man einschlafen müsste, um bis zur Weckzeit den Schlafbedarf zu schaffen.
    public static func bettzeit(weckzeit: Date, bedarfMin: Int) -> Date {
        weckzeit.addingTimeInterval(-Double(bedarfMin) * 60)
    }

    /// „in 9 h 12 min“, „in 35 min“
    public static func inText(von jetzt: Date, bis zeit: Date) -> String {
        let m = max(0, Int((zeit.timeIntervalSince(jetzt) / 60).rounded()))
        if m >= 24 * 60 { return "in \(m / (24 * 60)) \(m / (24 * 60) == 1 ? "Tag" : "Tagen")" }
        return m >= 60 ? "in \(m / 60) h \(m % 60) min" : "in \(m) min"
    }

    /// Ob die App beim Öffnen die Wecker im System nachziehen soll: nie im Demo; sonst, wenn es Wecker gibt, das System
    /// noch welche hält oder die Erlaubnis da ist. `gestellt` und `erlaubt` werden nur gelesen, wenn es darauf ankommt.
    public static func sollAbgleichen(demo: Bool, wecker: [Wecker], gestellt: @autoclosure () -> Int,
                                      erlaubt: @autoclosure () -> Bool) -> Bool {
        !demo && (!wecker.isEmpty || gestellt() > 0 || erlaubt())
    }

    /// Nach dem Abgleich mit dem System: Einmalige Wecker, die schon geklingelt haben (`erledigt`), gehen aus.
    public static func nachAbgleich(_ wecker: [Wecker], erledigt: [UUID]) -> [Wecker] {
        wecker.map { w in
            var w = w
            if erledigt.contains(w.id) { w.an = false }
            return w
        }
    }
}

/// `Gesundheit/wecker.json` (Vertrag 1.24, schreibt nur die App): die geplanten Wecker und das Aufwach-Protokoll.
public struct WeckerDatei: Codable, Sendable {
    public var vertrag: Int
    public var geaendert: Date
    public var wecker: [Wecker]
    public var naechte: [AufwachNacht]
}

/// Die Wecker und das Aufwach-Protokoll, gespeichert in den lokalen Einstellungen.
@MainActor
@Observable
public final class WeckerSpeicher {
    @ObservationIgnored private let speicher: UserDefaults

    public var wecker: [Wecker] {
        didSet {
            if let d = try? JSONFormat.kodierer(.knapp).encode(wecker) { speicher.set(d, forKey: "wecker") }
        }
    }

    /// Neueste zuerst, höchstens 60 Nächte.
    public private(set) var naechte: [AufwachNacht] {
        didSet {
            if let d = try? JSONFormat.kodierer(.knappIso).encode(naechte) { speicher.set(d, forKey: "weckerNaechte") }
        }
    }

    public init(speicher: UserDefaults = .standard) {
        self.speicher = speicher
        wecker = speicher.data(forKey: "wecker").flatMap { try? JSONFormat.dekodierer(.knapp).decode([Wecker].self, from: $0) } ?? []
        naechte = speicher.data(forKey: "weckerNaechte")
            .flatMap { try? JSONFormat.dekodierer(.knappIso).decode([AufwachNacht].self, from: $0) } ?? []
    }

    public func nacht(_ datum: String) -> AufwachNacht? { naechte.first { $0.datum == datum } }

    /// Hält frische Nächte des Bandes fest (Aufwachen höchstens 36 Stunden her). Ältere Nächte bleiben ohne Eintrag:
    /// Für sie weiß Scotty nicht mehr, welcher Wecker damals stand. `true`, wenn etwas dazukam.
    @discardableResult
    public func nachtragen(band: [BandTag], jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> Bool {
        var neu = naechte
        for tag in band {
            guard let wach = tag.schlafBis, tag.schlafMin != nil, jetzt.timeIntervalSince(wach) >= 0,
                  jetzt.timeIntervalSince(wach) <= 36 * 3600 else { continue }
            let datum = VertragsZeit.tagText(wach, zone: kalender.timeZone)
            guard !neu.contains(where: { $0.datum == datum }) else { continue }
            let weckzeit = WeckerRechnung.weckzeit(am: wach, wecker: wecker, kalender: kalender)
            neu.append(AufwachNacht(datum: datum, aufgewacht: wach, weckzeit: weckzeit,
                                    art: WeckerRechnung.aufwachart(aufgewacht: wach, weckzeit: weckzeit)))
        }
        guard neu.count != naechte.count else { return false }
        naechte = Array(neu.sorted { $0.datum > $1.datum }.prefix(60))
        return true
    }

    /// Nur für Beispieldaten und Tests.
    public func setzeNaechte(_ liste: [AufwachNacht]) { naechte = liste.sorted { $0.datum > $1.datum } }

    public func datei(jetzt: Date = Zeitgeber.jetzt) -> WeckerDatei {
        WeckerDatei(vertrag: 1, geaendert: jetzt, wecker: wecker, naechte: naechte)
    }
}
