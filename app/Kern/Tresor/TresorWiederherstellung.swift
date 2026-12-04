import CryptoKit
import Foundation

/// „Aus einem Tresor wiederherstellen“: holt Daten und Einstellungen aus einem Tresor-Ordner zurück, zum Beispiel
/// auf einem neuen iPhone oder aus dem Export einer anderen App im selben Format.
///
/// Zwei Schritte, damit nichts gegen die laufende App arbeitet:
/// 1. `vorbereiten` (in der App, nach Ordnerwahl und Code): entschlüsselt alle Dateien nach
///    `<basis>/Wiederherstellung/` und setzt zuletzt die Marke `.bereit`.
/// 2. `anwendenFallsBereit` (beim nächsten Start, bevor irgendetwas gelesen wird): führt die Dateien mit dem Bestand
///    zusammen und räumt den Ordner weg.
///
/// Zusammenführen heißt **ergänzen, nie ersetzen**:
/// - Einträge (`Eingang/<id>.json`): neu, oder wenn die Revision im Tresor höher ist; Fotos, wenn sie fehlen.
/// - Einstellungen (`Sicherung/einstellungen.plist`): nur Schlüssel, die es noch nicht gibt, nie `TresorSicherung.ausgeschlossen`.
/// - Geräte-Gedächtnis und Waagen-Messungen: Listen vereinigt, Doppelte fallen weg. Text-Gedächtnis: vereinigt,
///   bei gleichen Schlüsseln gilt der Bestand.
/// - Alles andere (Geräte-Auswertungen, Band, Befinden, Wecker, Statusbilder, Labor …): nur wenn die Datei fehlt.
/// - `Stand/` und `Profil/` schreibt Scotty selbst neu; sie werden übersprungen.
public enum TresorWiederherstellung {
    public static let ordnerName = "Wiederherstellung"
    static let bereitMarke = ".bereit"
    /// Ergebnis der letzten Wiederherstellung (Text für die Oberfläche), in `UserDefaults`.
    public static let ergebnisSchluessel = "tresorWiederherstellung.ergebnis"

    public enum Fehler: Error, Equatable, LocalizedError {
        case keinTresor
        case fremdesFormat(String)
        case falscherSchluessel
        case leer

        public var errorDescription: String? {
            switch self {
            case .keinTresor: "In diesem Ordner liegt kein Tresor (tresor.json fehlt oder ist unlesbar)."
            case .fremdesFormat(let f): "Dieser Tresor hat ein unbekanntes Format („\(f)“)."
            case .falscherSchluessel: "Der Code passt nicht zu diesem Tresor."
            case .leer: "Im Tresor liegen keine Dateien."
            }
        }
    }

    public struct Vorschau: Equatable, Sendable {
        public var dateien: Int
        public var geschrieben: Date
        public var pruefwert: String
    }

    public struct Bericht: Equatable, Sendable {
        public var entschluesselt = 0
        public var eintraegeNeu = 0
        public var eintraegeAktualisiert = 0
        public var dateienNeu = 0
        public var einstellungenNeu = 0
        public var fehler: [String] = []
        public init() {}

        /// Kurzfassung für die Oberfläche.
        public var text: String {
            var teile = ["\(eintraegeNeu) neue Einträge"]
            if eintraegeAktualisiert > 0 { teile.append("\(eintraegeAktualisiert) aktualisiert") }
            teile.append("\(dateienNeu) weitere Dateien")
            teile.append("\(einstellungenNeu) Einstellungen")
            var t = teile.joined(separator: ", ") + " übernommen."
            if !fehler.isEmpty { t += " \(fehler.count) Fehler: " + fehler.prefix(3).joined(separator: "; ") }
            return t
        }
    }

    public static func ordner(basis: URL) -> URL { basis.appendingPathComponent(ordnerName, isDirectory: true) }

    // MARK: 1. Prüfen

    /// Liest `tresor.json` und prüft den Schlüssel; zählt die Dateien.
    public static func pruefen(ordner tresor: URL, schluessel: SymmetricKey) throws -> Vorschau {
        let info = try info(tresor)
        guard info.pruefwert == TresorFormat.pruefwert(schluessel) else { throw Fehler.falscherSchluessel }
        let zahl = tresorDateien(tresor).count
        guard zahl > 0 else { throw Fehler.leer }
        return Vorschau(dateien: zahl, geschrieben: info.geschrieben, pruefwert: info.pruefwert)
    }

    /// `tresor.json` eines Ordners (Format geprüft).
    public static func info(_ tresor: URL) throws -> TresorInfo {
        let url = tresor.appendingPathComponent(TresorFormat.infoDatei)
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        guard let d = try? Dateien.koordiniertLesen(url), let info = try? TresorInfo.lesen(d) else { throw Fehler.keinTresor }
        guard info.format == TresorFormat.kennung else { throw Fehler.fremdesFormat(info.format) }
        return info
    }

    /// Relative Pfade aller Tresor-Dateien (ohne `.tresor`, NFC), auch solcher, die iCloud noch nicht geladen hat.
    static func tresorDateien(_ tresor: URL) -> [String] {
        let fm = FileManager.default
        let basis = tresor.standardizedFileURL.resolvingSymlinksInPath().path
        guard let e = fm.enumerator(at: tresor, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        var pfade = Set<String>()
        for case let url as URL in e {
            let voll = url.standardizedFileURL.resolvingSymlinksInPath().path
            guard voll.hasPrefix(basis + "/") else { continue }
            var rel = String(voll.dropFirst(basis.count + 1))
            var name = url.lastPathComponent
            // iCloud-Platzhalter: `.<name>.icloud`
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                name = String(name.dropFirst().dropLast(".icloud".count))
                rel = (rel as NSString).deletingLastPathComponent
                rel = rel.isEmpty ? name : rel + "/" + name
            } else if name.hasPrefix(".") {
                continue
            }
            guard name.hasSuffix(TresorFormat.endung),
                  let p = try? TresorFormat.normalisiert(String(rel.dropLast(TresorFormat.endung.count))) else { continue }
            pfade.insert(p)
        }
        return pfade.sorted()
    }

    // MARK: 2. Vorbereiten

    /// Entschlüsselt alle Dateien nach `<basis>/Wiederherstellung/`. Einzelne kaputte Dateien brechen nicht ab; die
    /// Marke `.bereit` kommt, wenn mindestens eine Datei lesbar war.
    @discardableResult
    public static func vorbereiten(ordner tresor: URL, schluessel: SymmetricKey, basis: URL,
                                   fortschritt: @Sendable (Int, Int) -> Void = { _, _ in }) throws -> Bericht {
        _ = try pruefen(ordner: tresor, schluessel: schluessel)
        let ziel = ordner(basis: basis)
        try? FileManager.default.removeItem(at: ziel)
        try Dateien.ordnerAnlegen(ziel)
        let pfade = tresorDateien(tresor)
        var b = Bericht()
        for (i, pfad) in pfade.enumerated() {
            let quelle = tresor.appendingPathComponent(pfad + TresorFormat.endung)
            do {
                try? FileManager.default.startDownloadingUbiquitousItem(at: quelle)
                let chiffre = try Dateien.koordiniertLesen(quelle)
                let klar = try TresorFormat.entschluesseln(chiffre, pfad: pfad, schluessel: schluessel)
                try Dateien.schreibeAtomar(klar, nach: ziel.appendingPathComponent(pfad))
                b.entschluesselt += 1
            } catch {
                b.fehler.append("\(pfad): \(TresorSpiegel.text(error))")
            }
            fortschritt(i + 1, pfade.count)
        }
        guard b.entschluesselt > 0 else {
            try? FileManager.default.removeItem(at: ziel)
            throw Fehler.leer
        }
        try Dateien.schreibeAtomar(Data(), nach: ziel.appendingPathComponent(bereitMarke))
        return b
    }

    /// Liegt eine vorbereitete Wiederherstellung bereit?
    public static func istBereit(basis: URL) -> Bool {
        Dateien.existiert(ordner(basis: basis).appendingPathComponent(bereitMarke))
    }

    // MARK: 3. Anwenden (beim Start)

    /// Führt eine vorbereitete Wiederherstellung mit dem Bestand zusammen. `nil`, wenn keine bereitliegt.
    /// Ein halb vorbereiteter Ordner (ohne Marke) wird verworfen.
    @discardableResult
    public static func anwendenFallsBereit(basis: URL, domaene: String, defaults: UserDefaults = .standard) -> Bericht? {
        let quelle = ordner(basis: basis)
        guard Dateien.existiert(quelle) else { return nil }
        defer { try? FileManager.default.removeItem(at: quelle) }
        guard istBereit(basis: basis) else { return nil }
        var b = Bericht()
        b.entschluesselt = alleDateien(quelle).count

        einstellungenUebernehmen(quelle.appendingPathComponent(TresorSicherung.einstellungenPfad),
                                 domaene: domaene, defaults: defaults, bericht: &b)
        listeVereinen(quelle.appendingPathComponent(TresorSicherung.geraetePfad),
                      in: basis.appendingPathComponent("geraete.json"), bericht: &b) { d in
            var ohne = d
            ohne["eintragId"] = nil
            return kanonisch(ohne)
        }
        woerterbuchVereinen(quelle.appendingPathComponent(TresorSicherung.textePfad),
                            in: basis.appendingPathComponent("texte.json"), bericht: &b)

        let eintraege = basis.appendingPathComponent("Eintraege", isDirectory: true)
        let documents = basis.appendingPathComponent("Ablage/Documents", isDirectory: true)
        for pfad in alleDateien(quelle) {
            let von = quelle.appendingPathComponent(pfad)
            let teile = pfad.split(separator: "/").map(String.init)
            guard let erster = teile.first else { continue }
            switch erster {
            case TresorSicherung.ordner, "Stand", "Profil":
                continue
            case "Eingang":
                guard teile.count == 2, pfad.hasSuffix(".json") else { continue }   // Fotos kommen mit ihrer JSON
                eintragUebernehmen(von, eingang: von.deletingLastPathComponent(), nach: eintraege, bericht: &b)
            case "Waage" where teile.count == 2 && teile[1] == "messungen.json":
                listeVereinen(von, in: basis.appendingPathComponent(pfad), sortieren: "zeit", bericht: &b) { d in
                    (d["zeit"] as? String) ?? kanonisch(d)
                }
            case "Waage", "Statusbilder", "Labor":
                // Die App hält diese Teile lokal und spiegelt sie selbst in die Ablage.
                fehltDannVerschieben(von, nach: basis.appendingPathComponent(pfad), bericht: &b)
            default:
                fehltDannVerschieben(von, nach: documents.appendingPathComponent(pfad), bericht: &b)
            }
        }
        defaults.set(b.text, forKey: ergebnisSchluessel)
        return b
    }

    // MARK: Teile

    static func alleDateien(_ ordner: URL) -> [String] {
        let basis = ordner.standardizedFileURL.resolvingSymlinksInPath().path
        guard let e = FileManager.default.enumerator(at: ordner, includingPropertiesForKeys: [.isRegularFileKey],
                                                     options: [.skipsHiddenFiles]) else { return [] }
        var pfade: [String] = []
        for case let url as URL in e where (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
            let voll = url.standardizedFileURL.resolvingSymlinksInPath().path
            guard voll.hasPrefix(basis + "/") else { continue }
            pfade.append(String(voll.dropFirst(basis.count + 1)))
        }
        return pfade.sorted()
    }

    static func einstellungenUebernehmen(_ datei: URL, domaene: String, defaults: UserDefaults, bericht b: inout Bericht) {
        guard let d = try? Data(contentsOf: datei) else { return }
        guard let werte = (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [String: Any] else {
            b.fehler.append("\(TresorSicherung.einstellungenPfad): unlesbar")
            return
        }
        let vorhanden = defaults.persistentDomain(forName: domaene) ?? [:]
        for (k, v) in werte.sorted(by: { $0.key < $1.key })
        where vorhanden[k] == nil && !TresorSicherung.ausgeschlossen(k) {
            defaults.set(v, forKey: k)
            b.einstellungenNeu += 1
        }
    }

    /// Eintrag übernehmen, wenn er fehlt oder die Revision im Tresor höher ist; dazu sein Foto, falls es fehlt.
    static func eintragUebernehmen(_ json: URL, eingang: URL, nach eintraege: URL, bericht b: inout Bericht) {
        guard let daten = try? Data(contentsOf: json),
              let neu = (try? JSONSerialization.jsonObject(with: daten)) as? [String: Any],
              let id = (neu["id"] as? String)?.lowercased() else {
            b.fehler.append("Eingang/\(json.lastPathComponent): unlesbar")
            return
        }
        let ziel = eintraege.appendingPathComponent("\(id).json")
        let revisionNeu = neu["revision"] as? Int ?? 0
        let alt = (try? Data(contentsOf: ziel)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        if alt == nil || revisionNeu > (alt?["revision"] as? Int ?? 0) {
            do {
                try Dateien.schreibeAtomar(daten, nach: ziel)
                if alt == nil { b.eintraegeNeu += 1 } else { b.eintraegeAktualisiert += 1 }
            } catch {
                b.fehler.append("\(id): \(error.localizedDescription)")
                return
            }
        }
        // Foto nachziehen, wenn es lokal fehlt (auch bei bekannten Einträgen).
        guard let foto = neu["foto"] as? String, !foto.isEmpty, !foto.contains("/") else { return }
        let von = eingang.appendingPathComponent(foto)
        let nach = eintraege.appendingPathComponent(foto)
        guard Dateien.existiert(von), !Dateien.existiert(nach) else { return }
        do { try FileManager.default.moveItem(at: von, to: nach) } catch {
            b.fehler.append("\(foto): \(error.localizedDescription)")
        }
    }

    static func fehltDannVerschieben(_ von: URL, nach: URL, bericht b: inout Bericht) {
        guard !Dateien.existiert(nach) else { return }
        do {
            try Dateien.ordnerAnlegen(nach.deletingLastPathComponent())
            try FileManager.default.moveItem(at: von, to: nach)
            b.dateienNeu += 1
        } catch {
            b.fehler.append("\(nach.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// JSON-Liste von Objekten: Bestand zuerst, dann neue Elemente, deren Schlüssel es noch nicht gibt.
    static func listeVereinen(_ von: URL, in ziel: URL, sortieren: String? = nil, bericht b: inout Bericht,
                              schluessel: ([String: Any]) -> String) {
        guard let d = try? Data(contentsOf: von) else { return }
        guard let neu = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] else {
            b.fehler.append("\(von.lastPathComponent): keine Liste")
            return
        }
        let alt = (try? Data(contentsOf: ziel)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] }
        guard var liste = alt else {
            fehltDannVerschieben(von, nach: ziel, bericht: &b)
            return
        }
        var gesehen = Set(liste.map(schluessel))
        var dazu = 0
        for e in neu where gesehen.insert(schluessel(e)).inserted {
            liste.append(e)
            dazu += 1
        }
        guard dazu > 0 else { return }
        if let feld = sortieren {
            liste.sort { ($0[feld] as? String ?? "") < ($1[feld] as? String ?? "") }
        }
        schreibeJSON(liste, nach: ziel, bericht: &b)
    }

    /// JSON-Objekt: tief vereinigt, bei gleichen Schlüsseln gilt der Bestand.
    static func woerterbuchVereinen(_ von: URL, in ziel: URL, bericht b: inout Bericht) {
        guard let d = try? Data(contentsOf: von),
              let neu = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return }
        let alt = (try? Data(contentsOf: ziel)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        guard let alt else {
            fehltDannVerschieben(von, nach: ziel, bericht: &b)
            return
        }
        let vereint = vereinige(alt, neu)
        guard !(vereint as NSDictionary).isEqual(to: alt) else { return }
        schreibeJSON(vereint, nach: ziel, bericht: &b)
    }

    static func vereinige(_ alt: [String: Any], _ neu: [String: Any]) -> [String: Any] {
        var e = alt
        for (k, v) in neu {
            if let a = alt[k] as? [String: Any], let n = v as? [String: Any] {
                e[k] = vereinige(a, n)
            } else if alt[k] == nil {
                e[k] = v
            }
        }
        return e
    }

    static func kanonisch(_ objekt: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: objekt, options: [.sortedKeys]) else { return "" }
        return String(decoding: d, as: UTF8.self)
    }

    static func schreibeJSON(_ objekt: Any, nach ziel: URL, bericht b: inout Bericht) {
        do {
            let d = try JSONSerialization.data(withJSONObject: objekt,
                                               options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try Dateien.schreibeAtomar(d, nach: ziel)
            b.dateienNeu += 1
        } catch {
            b.fehler.append("\(ziel.lastPathComponent): \(error.localizedDescription)")
        }
    }
}
