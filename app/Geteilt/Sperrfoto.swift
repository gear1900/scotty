import Foundation

/// Foto aus der Sperrbildschirm-Kamera im Sitzungsordner (`LockedCameraCaptureSession.sessionContentURL`):
/// `<millisekunden>_<id>.jpg`. Der Name trägt Aufnahmezeit und künftige Eintrags-id; dadurch legt die App beim
/// Übernehmen nie eine Dublette an, auch wenn sie mittendrin beendet wird.
///
/// Weitere Dateien im selben Ordner (Nachtrag A5; seit dem dritten Nachtrag schreibt die Erweiterung sie nicht
/// mehr – die App liest sie weiter als Altbestand, damit nichts aus älteren Sitzungen verloren geht):
/// - `<millisekunden>_<id>.txt` – „Nur Text“ (Text-Eintrag ohne Foto, Vertrag 1.1), Inhalt = Text (UTF-8).
/// - `<id>.notiz.txt` – Notiz zu einem Foto dieser Sitzung, Inhalt = Notiz (UTF-8).
struct Sperrfoto: Equatable, Sendable {
    var id: String
    var zeitpunkt: Date

    init(id: String = UUID().uuidString.lowercased(), zeitpunkt: Date) {
        self.id = id.lowercased()
        self.zeitpunkt = zeitpunkt
    }

    /// Liest `<ms>_<id>.<endung>`.
    init?(dateiname: String, endung: String = "jpg") {
        let punktEndung = "." + endung
        guard dateiname.lowercased().hasSuffix(punktEndung) else { return nil }
        let teile = dateiname.dropLast(punktEndung.count).split(separator: "_", maxSplits: 1).map(String.init)
        guard teile.count == 2, let ms = Int64(teile[0]), UUID(uuidString: teile[1]) != nil else { return nil }
        id = teile[1].lowercased()
        zeitpunkt = Date(timeIntervalSince1970: Double(ms) / 1000)
    }

    var dateiname: String { name(endung: "jpg") }

    /// Dateiname eines Text-Eintrags („Nur Text“) mit dieser id und Zeit.
    var textDateiname: String { name(endung: "txt") }

    /// Dateiname der Notiz zu diesem Foto.
    static func notizDateiname(id: String) -> String { "\(id.lowercased()).notiz.txt" }

    private func name(endung: String) -> String {
        "\(Int64((zeitpunkt.timeIntervalSince1970 * 1000).rounded()))_\(id).\(endung)"
    }

    /// Alle Sperrfotos eines Sitzungsordners, älteste zuerst (unbekannte Dateien werden übergangen).
    static func inOrdner(_ ordner: URL) -> [(foto: Sperrfoto, url: URL)] {
        SperrInhalt(ordner: ordner).fotos
    }
}

/// Alles, was die Sperrbildschirm-Kamera in einem Sitzungsordner abgelegt hat.
struct SperrInhalt {
    /// Fotos, älteste zuerst.
    var fotos: [(foto: Sperrfoto, url: URL)] = []
    /// Text-Einträge ohne Foto, älteste zuerst.
    var texte: [(eintrag: Sperrfoto, text: String)] = []
    /// Notizen je Foto-id.
    var notizen: [String: String] = [:]

    init(ordner: URL) {
        let dateien = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
        for url in dateien {
            let name = url.lastPathComponent
            if name.lowercased().hasSuffix(".notiz.txt") {
                let id = String(name.dropLast(".notiz.txt".count)).lowercased()
                if UUID(uuidString: id) != nil, let text = Self.text(url) { notizen[id] = text }
            } else if let f = Sperrfoto(dateiname: name) {
                fotos.append((f, url))
            } else if let t = Sperrfoto(dateiname: name, endung: "txt"), let text = Self.text(url) {
                texte.append((t, text))
            }
        }
        fotos.sort { $0.foto.zeitpunkt < $1.foto.zeitpunkt }
        texte.sort { $0.eintrag.zeitpunkt < $1.eintrag.zeitpunkt }
    }

    /// Bereinigter, nicht leerer Text einer Datei.
    private static func text(_ url: URL) -> String? {
        guard let d = try? Data(contentsOf: url), let s = String(data: d, encoding: .utf8) else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

/// Was die App nach „In Scotty öffnen“ aus der Sperrkamera tun soll (`NSUserActivity.userInfo`, zusätzlich als
/// Datei `aktion.json` im Sitzungsordner – falls iOS das `userInfo` nicht durchreicht).
enum SperrAktion: Equatable, Sendable {
    /// Nur die Schnellkamera.
    case kamera
    /// Notiz-Sheet zu diesem Foto der Sitzung (sobald es übernommen ist).
    case notiz(String)
    /// Sheet „Nur Text“.
    case text
    /// Passende Eingabe zum jüngsten Eintrag (Training → Sätze, sonst Notiz) – auch zu Fotos von vor dem Sperren.
    case letztesFoto

    static let dateiname = "aktion.json"
    /// So alt darf eine Aktion aus der Datei höchstens sein.
    static let hoechstalter: TimeInterval = 120

    var userInfo: [String: String] {
        switch self {
        case .kamera: ["aktion": "kamera"]
        case .notiz(let id): ["aktion": "notiz", "id": id.lowercased()]
        case .text: ["aktion": "text"]
        case .letztesFoto: ["aktion": "letztes-foto"]
        }
    }

    init(userInfo: [AnyHashable: Any]?) {
        let aktion = userInfo?["aktion"] as? String
        let id = (userInfo?["id"] as? String)?.lowercased()
        if aktion == "notiz", let id, UUID(uuidString: id) != nil {
            self = .notiz(id)
        } else if aktion == "text" {
            self = .text
        } else if aktion == "letztes-foto" {
            self = .letztesFoto
        } else {
            self = .kamera
        }
    }

    /// Datei `aktion.json`: `{"aktion": …, "id": …, "zeit_ms": …}`.
    func datei(zeit: Date = Date()) -> Data {
        var d: [String: Any] = userInfo
        d["zeit_ms"] = Int64((zeit.timeIntervalSince1970 * 1000).rounded())
        return (try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys])) ?? Data()
    }

    /// Liest `aktion.json`; `nil`, wenn kaputt, „kamera“ oder älter als `hoechstalter`.
    static func ausDatei(_ daten: Data, jetzt: Date = Date()) -> SperrAktion? {
        guard let d = try? JSONSerialization.jsonObject(with: daten) as? [String: Any],
              let ms = (d["zeit_ms"] as? NSNumber)?.doubleValue else { return nil }
        let zeit = Date(timeIntervalSince1970: ms / 1000)
        guard abs(jetzt.timeIntervalSince(zeit)) <= hoechstalter else { return nil }
        let a = SperrAktion(userInfo: d)
        return a == .kamera ? nil : a
    }
}
