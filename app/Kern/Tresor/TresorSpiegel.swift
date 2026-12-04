import CryptoKit
import Foundation

/// Stand einer Datei (Änderungsdatum + Größe), um Änderungen ohne Lesen zu erkennen.
public struct TresorDateiStand: Codable, Equatable, Sendable {
    /// Sekunden seit 1970.
    public var datum: Double
    public var groesse: Int

    public init(datum: Double, groesse: Int) { self.datum = datum; self.groesse = groesse }

    /// Gleich bis auf Rundung (JSON, Dateisystem).
    func gleich(_ anderer: TresorDateiStand) -> Bool {
        groesse == anderer.groesse && abs(datum - anderer.datum) < 0.001
    }
}

/// Ergebnis eines Spiegel-Laufs.
public struct TresorBericht: Equatable, Sendable {
    public var geschrieben = 0
    public var geloescht = 0
    public var unveraendert = 0
    /// Lesbare Fehler („Pfad: Grund“). Der Lauf bricht bei einzelnen Dateien nicht ab.
    public var fehler: [String] = []
    public var zeitpunkt: Date

    public init(zeitpunkt: Date = Zeitgeber.jetzt) { self.zeitpunkt = zeitpunkt }
    public var ok: Bool { fehler.isEmpty }
}

/// Protokoll in Application Support: was liegt in welchem Stand im Tresor?
struct TresorProtokoll: Codable, Equatable {
    /// Pfad des Tresor-Ordners; wechselt er, wird alles neu geschrieben.
    var ordner: String = ""
    /// Prüfwert des Schlüssels, mit dem geschrieben wurde.
    var pruefwert: String = ""
    /// Quelle (relativer Pfad) → Stand der Quelldatei beim letzten Schreiben.
    var dateien: [String: TresorDateiStand] = [:]
    /// Rückmeldung (`<name>.json.tresor`) → Stand der Tresor-Datei beim letzten Einlesen.
    var gelesen: [String: TresorDateiStand] = [:]
    var zuletzt: Date?
}

/// Spiegelt die lokale Arbeitskopie verschlüsselt in den vom Nutzer gewählten Ordner
/// und liest Rückmeldungen einer eigenen KI von dort zurück.
///
/// - Ordner: Security-Scoped Bookmark in `UserDefaults` (`tresor.bookmark`), Zugriff je Lauf mit
///   `startAccessingSecurityScopedResource`.
/// - Jede Datei `<quelle>/<pfad>` liegt als `<tresor>/<pfad>.tresor` (Format `TresorFormat`). Nur Geändertes wird
///   neu geschrieben; in der Quelle gelöschte Dateien verschwinden auch im Tresor.
/// - `tresor.json` (unverschlüsselt) nennt Format und Prüfwert. Passt der Prüfwert nicht zum Schlüssel, schreibt
///   der Spiegel nichts (sonst lägen Dateien mit zwei Schlüsseln im Ordner).
/// - Fehler werden gesammelt, nie geworfen.
public actor TresorSpiegel {
    public static let bookmarkSchluessel = "tresor.bookmark"
    public static let ordnerNameSchluessel = "tresor.ordnername"

    public static var standardProtokoll: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Scotty/tresor-protokoll.json")
    }

    public let protokollDatei: URL
    private let schluesselQuelle: @Sendable () throws -> SymmetricKey?
    private var protokoll: TresorProtokoll
    public private(set) var letzterBericht: TresorBericht?
    /// Fehler des letzten Einlesens der Rückmeldungen.
    public private(set) var letzteEinleseFehler: [String] = []

    /// - Parameter schluessel: liefert den geltenden Schlüssel (Standard: Schlüsselbund).
    public init(protokollDatei: URL = TresorSpiegel.standardProtokoll,
                schluessel: @escaping @Sendable () throws -> SymmetricKey? = { try TresorSchluessel.laden() }) {
        self.protokollDatei = protokollDatei
        self.schluesselQuelle = schluessel
        if let d = try? Data(contentsOf: protokollDatei), let p = try? JSONFormat.dekodierer(.knapp).decode(TresorProtokoll.self, from: d) {
            protokoll = p
        } else {
            protokoll = TresorProtokoll()
        }
    }

    /// Zeitpunkt des letzten erfolgreichen Spiegelns (auch über Neustarts).
    public var zuletztGespiegelt: Date? { protokoll.zuletzt }

    // MARK: Ordner merken (Security-Scoped Bookmark)

    /// Bookmark-Daten für einen Ordner aus `.fileImporter`.
    public static func bookmarkDaten(fuer url: URL) throws -> Data {
        let zugriff = url.startAccessingSecurityScopedResource()
        defer { if zugriff { url.stopAccessingSecurityScopedResource() } }
        #if os(macOS)
        return try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
        return try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        #endif
    }

    /// Merkt Bookmark-Daten und Anzeigenamen in `UserDefaults`.
    public static func bookmarkSpeichern(_ daten: Data, name: String) {
        UserDefaults.standard.set(daten, forKey: bookmarkSchluessel)
        UserDefaults.standard.set(name, forKey: ordnerNameSchluessel)
    }

    /// Bookmark erzeugen und merken (Kurzform für die Ansicht).
    public static func ordnerMerken(_ url: URL) throws {
        bookmarkSpeichern(try bookmarkDaten(fuer: url), name: url.lastPathComponent)
    }

    public static func ordnerVergessen() {
        UserDefaults.standard.removeObject(forKey: bookmarkSchluessel)
        UserDefaults.standard.removeObject(forKey: ordnerNameSchluessel)
    }

    public static var gemerkterOrdnerName: String? { UserDefaults.standard.string(forKey: ordnerNameSchluessel) }

    /// Löst das Bookmark auf; erneuert es, wenn es veraltet ist.
    public static func gemerkterOrdner() -> URL? {
        guard let daten = UserDefaults.standard.data(forKey: bookmarkSchluessel) else { return nil }
        var veraltet = false
        #if os(macOS)
        let optionen: URL.BookmarkResolutionOptions = [.withSecurityScope]
        #else
        let optionen: URL.BookmarkResolutionOptions = []
        #endif
        guard let url = try? URL(resolvingBookmarkData: daten, options: optionen, relativeTo: nil,
                                 bookmarkDataIsStale: &veraltet) else { return nil }
        if veraltet, let neu = try? bookmarkDaten(fuer: url) {
            bookmarkSpeichern(neu, name: url.lastPathComponent)
        }
        return url
    }

    // MARK: Öffentliche Läufe

    /// Spiegelt `quelle` (in der Regel `Ablageort.documents`) in den gemerkten Ordner.
    @discardableResult
    public func spiegeln(quelle: URL) -> TresorBericht {
        var bericht = TresorBericht()
        guard let tresor = Self.gemerkterOrdner() else {
            bericht.fehler.append("Kein Tresor-Ordner gewählt.")
            letzterBericht = bericht
            return bericht
        }
        let schluessel: SymmetricKey
        do {
            guard let k = try schluesselQuelle() else {
                bericht.fehler.append("Kein Schlüssel im Schlüsselbund.")
                letzterBericht = bericht
                return bericht
            }
            schluessel = k
        } catch {
            bericht.fehler.append("Schlüssel: \(Self.text(error))")
            letzterBericht = bericht
            return bericht
        }
        let zugriff = tresor.startAccessingSecurityScopedResource()
        defer { if zugriff { tresor.stopAccessingSecurityScopedResource() } }
        return spiegeln(quelle: quelle, tresor: tresor, schluessel: schluessel)
    }

    /// Liest neue oder geänderte Rückmeldungen aus `<tresor>/Rueckmeldung/` als Klartext nach `ziel`
    /// (in der Regel `Ablageort.rueckmeldungOrdner`). Liefert die Dateinamen (z. B. `2026-11-26.json`).
    @discardableResult
    public func rueckmeldungenEinlesen(ziel: URL) -> [String] {
        guard let tresor = Self.gemerkterOrdner() else {
            letzteEinleseFehler = ["Kein Tresor-Ordner gewählt."]
            return []
        }
        guard let k = try? schluesselQuelle() else {
            letzteEinleseFehler = ["Kein Schlüssel im Schlüsselbund."]
            return []
        }
        let zugriff = tresor.startAccessingSecurityScopedResource()
        defer { if zugriff { tresor.stopAccessingSecurityScopedResource() } }
        return rueckmeldungenEinlesen(tresor: tresor, ziel: ziel, schluessel: k)
    }

    /// „Neuen Schlüssel erzeugen“: schreibt den ganzen Tresor mit neuem Schlüssel neu und ersetzt danach den alten
    /// im Schlüsselbund. Der alte Wiederherstellungscode (und damit der Zugang des Macs) ist danach wertlos.
    public func neuerSchluessel() throws -> TresorNeuerSchluessel.Bericht {
        guard let tresor = Self.gemerkterOrdner() else { throw TresorNeuerSchluessel.Fehler.keinOrdner }
        let zugriff = tresor.startAccessingSecurityScopedResource()
        defer { if zugriff { tresor.stopAccessingSecurityScopedResource() } }
        let (bericht, neu) = try TresorNeuerSchluessel.ausfuehren(ordner: tresor)
        // Protokoll bleibt gültig (Inhalte unverändert), nur der Prüfwert wechselt.
        protokoll.pruefwert = TresorFormat.pruefwert(neu)
        protokoll.ordner = Self.ordnerKennung(tresor)
        speichereProtokoll()
        return bericht
    }

    // MARK: Kern (ohne Bookmark, testbar)

    func spiegeln(quelle: URL, tresor: URL, schluessel: SymmetricKey, jetzt: Date = Zeitgeber.jetzt) -> TresorBericht {
        var bericht = TresorBericht(zeitpunkt: jetzt)
        defer { letzterBericht = bericht }
        let pruefwert = TresorFormat.pruefwert(schluessel)
        let infoURL = tresor.appendingPathComponent(TresorFormat.infoDatei)

        // Gehört der Ordner zu einem anderen Schlüssel? Dann nichts anfassen.
        var infoFehlt = true
        if Dateien.existiert(infoURL) || Self.platzhalterExistiert(infoURL) {
            guard let d = try? Dateien.koordiniertLesen(infoURL) else {
                bericht.fehler.append("\(TresorFormat.infoDatei) ist nicht lesbar. Nichts geschrieben.")
                return bericht
            }
            if let info = try? TresorInfo.lesen(d) {
                guard info.pruefwert == pruefwert else {
                    bericht.fehler.append("Der Ordner gehört zu einem anderen Schlüssel (\(info.pruefwert)). Nichts geschrieben.")
                    return bericht
                }
                infoFehlt = false
            }
        }

        let kennung = Self.ordnerKennung(tresor)
        if protokoll.ordner != kennung || protokoll.pruefwert != pruefwert {
            protokoll = TresorProtokoll(ordner: kennung, pruefwert: pruefwert, gelesen: protokoll.ordner == kennung ? protokoll.gelesen : [:])
        }

        let aktuell = Self.quellDateien(quelle)
        let plan = Self.plan(aktuell: aktuell, protokoll: protokoll.dateien) { pfad in
            Dateien.existiert(tresor.appendingPathComponent(pfad + TresorFormat.endung))
        }
        bericht.unveraendert = aktuell.count - plan.schreiben.count

        var seitSpeichern = 0
        for pfad in plan.schreiben {
            guard let stand = aktuell[pfad] else { continue }
            do {
                let klar = try Data(contentsOf: quelle.appendingPathComponent(pfad))
                let chiffre = try TresorFormat.verschluesseln(klar, pfad: pfad, schluessel: schluessel)
                try Dateien.koordiniertSchreiben(chiffre, nach: tresor.appendingPathComponent(pfad + TresorFormat.endung))
                protokoll.dateien[pfad] = stand
                bericht.geschrieben += 1
                seitSpeichern += 1
                if seitSpeichern >= 50 { speichereProtokoll(); seitSpeichern = 0 }
            } catch {
                bericht.fehler.append("\(pfad): \(Self.text(error))")
            }
        }
        for pfad in plan.loeschen {
            do {
                try Dateien.koordiniertLoeschen(tresor.appendingPathComponent(pfad + TresorFormat.endung))
                protokoll.dateien[pfad] = nil
                bericht.geloescht += 1
            } catch {
                bericht.fehler.append("\(pfad): \(Self.text(error))")
            }
        }

        if infoFehlt || bericht.geschrieben > 0 || bericht.geloescht > 0 {
            do {
                let info = TresorInfo(pruefwert: pruefwert, geschrieben: jetzt)
                try Dateien.koordiniertSchreiben(try info.json(), nach: infoURL)
            } catch {
                bericht.fehler.append("\(TresorFormat.infoDatei): \(Self.text(error))")
            }
        }
        if bericht.fehler.isEmpty { protokoll.zuletzt = jetzt }
        speichereProtokoll()
        return bericht
    }

    func rueckmeldungenEinlesen(tresor: URL, ziel: URL, schluessel: SymmetricKey) -> [String] {
        var fehler: [String] = []
        var neu: [String] = []
        defer { letzteEinleseFehler = fehler }
        let ordner = tresor.appendingPathComponent(TresorFormat.rueckmeldungOrdner, isDirectory: true)
        let fm = FileManager.default
        guard let namen = try? fm.contentsOfDirectory(atPath: ordner.path) else { return [] }
        let endung = ".json" + TresorFormat.endung

        // iCloud-Platzhalter (`.<name>.icloud`) zuerst anstoßen; das koordinierte Lesen wartet auf den Download.
        var kandidaten = Set<String>()
        for name in namen {
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                let echt = String(name.dropFirst().dropLast(".icloud".count))
                guard echt.hasSuffix(endung) else { continue }
                try? fm.startDownloadingUbiquitousItem(at: ordner.appendingPathComponent(echt))
                kandidaten.insert(echt)
            } else if !name.hasPrefix("."), name.hasSuffix(endung) {
                kandidaten.insert(name)
            }
        }

        for name in kandidaten.sorted() {
            let quelle = ordner.appendingPathComponent(name)
            let klarName = String(name.dropLast(TresorFormat.endung.count))
            let zielURL = ziel.appendingPathComponent(klarName)
            let stand = Self.stand(quelle)
            if let stand, let alt = protokoll.gelesen[name], alt.gleich(stand), Dateien.existiert(zielURL) { continue }
            do {
                let chiffre = try Dateien.koordiniertLesen(quelle)
                let klar = try TresorFormat.entschluesseln(chiffre, pfad: TresorFormat.rueckmeldungOrdner + "/" + klarName,
                                                         schluessel: schluessel)
                // Erst merken, dann prüfen: eine kaputte Datei wird erst nach einer Änderung erneut versucht.
                protokoll.gelesen[name] = Self.stand(quelle) ?? stand
                _ = try JSONFormat.dekodierer(.geraet).decode(Rueckmeldung.self, from: klar)
                if (try? Data(contentsOf: zielURL)) != klar {
                    try Dateien.schreibeAtomar(klar, nach: zielURL)
                    neu.append(klarName)
                }
            } catch let f as DecodingError {
                fehler.append("\(klarName): keine gültige Rückmeldung (\(f.localizedDescription))")
            } catch {
                fehler.append("\(klarName): \(Self.text(error))")
            }
        }
        speichereProtokoll()
        return neu
    }

    // MARK: Reine Teile

    /// Gehört dieser relative Pfad nicht in den Tresor? (`Rueckmeldung/`, `.tmp`, versteckte Teile)
    static func ausgeschlossen(_ pfad: String) -> Bool {
        let teile = pfad.split(separator: "/")
        guard let erster = teile.first else { return true }
        if erster == Substring(TresorFormat.rueckmeldungOrdner) { return true }
        if teile.contains(where: { $0.hasPrefix(".") }) { return true }
        return pfad.lowercased().hasSuffix(".tmp")
    }

    /// Alle Quelldateien (relativer Pfad, NFC) mit Stand.
    static func quellDateien(_ quelle: URL) -> [String: TresorDateiStand] {
        let fm = FileManager.default
        let basis = quelle.standardizedFileURL.resolvingSymlinksInPath().path
        let schluessel: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let e = fm.enumerator(at: quelle, includingPropertiesForKeys: schluessel, options: [.skipsHiddenFiles]) else {
            return [:]
        }
        var ergebnis: [String: TresorDateiStand] = [:]
        for case let url as URL in e {
            guard let werte = try? url.resourceValues(forKeys: Set(schluessel)), werte.isRegularFile == true else { continue }
            let voll = url.standardizedFileURL.resolvingSymlinksInPath().path
            guard voll.hasPrefix(basis + "/"), let rel = try? TresorFormat.normalisiert(String(voll.dropFirst(basis.count + 1))),
                  !ausgeschlossen(rel) else { continue }
            ergebnis[rel] = TresorDateiStand(datum: werte.contentModificationDate?.timeIntervalSince1970 ?? 0,
                                             groesse: werte.fileSize ?? 0)
        }
        return ergebnis
    }

    /// Was ist zu tun? Schreiben: neu, geändert oder im Tresor verschwunden. Löschen: im Protokoll, aber nicht mehr in
    /// der Quelle.
    static func plan(aktuell: [String: TresorDateiStand], protokoll: [String: TresorDateiStand],
                     imTresor: (String) -> Bool) -> (schreiben: [String], loeschen: [String]) {
        let schreiben = aktuell.keys.sorted().filter { pfad in
            guard let alt = protokoll[pfad], let jetzt = aktuell[pfad], alt.gleich(jetzt) else { return true }
            return !imTresor(pfad)
        }
        let loeschen = protokoll.keys.sorted().filter { aktuell[$0] == nil }
        return (schreiben, loeschen)
    }

    // MARK: Intern

    static func stand(_ url: URL) -> TresorDateiStand? {
        guard let w = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let d = w.contentModificationDate else { return nil }
        return TresorDateiStand(datum: d.timeIntervalSince1970, groesse: w.fileSize ?? 0)
    }

    static func ordnerKennung(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    static func platzhalterExistiert(_ url: URL) -> Bool {
        let p = url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
        return Dateien.existiert(p)
    }

    static func text(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private func speichereProtokoll() {
        if let d = try? JSONFormat.kodierer(.knapp).encode(protokoll) {
            try? Dateien.schreibeAtomar(d, nach: protokollDatei)
        }
    }
}
