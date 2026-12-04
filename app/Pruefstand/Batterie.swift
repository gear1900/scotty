import Foundation
import Observation
import UIKit

/// Eine Frage der Fragen-Reihe. Die Reihe liegt als Datei vor (eingepackt in `Faelle/batterie-*.json` oder vom Mac
/// nach `Documents/Batterie/` gespielt), damit neue Fragen keinen neuen Build brauchen.
struct BatterieFrage: Codable, Hashable, Sendable {
    /// Angaben, die nur für ein bestimmtes Foto gelten (Schlüssel: Anfang der Foto-Kennung).
    struct JeFall: Codable, Hashable, Sendable {
        /// Ersetzt `{name}` im Fragetext.
        var werte: [String: String]?
        var optionen: [String]?
        var erwartet: String?
        var enthaelt: [String]?
        /// Kennung (oder deren Anfang) eines zweiten Fotos, das mit an die Frage geht.
        var zweitesBild: String?
    }

    var id: String
    /// Gruppe für die Auswertung, z. B. „beschreiben“, „ja-nein“, „auswahl“.
    var familie: String?
    /// Siehe `BatterieSchritt.form`.
    var form: String
    /// Darf `{notiz}`, `{text}` (auf dem Foto gelesener Text), `{optionen}` und Werte aus `jeFall` enthalten.
    var text: String
    var optionen: [String]?
    /// `ganz` (Standard, wie die Kette), `klein`, `gross`, `mitte`, `salienz`, `objekt`, `ohne` (nur Text).
    var bild: String?
    /// Eigene Anweisung statt der der Reihe.
    var anweisung: String?
    /// Nur stellen, wenn auf dem Foto Text gelesen wurde.
    var mitText: Bool?
    /// Nur für diese Fotos (Anfang der Kennung).
    var faelle: [String]?
    /// Richtige Antwort; mehrere mit `|` getrennt; `~500` = Zahl mit 30 % Spielraum.
    var erwartet: String?
    /// Richtig, wenn die Antwort eines dieser Wörter enthält.
    var enthaelt: [String]?
    /// Gibt es `jeFall`, wird die Frage nur den Fotos darin gestellt.
    var jeFall: [String: JeFall]?
    /// Folgefragen in derselben Sitzung (das Foto bleibt im Kontext).
    var folge: [BatterieFrage]?

    func jeFall(_ fallId: String) -> JeFall? { jeFall?.first { fallId.hasPrefix($0.key) }?.value }

    func passt(_ fall: Fall) -> Bool {
        if let f = faelle, !f.contains(where: { fall.id.hasPrefix($0) }) { return false }
        if jeFall != nil, jeFall(fall.id) == nil { return false }
        return true
    }

    /// Kennungen aller Schritte, wie sie in den Ergebnissen stehen.
    var schrittIds: [String] { [id] + (folge ?? []).map { "\(id)>\($0.id)" } }
}

struct BatterieDatei: Codable, Sendable {
    var name: String
    var beschreibung: String?
    var anweisung: String?
    var fragen: [BatterieFrage]

    /// Dieselbe Anweisung wie in der Essens-Kette.
    static let standardAnweisung = "Du wertest Fotos aus einer Ernährungs-App aus. Der Nutzer lebt in Deutschland. Antworte auf Deutsch. Nenne nur, was du siehst; rechne keine Nährwerte."
}

/// Eine Antwort, wie sie als Zeile in `Documents/Laeufe/batterie-<name>.jsonl` steht.
struct BatterieZeile: Codable, Sendable, Identifiable {
    var batterie: String
    var fall: String
    /// Bei Folgefragen „frage>folge“; `_vorbereitung` trägt die Messungen ohne Sprachmodell.
    var frage: String
    var familie: String?
    var form: String
    var bild: String
    var anweisung: String?
    var prompt: String
    var optionen: [String]?
    var antwort: String?
    var roh: String?
    var sekunden: Double
    var fehler: String?
    var erwartet: String?
    var enthaelt: [String]?
    var richtig: Bool?
    var eingabeToken: Int?
    var ausgabeToken: Int?
    var messung: BatterieVorbereitung.Messung?
    var waerme: String
    var zeit: Date
    var geraet: String

    var id: String { "\(zeit.timeIntervalSince1970)|\(fall)|\(frage)" }
}

enum BatterieWertung {
    /// `nil` = es gibt keinen Sollwert.
    static func richtig(_ antwort: String?, erwartet: String?, enthaelt: [String]?) -> Bool? {
        let a = (antwort ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let e = erwartet, !e.isEmpty {
            guard antwort != nil else { return false }
            return e.lowercased().split(separator: "|").contains { teil in
                let t = teil.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("~"), let soll = Double(t.dropFirst()), let ist = Double(a.replacingOccurrences(of: ",", with: ".")) {
                    return abs(ist - soll) <= max(1, soll * 0.3)
                }
                return a == t
            }
        }
        if let k = enthaelt, !k.isEmpty {
            guard antwort != nil else { return false }
            return k.contains { a.contains($0.lowercased()) }
        }
        return nil
    }
}

/// Lässt eine Fragen-Reihe über alle Testfotos laufen: jede Frage einzeln ans Sprachmodell, jede Antwort sofort als
/// Zeile in eine Datei (ein Abbruch kostet höchstens die laufende Frage; „Weitermachen“ überspringt Erledigtes).
@MainActor
@Observable
final class BatterieLauf {
    var batterien: [BatterieDatei] = []
    /// Name der laufenden Reihe.
    var laeuft: String?
    var erledigt = 0
    var gesamt = 0
    var stand = ""
    /// Das iPhone ist zu warm oder wurde langsam; die Reihe wartet.
    var kuehlt = false
    var letzte: [BatterieZeile] = []
    /// Reihe → schon beantwortete Fragen in der Datei.
    var beantwortet: [String: Int] = [:]
    @ObservationIgnored private var aufgabe: Task<Void, Never>?

    init() { laden() }

    static var eigeneReihen: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Batterie", isDirectory: true)
    }

    static func datei(_ name: String) -> URL { Pruefstand.ordner.appendingPathComponent("batterie-\(name).jsonl") }

    /// Eingepackte Reihen und die vom Mac aufgespielten; bei gleichem Namen gilt die aufgespielte.
    func laden() {
        var nachName: [String: BatterieDatei] = [:]
        var dateien: [URL] = []
        if let o = FallLager.ordner, let d = try? FileManager.default.contentsOfDirectory(at: o, includingPropertiesForKeys: nil) {
            dateien += d.filter { $0.lastPathComponent.hasPrefix("batterie-") && $0.pathExtension == "json" }
        }
        if let d = try? FileManager.default.contentsOfDirectory(at: Self.eigeneReihen, includingPropertiesForKeys: nil) {
            dateien += d.filter { $0.pathExtension == "json" }
        }
        for url in dateien {
            guard let daten = try? Data(contentsOf: url), let b = try? JSONFormat.dekodierer(.knapp).decode(BatterieDatei.self, from: daten) else { continue }
            nachName[b.name] = b
        }
        batterien = nachName.values.sorted { $0.name < $1.name }
        for b in batterien { beantwortet[b.name] = Self.erledigte(Self.datei(b.name)).count }
    }

    func anzahlSchritte(_ b: BatterieDatei, faelle: [Fall]) -> Int {
        faelle.reduce(0) { summe, f in summe + b.fragen.filter { $0.passt(f) }.reduce(0) { $0 + $1.schrittIds.count } }
    }

    /// Start über Startparameter (vom Mac aus): `-batterie <name> [-batterieFaelle 3] [-batterieNeu YES]`.
    func autostart(faelle: [Fall]) {
        let d = UserDefaults.standard
        guard let name = d.string(forKey: "batterie"), let b = batterien.first(where: { $0.name == name }) else { return }
        let n = d.integer(forKey: "batterieFaelle")
        starten(b, faelle: faelle, neu: d.bool(forKey: "batterieNeu"), hoechstens: n > 0 ? n : nil)
    }

    func starten(_ b: BatterieDatei, faelle: [Fall], neu: Bool = false, hoechstens: Int? = nil) {
        guard laeuft == nil else { return }
        laeuft = b.name
        letzte = []
        UIApplication.shared.isIdleTimerDisabled = true
        aufgabe = Task { [weak self] in
            await self?.arbeite(b, alle: faelle, neu: neu, hoechstens: hoechstens)
            UIApplication.shared.isIdleTimerDisabled = false
            self?.kuehlt = false
            self?.laeuft = nil
        }
    }

    func stoppen() {
        aufgabe?.cancel()
        stand = "Wird angehalten …"
    }

    // MARK: Ablauf

    private func arbeite(_ b: BatterieDatei, alle: [Fall], neu: Bool, hoechstens: Int?) async {
        let datei = Self.datei(b.name)
        try? FileManager.default.createDirectory(at: Pruefstand.ordner, withIntermediateDirectories: true)
        if neu, FileManager.default.fileExists(atPath: datei.path) {
            let alt = Pruefstand.ordner.appendingPathComponent("batterie-\(b.name)-bis-\(Self.stempel(Date())).jsonl")
            try? FileManager.default.moveItem(at: datei, to: alt)
        }
        var fertig = Self.erledigte(datei)
        let faelle = hoechstens.map { Array(alle.prefix($0)) } ?? alle
        let arbeit = faelle.map { f in (fall: f, fragen: b.fragen.filter { $0.passt(f) }) }
        gesamt = arbeit.reduce(0) { $0 + $1.fragen.reduce(0) { $0 + $1.schrittIds.count } }
        erledigt = arbeit.reduce(0) { summe, a in
            summe + a.fragen.flatMap(\.schrittIds).filter { fertig.contains("\(a.fall.id)|\($0)") }.count
        }
        schreibeStand(b, fertig: false)
        for (n, a) in arbeit.enumerated() {
            let fall = a.fall
            let offen = a.fragen.filter { f in !f.schrittIds.allSatisfy { fertig.contains("\(fall.id)|\($0)") } }
            guard !offen.isEmpty, let jpeg = FallLager.jpeg(fall.id) else { continue }
            if Task.isCancelled { break }
            stand = "Foto \(n + 1) von \(arbeit.count): wird vorbereitet"
            let vor = await BatterieBild.vorbereiten(jpeg)
            if !fertig.contains("\(fall.id)|_vorbereitung") {
                var z = zeile(b, fall, frage: "_vorbereitung", form: "messung", bild: "ganz", prompt: "")
                z.messung = vor.messung
                schreibe(z, in: datei)
                fertig.insert("\(fall.id)|_vorbereitung")
            }
            for (m, frage) in offen.enumerated() {
                if Task.isCancelled { break }
                await abkuehlen()
                if Task.isCancelled { break }
                stand = "Foto \(n + 1) von \(arbeit.count) · Frage \(m + 1) von \(offen.count) · \(frage.id)"
                // Was von dieser Frage schon als erledigt zählt, wird beim Wiederholen nicht doppelt gezählt.
                erledigt -= frage.schrittIds.filter { fertig.contains("\(fall.id)|\($0)") }.count
                var zeilen = await beantworte(frage, fall, vor, b, alle: alle)
                // Kam mittendrin ein Anruf oder ging die App nach hinten, kann die laufende Frage scheitern:
                // warten, bis die App wieder vorn ist, und dieselbe Frage noch einmal stellen.
                if zeilen.contains(where: { $0.fehler != nil && $0.antwort == nil }), !vorn {
                    await abkuehlen()
                    if Task.isCancelled { break }
                    zeilen = await beantworte(frage, fall, vor, b, alle: alle)
                }
                if zeilen.isEmpty {
                    // Übersprungen (z. B. kein Text auf dem Foto): zählt als erledigt, damit der Fortschritt stimmt.
                    erledigt += frage.schrittIds.count
                    continue
                }
                var langsam = false
                for z in zeilen {
                    schreibe(z, in: datei)
                    letzte.append(z)
                    if letzte.count > 60 { letzte.removeFirst(letzte.count - 60) }
                    if z.fehler == nil || z.antwort != nil {
                        fertig.insert("\(fall.id)|\(z.frage)")
                        erledigt += 1
                    }
                    if z.sekunden > 15 { langsam = true }
                }
                beantwortet[b.name] = fertig.count
                // Wird das iPhone warm, werden die Antworten langsam, lange bevor iOS „heiß“ meldet (Probe 25.11.).
                if langsam { await warte(90, grund: "Antworten werden langsam, 90 s Pause") }
            }
            schreibeStand(b, fertig: false)
        }
        let durch = !Task.isCancelled
        stand = durch ? "Fertig: \(erledigt) von \(gesamt) Fragen beantwortet" : "Angehalten bei \(erledigt) von \(gesamt)"
        schreibeStand(b, fertig: durch)
        beantwortet[b.name] = fertig.count
    }

    private func beantworte(_ frage: BatterieFrage, _ fall: Fall, _ vor: BatterieVorbereitung, _ b: BatterieDatei,
                            alle: [Fall]) async -> [BatterieZeile] {
        if frage.mitText == true, vor.messung.text.isEmpty { return [] }
        let art = frage.bild ?? "ganz"
        let haupt = frage.jeFall(fall.id)
        let anweisung = frage.anweisung ?? b.anweisung ?? BatterieDatei.standardAnweisung
        var bilder: [CGImage] = []
        if art != "ohne" {
            guard let bild = vor.bild(art) else {
                var z = zeile(b, fall, frage: frage.id, form: frage.form, bild: art, prompt: frage.text)
                z.familie = frage.familie
                z.fehler = "Bildfassung „\(art)“ gibt es für dieses Foto nicht"
                // Kein Fehler des Modells und beim nächsten Mal nicht anders: als erledigt führen.
                z.antwort = "–"
                return [z]
            }
            bilder.append(bild)
            if let zweites = haupt?.zweitesBild, let f2 = alle.first(where: { $0.id.hasPrefix(zweites) }),
               let j2 = FallLager.jpeg(f2.id), let b2 = BatterieBild.verkleinert(j2, kante: 1024) {
                bilder.append(b2)
            }
        }
        let teile = [frage] + (frage.folge ?? [])
        var schritte: [BatterieSchritt] = []
        var soll: [(erwartet: String?, enthaelt: [String]?, optionen: [String])] = []
        for (i, t) in teile.enumerated() {
            let je = i == 0 ? haupt : t.jeFall(fall.id)
            var text = t.text
                .replacingOccurrences(of: "{notiz}", with: fall.notiz)
                .replacingOccurrences(of: "{text}", with: vor.messung.text.prefix(15).joined(separator: " | "))
            for (k, w) in (haupt?.werte ?? [:]).merging(je?.werte ?? [:], uniquingKeysWith: { $1 }) {
                text = text.replacingOccurrences(of: "{\(k)}", with: w)
            }
            let optionen = je?.optionen ?? t.optionen ?? []
            schritte.append(BatterieSchritt(form: t.form, text: text, optionen: optionen))
            soll.append((je?.erwartet ?? t.erwartet, je?.enthaelt ?? t.enthaelt, optionen))
        }
        let antworten = await BatterieModell.lauf(anweisung: anweisung, schritte: schritte, bilder: BatterieBilder(bilder: bilder))
        return zip(teile.indices, antworten).map { i, a in
            var z = zeile(b, fall, frage: frage.schrittIds[i], form: teile[i].form, bild: art, prompt: a.prompt)
            z.familie = teile[i].familie ?? frage.familie
            z.anweisung = frage.anweisung
            z.optionen = soll[i].optionen.isEmpty ? nil : soll[i].optionen
            z.antwort = a.antwort
            z.roh = a.roh
            z.sekunden = a.sekunden
            z.fehler = a.fehler
            z.erwartet = soll[i].erwartet
            z.enthaelt = soll[i].enthaelt
            z.richtig = a.fehler == nil ? BatterieWertung.richtig(a.antwort, erwartet: soll[i].erwartet, enthaelt: soll[i].enthaelt) : nil
            z.eingabeToken = a.eingabeToken
            z.ausgabeToken = a.ausgabeToken
            return z
        }
    }

    /// Die App ist vorn und bedienbar (kein Anruf darüber, nicht im Hintergrund).
    private var vorn: Bool { UIApplication.shared.applicationState == .active }

    /// Wartet, solange die App nicht vorn ist oder das iPhone zu warm ist.
    private func abkuehlen() async {
        while !Task.isCancelled, !vorn {
            kuehlt = true
            stand = "App ist nicht vorn (Anruf oder Hintergrund), die Reihe wartet"
            try? await Task.sleep(for: .seconds(2))
        }
        while !Task.isCancelled {
            // iOS meldet die Stufe selbst (Chip-Temperatur, vier Stufen). „heiß“ kommt unter Dauerlast schon nach
            // zwei Minuten, obwohl die Antworten gleich schnell bleiben (Lauf 26.11.: 1,5 s); darum wartet die Reihe
            // nur bei der höchsten Stufe. Echtes Drosseln fängt die Regel „Antworten werden langsam“ ab.
            let z = ProcessInfo.processInfo.thermalState
            if z != .critical { break }
            kuehlt = true
            stand = "iOS meldet „zu heiß“, die Reihe wartet"
            try? await Task.sleep(for: .seconds(10))
        }
        kuehlt = false
    }

    private func warte(_ sekunden: Int, grund: String) async {
        kuehlt = true
        stand = grund
        try? await Task.sleep(for: .seconds(sekunden))
        kuehlt = false
    }

    // MARK: Ablage

    private func zeile(_ b: BatterieDatei, _ fall: Fall, frage: String, form: String, bild: String, prompt: String) -> BatterieZeile {
        BatterieZeile(batterie: b.name, fall: fall.id, frage: frage, form: form, bild: bild, prompt: prompt, sekunden: 0,
                      waerme: Self.waerme(ProcessInfo.processInfo.thermalState), zeit: Date(), geraet: Self.geraet)
    }

    private func schreibe(_ z: BatterieZeile, in datei: URL) {
        guard var d = try? JSONFormat.kodierer(.zeile).encode(z) else { return }
        d.append(0x0A)
        try? Dateien.anhaengen(d, an: datei)
    }

    /// Kleine Datei daneben, an der der Mac sieht, wie weit die Reihe ist.
    private func schreibeStand(_ b: BatterieDatei, fertig: Bool) {
        struct Stand: Codable {
            var batterie: String
            var erledigt: Int
            var gesamt: Int
            var fertig: Bool
            var zeit: Date
        }
        let s = Stand(batterie: b.name, erledigt: erledigt, gesamt: gesamt, fertig: fertig, zeit: Date())
        if let d = try? JSONFormat.kodierer(.zeile).encode(s) {
            try? Dateien.schreibeAtomar(d, nach: Pruefstand.ordner.appendingPathComponent("batterie-\(b.name)-stand.json"))
        }
    }

    /// „Foto|Frage“ aller Zeilen ohne Fehler.
    static func erledigte(_ datei: URL) -> Set<String> {
        guard let d = try? Data(contentsOf: datei), let text = String(data: d, encoding: .utf8) else { return [] }
        struct Kurz: Decodable {
            var fall: String
            var frage: String
            var fehler: String?
            var antwort: String?
        }
        var aus = Set<String>()
        for z in text.split(separator: "\n") {
            guard let k = try? JSONFormat.dekodierer(.zeile).decode(Kurz.self, from: Data(z.utf8)) else { continue }
            if k.fehler == nil || k.antwort != nil { aus.insert("\(k.fall)|\(k.frage)") }
        }
        return aus
    }

    private static func stempel(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: d)
    }

    static func waerme(_ z: ProcessInfo.ThermalState) -> String {
        switch z {
        case .nominal: "kühl"
        case .fair: "warm"
        case .serious: "heiß"
        case .critical: "zu heiß"
        @unknown default: "unbekannt"
        }
    }

    private static let geraet: String = {
        var info = utsname()
        uname(&info)
        let typ = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(typ) · iOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }()
}
