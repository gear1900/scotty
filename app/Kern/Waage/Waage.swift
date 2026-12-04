import Foundation
import Observation

/// Eine Messung der Waage, wie Scotty sie ablegt (`Waage/messungen.json`, Vertrag 1.27).
public struct WaagenMessung: Codable, Hashable, Identifiable, Sendable {
    public var zeit: Date
    public var gewichtKg: Double
    public var impedanz20: [Double]?
    public var impedanz100: [Double]?
    public var koerperfettWaage: Double?
    public var skelettmuskelProzent: Double?
    public var viszeralfett: Int?

    public var id: Date { zeit }

    public init(zeit: Date, gewichtKg: Double, impedanz20: [Double]? = nil, impedanz100: [Double]? = nil,
                koerperfettWaage: Double? = nil) {
        self.zeit = zeit; self.gewichtKg = gewichtKg; self.impedanz20 = impedanz20; self.impedanz100 = impedanz100
        self.koerperfettWaage = koerperfettWaage
    }

    enum CodingKeys: String, CodingKey {
        case zeit, gewichtKg = "gewicht_kg", impedanz20 = "impedanz_20khz", impedanz100 = "impedanz_100khz"
        case koerperfettWaage = "koerperfett_waage", skelettmuskelProzent = "skelettmuskel_prozent", viszeralfett
    }

    /// Körperfett, wie die Waage es meldet. Scotty rechnet keinen eigenen Fettwert aus den Widerständen.
    public var koerperfett: Double? { koerperfettWaage }

    /// Magermasse als reine Umrechnung: Gewicht ohne den Fettanteil, den die Waage meldet.
    public var magermasseKg: Double? {
        koerperfettWaage.map { ((gewichtKg * (1 - $0 / 100)) * 10).rounded() / 10 }
    }
}

/// Die Waage: Kopplung, Verbindung, Live-Gewicht, Messungen. Die Bluetooth-Arbeit macht `WaagenBluetooth`.
@MainActor
@Observable
public final class Waage {
    public enum Verbindung: Equatable, Sendable {
        case nichtGekoppelt, bluetoothAus, keineErlaubnis, wartet, verbunden
    }

    public struct Fund: Identifiable, Hashable, Sendable {
        public var id: UUID
        public var name: String
        public var rssi: Int
        /// Sieht nach einer MorphoScan aus (Name, Herstellerkennung oder Dienst FFB0).
        public var passend: Bool
    }

    public private(set) var verbindung: Verbindung = .nichtGekoppelt
    /// Gewicht, während jemand draufsteht.
    public private(set) var liveKg: Double?
    public private(set) var messungen: [WaagenMessung] = []
    public private(set) var funde: [Fund] = []
    public private(set) var suchtGerade = false
    /// Die letzten Rohpakete (neueste zuletzt), nur im Speicher, für die Waagen-Seite.
    public private(set) var roh: [String] = []
    public private(set) var hinweis: String?

    @ObservationIgnored let speicher: UserDefaults
    @ObservationIgnored public let ordner: URL
    @ObservationIgnored public var messungenDatei: URL { ordner.appendingPathComponent("messungen.json") }
    /// Größe in cm und männlich ja/nein/unbekannt fürs Schätzen des Körperfetts.
    @ObservationIgnored public var koerperQuelle: (@MainActor () -> (groesseCm: Int?, maennlich: Bool?))?
    /// Alter in Jahren (für das Profil, das die Waage bekommt).
    @ObservationIgnored public var alterQuelle: (@MainActor () -> Int?)?
    /// Neue Messung (z. B. zum Spiegeln in den Ablageort).
    @ObservationIgnored public var beiMessung: (@MainActor (WaagenMessung) -> Void)?
    /// Zählt hoch, sobald jemand auf die Waage steigt (erstes Live-Gewicht nach einer Pause). Das Statusbild löst
    /// darauf aus.
    public private(set) var draufgestiegen = 0
    /// Zählt hoch, sobald eine Messung mit Körperwerten fertig ist (Fertig-Meldung in der Kamera).
    public private(set) var abgeschlossen = 0
    @ObservationIgnored private var funk: WaagenBluetooth?
    @ObservationIgnored private let mitFunk: Bool
    @ObservationIgnored private var letztesLive: Date?

    public var id: UUID? { speicher.string(forKey: "waageId").flatMap(UUID.init(uuidString:)) }
    public var name: String? { speicher.string(forKey: "waageName") }
    public var gekoppelt: Bool { id != nil }
    public var letzte: WaagenMessung? { messungen.last }

    /// `mitFunk: false` für Simulator, Demo und Tests.
    public init(ordner: URL, speicher: UserDefaults, mitFunk: Bool) {
        self.ordner = ordner
        self.speicher = speicher
        self.mitFunk = mitFunk
        if let d = try? Data(contentsOf: messungenDatei) {
            messungen = ((try? JSONFormat.dekodierer(.datei).decode([WaagenMessung].self, from: d)) ?? [])
                .sorted { $0.zeit < $1.zeit }
        }
        verbindung = gekoppelt ? .wartet : .nichtGekoppelt
    }

    /// Beim Start der App: Ist eine Waage gekoppelt, wartet Scotty im Hintergrund auf sie.
    public func starten() {
        guard mitFunk, gekoppelt else { return }
        holeFunk().verbindeGekoppelte()
    }

    // MARK: Koppeln

    public func sucheStarten() {
        funde = []
        guard mitFunk else { hinweis = "Bluetooth gibt es hier nicht (Simulator oder Demo)."; return }
        suchtGerade = true
        holeFunk().suche()
    }

    public func sucheBeenden() {
        suchtGerade = false
        funk?.sucheStoppen()
    }

    public func koppeln(_ fund: Fund) {
        sucheBeenden()
        speicher.set(fund.id.uuidString, forKey: "waageId")
        speicher.set(fund.name, forKey: "waageName")
        verbindung = .wartet
        holeFunk().verbindeGekoppelte()
    }

    public func vergessen() {
        funk?.trennen()
        speicher.removeObject(forKey: "waageId")
        speicher.removeObject(forKey: "waageName")
        verbindung = .nichtGekoppelt
        liveKg = nil
    }

    public func loeschen(_ m: WaagenMessung) {
        messungen.removeAll { $0.zeit == m.zeit }
        schreiben()
    }

    private func holeFunk() -> WaagenBluetooth {
        if let funk { return funk }
        let f = WaagenBluetooth(waage: self)
        funk = f
        return f
    }

    // MARK: Meldungen vom Funk

    func setzeVerbindung(_ v: Verbindung) {
        verbindung = gekoppelt ? v : (v == .bluetoothAus || v == .keineErlaubnis ? v : .nichtGekoppelt)
        if v != .verbunden { liveKg = nil }
    }

    func gefunden(_ fund: Fund) {
        if let i = funde.firstIndex(where: { $0.id == fund.id }) { funde[i] = fund } else { funde.append(fund) }
        funde.sort { ($0.passend ? 1 : 0, $0.rssi) > ($1.passend ? 1 : 0, $1.rssi) }
    }

    func rohpaket(merkmal: String, _ daten: [UInt8], zeit: Date = Zeitgeber.jetzt) {
        let zeile = "\(VertragsZeit.text(zeit)) \(merkmal) \(daten.map { String(format: "%02X", $0) }.joined(separator: " "))"
        roh.append(zeile)
        if roh.count > 40 { roh.removeFirst(roh.count - 40) }
    }

    func meldung(_ m: WaagenProtokoll.Meldung, jetzt: Date = Zeitgeber.jetzt) {
        switch m {
        case .live(let kg):
            if letztesLive.map({ jetzt.timeIntervalSince($0) > 20 }) ?? true { draufgestiegen += 1 }
            letztesLive = jetzt
            liveKg = kg
        case .ergebnis(let e):
            aufnehmen(e)
        case .sonstiges:
            break
        }
    }

    /// Ergebnis übernehmen. Doppelte (die Waage wiederholt bis zur Quittung) zählen einmal; kommen Widerstände kurz nach
    /// dem Gewicht (Renpho: etwa 16 s später), ergänzen sie dieselbe Messung.
    public func aufnehmen(_ e: WaagenErgebnis) {
        let zeit = Date(timeIntervalSince1970: e.zeit.timeIntervalSince1970.rounded(.down))
        var m: WaagenMessung
        if let i = messungen.lastIndex(where: { abs($0.zeit.timeIntervalSince(zeit)) < 90 }) {
            guard e.impedanz20 != nil || e.koerperfettWaage != nil, messungen[i].impedanz20 == nil else { return }
            m = messungen.remove(at: i)
            m.gewichtKg = e.gewichtKg
        } else {
            m = WaagenMessung(zeit: zeit, gewichtKg: e.gewichtKg)
        }
        m.impedanz20 = e.impedanz20 ?? m.impedanz20
        m.impedanz100 = e.impedanz100 ?? m.impedanz100
        m.koerperfettWaage = e.koerperfettWaage ?? m.koerperfettWaage
        m.skelettmuskelProzent = e.skelettmuskelProzent ?? m.skelettmuskelProzent
        m.viszeralfett = e.viszeralfett ?? m.viszeralfett
        messungen.append(m)
        messungen.sort { $0.zeit < $1.zeit }
        liveKg = nil
        if m.impedanz20 != nil || m.koerperfettWaage != nil { abgeschlossen += 1 }
        schreiben()
        beiMessung?(m)
    }

    private func schreiben() {
        if let d = try? JSONFormat.kodierer(.datei).encode(messungen) { try? Dateien.schreibeAtomar(d, nach: messungenDatei) }
    }

    /// Körperwerte je Tag für den Verlauf (`KoerperTag.tage`).
    public func koerperTage(zone: TimeZone = .current) -> [KoerperTag] { KoerperTag.tage(messungen, zone: zone) }

    /// Je Tag die erste volle Messung (mit Körperwerten), sonst die erste – im Format des Stands. Gleiche Regel wie
    /// `waage_tageswerte` im Auswerteskript des Mac-Wegs (nicht in diesem Repo).
    public func tageswerte(zone: TimeZone = .current) -> [Gewichtsmessung] {
        var jeTag: [String: WaagenMessung] = [:]
        for m in messungen {
            let tag = VertragsZeit.tagText(m.zeit, zone: zone)
            if let alt = jeTag[tag], alt.koerperfett != nil || m.koerperfett == nil { continue }
            jeTag[tag] = m
        }
        return jeTag.sorted { $0.key < $1.key }.map {
            Gewichtsmessung(datum: $0.key, kg: $0.value.gewichtKg, koerperfettProzent: $0.value.koerperfett)
        }
    }
}

/// Die Körperwerte eines Tages für den Verlauf: Fett und Muskel als Anteil und in Kilogramm.
public struct KoerperTag: Hashable, Identifiable, Sendable {
    public var datum: String
    public var gewichtKg: Double
    /// Körperfett in Prozent, wie die Waage es meldet.
    public var fettProzent: Double?
    /// Skelettmuskel in Prozent des Gewichts, wie die Waage ihn meldet.
    public var muskelProzent: Double?

    public var id: String { datum }
    public var tag: Date? { VertragsZeit.tag(datum) }
    public var fettKg: Double? { fettProzent.map { gewichtKg * $0 / 100 } }
    public var muskelKg: Double? { muskelProzent.map { gewichtKg * $0 / 100 } }

    public init(datum: String, gewichtKg: Double, fettProzent: Double? = nil, muskelProzent: Double? = nil) {
        self.datum = datum; self.gewichtKg = gewichtKg; self.fettProzent = fettProzent; self.muskelProzent = muskelProzent
    }

    /// Je Tag die erste Messung mit Körperwerten (wie `Waage.tageswerte`); Tage, an denen die Waage nur das Gewicht
    /// gemeldet hat, fehlen. Älteste zuerst.
    public static func tage(_ messungen: [WaagenMessung], zone: TimeZone = .current) -> [KoerperTag] {
        var jeTag: [String: KoerperTag] = [:]
        for m in messungen.sorted(by: { $0.zeit < $1.zeit }) where m.koerperfett != nil || m.skelettmuskelProzent != nil {
            let datum = VertragsZeit.tagText(m.zeit, zone: zone)
            guard jeTag[datum] == nil else { continue }
            jeTag[datum] = KoerperTag(datum: datum, gewichtKg: m.gewichtKg, fettProzent: m.koerperfett,
                                      muskelProzent: m.skelettmuskelProzent)
        }
        return jeTag.values.sorted { $0.datum < $1.datum }
    }
}
