import Foundation
import Observation

/// Ein Wert aus einem Laborbefund.
public struct Laborwert: Codable, Hashable, Identifiable, Sendable {
    /// Kennung aus dem Katalog (`ferritin`, `tsh` …) oder ein freier Name bei Werten, die der Katalog nicht kennt.
    public var kennung: String
    public var wert: Double
    public var einheit: String
    /// Referenzbereich, wie er auf dem Befund steht (geht dem üblichen Bereich aus dem Katalog vor).
    public var von: Double?
    public var bis: Double?

    public var id: String { kennung }

    public init(kennung: String, wert: Double, einheit: String, von: Double? = nil, bis: Double? = nil) {
        self.kennung = kennung; self.wert = wert; self.einheit = einheit; self.von = von; self.bis = bis
    }
}

/// Ein Befund: alle Werte einer Blutabnahme.
public struct Befund: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// Tag der Abnahme, `JJJJ-MM-TT`.
    public var datum: String
    public var werte: [Laborwert]
    /// `scan` (mit der Kamera gelesen) oder `hand`.
    public var quelle: String

    public init(id: UUID = UUID(), datum: String, werte: [Laborwert], quelle: String = "scan") {
        self.id = id; self.datum = datum; self.werte = werte; self.quelle = quelle
    }
}

/// Wie ein Wert zu seinem Bereich liegt.
public enum LaborLage: String, Sendable {
    case darunter, imBereich, darueber, ohneBereich

    public var text: String {
        switch self {
        case .darunter: "unter dem Bereich"
        case .imBereich: "im Bereich"
        case .darueber: "über dem Bereich"
        case .ohneBereich: "ohne Bereich"
        }
    }
}

/// Was Scotty über einen Laborwert weiß: Name, Schreibweisen auf Befunden, übliche Einheit und üblicher Bereich.
/// Die Bereiche sind gängige Richtwerte für Erwachsene und ersetzen nie den Bereich des eigenen Labors.
public struct LaborMarker: Hashable, Identifiable, Sendable {
    public enum Gruppe: String, CaseIterable, Sendable {
        case blutbild = "Blutbild"
        case eisen = "Eisen und Vitamine"
        case stoffwechsel = "Zucker und Schilddrüse"
        case fette = "Blutfette"
        case organe = "Leber und Niere"
        case hormone = "Hormone und Entzündung"
        case salze = "Mineralstoffe"
        case sonstige = "Weitere Werte"
    }

    public var kennung: String
    public var name: String
    public var gruppe: Gruppe
    public var einheit: String
    /// Schreibweisen, an denen der Wert auf einem Befund erkannt wird (klein, ohne Umlaute; längste zuerst prüfen).
    public var namen: [String]
    /// Üblicher Bereich (allgemein bzw. für Männer) und abweichend für Frauen.
    public var von: Double?
    public var bis: Double?
    public var vonW: Double?
    public var bisW: Double?
    /// Ein Satz: wofür der Wert steht.
    public var satz: String

    public var id: String { kennung }

    public func bereich(weiblich: Bool) -> (von: Double?, bis: Double?) {
        weiblich && (vonW != nil || bisW != nil) ? (vonW, bisW) : (von, bis)
    }
}

public enum LaborKatalog {
    private static func m(_ k: String, _ n: String, _ g: LaborMarker.Gruppe, _ e: String, _ namen: [String],
                          _ von: Double?, _ bis: Double?, w: (Double?, Double?)? = nil, _ satz: String) -> LaborMarker {
        LaborMarker(kennung: k, name: n, gruppe: g, einheit: e, namen: namen, von: von, bis: bis, vonW: w?.0, bisW: w?.1, satz: satz)
    }

    public static let alle: [LaborMarker] = [
        m("haemoglobin", "Hämoglobin", .blutbild, "g/dl", ["hamoglobin", "haemoglobin", "hgb", "hb"], 13.5, 17.5, w: (12, 16),
          "Der rote Blutfarbstoff, der Sauerstoff trägt. Zu wenig macht müde."),
        m("erythrozyten", "Erythrozyten", .blutbild, "/pl", ["erythrozyten", "ery", "rbc"], 4.3, 5.9, w: (3.9, 5.3),
          "Die roten Blutkörperchen."),
        m("haematokrit", "Hämatokrit", .blutbild, "%", ["hamatokrit", "haematokrit", "hkt", "hct"], 40, 52, w: (36, 46),
          "Anteil der Blutzellen am Blut. Hängt auch davon ab, wie viel du getrunken hast."),
        m("mcv", "MCV", .blutbild, "fl", ["mcv"], 80, 98, "Größe der roten Blutkörperchen. Hilft, Eisen- und Vitaminmangel zu unterscheiden."),
        m("leukozyten", "Leukozyten", .blutbild, "/nl", ["leukozyten", "leuko", "wbc"], 4, 10, "Die weißen Blutkörperchen, Teil der Abwehr."),
        m("thrombozyten", "Thrombozyten", .blutbild, "/nl", ["thrombozyten", "thrombo", "plt"], 150, 400, "Die Blutplättchen, wichtig für die Gerinnung."),

        m("ferritin", "Ferritin", .eisen, "µg/l", ["ferritin"], 30, 300, w: (15, 150), "Der Eisenspeicher. Niedrig bei Müdigkeit ein häufiger Fund."),
        m("eisen", "Eisen", .eisen, "µg/dl", ["eisen", "fe"], 60, 160, "Eisen im Blut. Schwankt über den Tag, der Speicher (Ferritin) sagt mehr."),
        m("transferrinsaettigung", "Transferrinsättigung", .eisen, "%", ["transferrinsattigung", "transferrinsaettigung", "transferrin-sattigung", "tsat"], 16, 45,
          "Wie voll die Eisentransporter beladen sind."),
        m("vitamin_d", "Vitamin D (25-OH)", .eisen, "ng/ml", ["25-oh-vitamin d", "25-oh vitamin d", "vitamin d3", "vitamin d", "25-oh-d", "25(oh)d"], 20, 60,
          "Wichtig für Knochen und Muskeln. Im Winter in Deutschland oft niedrig."),
        m("vitamin_b12", "Vitamin B12", .eisen, "pg/ml", ["vitamin b12", "vitamin b 12", "cobalamin", "b12"], 200, 900, "Für Blutbildung und Nerven."),
        m("folsaeure", "Folsäure", .eisen, "ng/ml", ["folsaure", "folsaeure", "folat"], 4, 20, "Für Blutbildung und Zellteilung."),

        m("glukose", "Glukose (nüchtern)", .stoffwechsel, "mg/dl", ["glukose", "glucose", "blutzucker"], 70, 99, "Der Blutzucker im nüchternen Zustand."),
        m("hba1c", "HbA1c", .stoffwechsel, "%", ["hba1c", "hb a1c"], 4.0, 5.6, "Der Blutzucker im Schnitt der letzten zwei bis drei Monate."),
        m("tsh", "TSH", .stoffwechsel, "mU/l", ["tsh basal", "tsh"], 0.4, 4.0, "Steuert die Schilddrüse. Abweichungen können Müdigkeit oder Unruhe erklären."),

        m("cholesterin", "Cholesterin gesamt", .fette, "mg/dl", ["gesamtcholesterin", "gesamt-cholesterin", "cholesterin gesamt", "cholesterin"], nil, 200, "Die Summe aller Cholesterin-Anteile."),
        m("ldl", "LDL-Cholesterin", .fette, "mg/dl", ["ldl-cholesterin", "ldl cholesterin", "ldl"], nil, 130, "Der Anteil, der Gefäße belasten kann."),
        m("hdl", "HDL-Cholesterin", .fette, "mg/dl", ["hdl-cholesterin", "hdl cholesterin", "hdl"], 40, nil, w: (45, nil), "Der schützende Anteil. Hier ist mehr besser."),
        m("triglyzeride", "Triglyzeride", .fette, "mg/dl", ["triglyzeride", "triglyceride", "tg"], nil, 150, "Blutfette, die stark vom Essen der letzten Tage abhängen."),

        m("got", "GOT (AST)", .organe, "U/l", ["got (ast)", "got/ast", "asat", "got", "ast"], nil, 50, w: (nil, 35), "Leberwert. Steigt auch nach hartem Krafttraining."),
        m("gpt", "GPT (ALT)", .organe, "U/l", ["gpt (alt)", "gpt/alt", "alat", "gpt", "alt"], nil, 50, w: (nil, 35), "Leberwert."),
        m("ggt", "Gamma-GT", .organe, "U/l", ["gamma-gt", "gamma gt", "ggt", "g-gt"], nil, 60, w: (nil, 40), "Leberwert, reagiert unter anderem auf Alkohol."),
        m("kreatinin", "Kreatinin", .organe, "mg/dl", ["kreatinin", "creatinin"], 0.7, 1.2, w: (0.5, 0.9), "Nierenwert. Mit viel Muskelmasse oder Kreatin oft etwas höher."),
        m("harnsaeure", "Harnsäure", .organe, "mg/dl", ["harnsaure", "harnsaeure"], 3.4, 7.0, w: (2.4, 5.7), "Abbauprodukt, das sich bei viel Fleisch und Alkohol erhöht."),

        m("testosteron", "Testosteron", .hormone, "ng/ml", ["testosteron gesamt", "gesamt-testosteron", "testosteron"], 3.0, 10.0, w: (0.1, 0.7), "Hormon für Muskelaufbau, Antrieb und Erholung."),
        m("crp", "CRP", .hormone, "mg/l", ["c-reaktives protein", "crp"], nil, 5, "Zeigt Entzündungen an. Nach einem Infekt oder harten Training kurz erhöht."),

        m("natrium", "Natrium", .salze, "mmol/l", ["natrium"], 135, 145, "Mineralstoff für den Wasserhaushalt."),
        m("kalium", "Kalium", .salze, "mmol/l", ["kalium"], 3.5, 5.1, "Mineralstoff für Muskeln und Herz."),
        m("calcium", "Calcium", .salze, "mmol/l", ["calcium", "kalzium"], 2.1, 2.6, "Mineralstoff für Knochen und Muskeln."),
        m("magnesium", "Magnesium", .salze, "mmol/l", ["magnesium"], 0.7, 1.05, "Mineralstoff für Muskeln und Nerven."),
    ]

    public static func marker(_ kennung: String) -> LaborMarker? { alle.first { $0.kennung == kennung } }

    public static func name(_ kennung: String) -> String { marker(kennung)?.name ?? kennung }

    /// Der Bereich, der für einen Wert gilt: der vom Befund, sonst der übliche aus dem Katalog – aber nur, wenn die
    /// Einheit dieselbe ist (ein Bereich in anderer Einheit wäre falsch).
    public static func bereich(_ w: Laborwert, weiblich: Bool) -> (von: Double?, bis: Double?, vomBefund: Bool) {
        if w.von != nil || w.bis != nil { return (w.von, w.bis, true) }
        guard let m = marker(w.kennung), LaborLeser.einheitGleich(m.einheit, w.einheit) else { return (nil, nil, false) }
        let b = m.bereich(weiblich: weiblich)
        return (b.von, b.bis, false)
    }

    public static func lage(_ w: Laborwert, weiblich: Bool) -> LaborLage {
        let b = bereich(w, weiblich: weiblich)
        if b.von == nil, b.bis == nil { return .ohneBereich }
        if let von = b.von, w.wert < von { return .darunter }
        if let bis = b.bis, w.wert > bis { return .darueber }
        return .imBereich
    }
}

/// Liest Laborwerte aus dem Text eines fotografierten Befunds. Reine Textarbeit, ohne Kamera – so ist sie testbar.
public enum LaborLeser {
    /// Ein erkanntes Textstück mit seiner Lage auf der Seite (0…1, y von oben).
    public struct Stueck: Sendable {
        public var text: String
        public var x: Double
        public var y: Double
        public var hoehe: Double

        public init(text: String, x: Double, y: Double, hoehe: Double) {
            self.text = text; self.x = x; self.y = y; self.hoehe = hoehe
        }
    }

    /// Befunde sind Tabellen: Die Texterkennung liefert einzelne Zellen. Hier werden Zellen auf gleicher Höhe wieder
    /// zu Zeilen zusammengesetzt, von links nach rechts.
    public static func zeilen(_ stuecke: [Stueck]) -> [String] {
        var reihen: [[Stueck]] = []
        for s in stuecke.sorted(by: { $0.y < $1.y }) {
            if let i = reihen.indices.last, let erste = reihen[i].first, abs(erste.y - s.y) < max(erste.hoehe, s.hoehe) * 0.6 {
                reihen[i].append(s)
            } else {
                reihen.append([s])
            }
        }
        return reihen.map { $0.sorted { $0.x < $1.x }.map(\.text).joined(separator: "  ") }
    }

    static let zahl = #"\d+(?:[.,]\d+)?"#
    static let einheiten = ["mio/µl", "tsd/µl", "mio/ul", "tsd/ul", "g/dl", "mg/dl", "µg/dl", "ug/dl", "µg/l", "ug/l", "ng/ml", "pg/ml", "mg/l",
                            "mu/l", "µu/ml", "µiu/ml", "uu/ml", "miu/l", "mmol/l", "nmol/l", "pmol/l", "µmol/l", "u/l", "/nl", "/pl", "g/l", "fl", "pg", "%"]

    static func schlicht(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: "ä", with: "a").replacingOccurrences(of: "ö", with: "o")
            .replacingOccurrences(of: "ü", with: "u").replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "μ", with: "µ")
    }

    static func wert(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }

    /// Gleiche Einheit trotz verschiedener Schreibweise („µg/l“ = „ng/ml“, „/nl“ = „Tsd/µl“ …).
    public static func einheitGleich(_ a: String, _ b: String) -> Bool {
        func norm(_ e: String) -> String {
            let s = schlicht(e).replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "ug", with: "µg")
            switch s {
            case "ng/ml", "µg/l": return "µg/l"
            case "/nl", "tsd/µl", "tsd/ul", "g/l": return "/nl"
            case "/pl", "mio/µl", "mio/ul": return "/pl"
            case "mu/l", "µu/ml", "µiu/ml", "uu/ml", "miu/l": return "mu/l"
            default: return s
            }
        }
        return norm(a) == norm(b)
    }

    /// Sucht in jeder Zeile nach einem bekannten Wert: Name, danach die erste Zahl, Einheit und Referenzbereich.
    /// Jeder Wert zählt einmal (der erste Treffer); Zeilen ohne Zahl nach dem Namen fallen weg.
    public static func lies(_ zeilen: [String]) -> [Laborwert] {
        // Längste Schreibweisen zuerst, damit „hdl-cholesterin“ vor „cholesterin“ greift.
        let suche = LaborKatalog.alle.flatMap { m in m.namen.map { (name: $0, marker: m) } }.sorted { $0.name.count > $1.name.count }
        var gefunden: [String: Laborwert] = [:]
        for roh in zeilen {
            let zeile = schlicht(roh)
            guard let treffer = suche.first(where: { enthaeltWort(zeile, $0.name) }),
                  gefunden[treffer.marker.kennung] == nil,
                  let stelle = zeile.range(of: treffer.name) else { continue }
            var rest = String(zeile[stelle.upperBound...])
            // Referenzbereich zuerst herauslösen, damit seine Zahlen nicht als Wert gelten.
            var von: Double?, bis: Double?
            if let r = rest.range(of: "(\(zahl))\\s*[-–—]\\s*(\(zahl))", options: .regularExpression) {
                let teile = rest[r].components(separatedBy: CharacterSet(charactersIn: "-–—")).map { $0.trimmingCharacters(in: .whitespaces) }
                // „13,5 - 17,5“ ist ein Bereich; ein einzelner Wert davor bleibt im Rest stehen.
                let davor = String(rest[..<r.lowerBound])
                if davor.range(of: zahl, options: .regularExpression) != nil, teile.count == 2 {
                    von = wert(teile[0]); bis = wert(teile[1])
                    rest = davor + " " + String(rest[r.upperBound...])
                }
            }
            if von == nil, bis == nil, let erste = rest.range(of: zahl, options: .regularExpression) {
                let danach = String(rest[erste.upperBound...])
                if let r = danach.range(of: "[<≤]\\s*(\(zahl))", options: .regularExpression),
                   let z = danach[r].range(of: zahl, options: .regularExpression) {
                    bis = wert(String(danach[r][z]))
                    rest = String(rest[..<erste.upperBound]) + " " + danach.replacingCharacters(in: r, with: " ")
                } else if let r = danach.range(of: "[>≥]\\s*(\(zahl))", options: .regularExpression),
                          let z = danach[r].range(of: zahl, options: .regularExpression) {
                    von = wert(String(danach[r][z]))
                    rest = String(rest[..<erste.upperBound]) + " " + danach.replacingCharacters(in: r, with: " ")
                }
            }
            guard let z = rest.range(of: zahl, options: .regularExpression), let w = wert(String(rest[z])) else { continue }
            // Längste Einheit zuerst, sonst gewinnt „g/dl“ in „mg/dl“.
            let einheit = einheiten.sorted { $0.count > $1.count }.first { rest.contains($0) }.map(schoen) ?? treffer.marker.einheit
            gefunden[treffer.marker.kennung] = Laborwert(kennung: treffer.marker.kennung, wert: w, einheit: einheit, von: von, bis: bis)
        }
        // In der Reihenfolge des Katalogs zurückgeben.
        return LaborKatalog.alle.compactMap { gefunden[$0.kennung] }
    }

    /// Kurznamen wie „hb“ oder „fe“ nur als ganzes Wort, nicht mitten in einem anderen.
    static func enthaeltWort(_ zeile: String, _ name: String) -> Bool {
        guard let r = zeile.range(of: name) else { return false }
        if name.count > 4 { return true }
        let davor = r.lowerBound == zeile.startIndex ? " " : String(zeile[zeile.index(before: r.lowerBound)])
        let danach = r.upperBound == zeile.endIndex ? " " : String(zeile[r.upperBound])
        return !(davor.first?.isLetter ?? false) && !(danach.first?.isLetter ?? false)
    }

    static func schoen(_ e: String) -> String {
        switch e {
        case "mu/l", "miu/l": "mU/l"
        case "u/l": "U/l"
        case "µu/ml", "µiu/ml", "uu/ml": "µU/ml"
        case "ug/l": "µg/l"
        case "ug/dl": "µg/dl"
        case "tsd/µl", "tsd/ul": "Tsd/µl"
        case "mio/µl", "mio/ul": "Mio/µl"
        default: e
        }
    }

    /// Datum der Abnahme aus dem Text („Abnahme: 21.11.2026“, sonst das erste Datum auf der Seite).
    public static func datum(_ zeilen: [String]) -> String? {
        let muster = #"(\d{1,2})\.(\d{1,2})\.(\d{4})"#
        func aus(_ s: String) -> String? {
            guard let r = s.range(of: muster, options: .regularExpression) else { return nil }
            let t = s[r].split(separator: ".").compactMap { Int($0) }
            guard t.count == 3, (1...31).contains(t[0]), (1...12).contains(t[1]), (2000...2100).contains(t[2]) else { return nil }
            return VertragsZeit.tagText(jahr: t[2], monat: t[1], tag: t[0])
        }
        let bevorzugt = zeilen.first { let z = schlicht($0); return z.contains("abnahme") || z.contains("entnahme") || z.contains("probeneingang") }
        return bevorzugt.flatMap(aus) ?? zeilen.lazy.compactMap(aus).first
    }
}

/// Alle Befunde, lokal gespeichert und als `Labor/labor.json` im Ablageort gespiegelt (Vertrag 1.26).
@MainActor
@Observable
public final class LaborSpeicher {
    @ObservationIgnored public let datei: URL
    /// Neueste zuerst.
    public private(set) var befunde: [Befund] = []

    public init(datei: URL) {
        self.datei = datei
        if let d = try? Data(contentsOf: datei), let b = try? JSONFormat.dekodierer(.labor).decode([Befund].self, from: d) {
            befunde = b.sorted { $0.datum > $1.datum }
        }
    }

    public func sichern(_ befund: Befund) {
        befunde = (befunde.filter { $0.id != befund.id } + [befund]).sorted { $0.datum > $1.datum }
        schreiben()
    }

    public func loeschen(_ befund: Befund) {
        befunde.removeAll { $0.id == befund.id }
        schreiben()
    }

    /// Nur für Beispieldaten und Tests.
    public func setze(_ liste: [Befund]) {
        befunde = liste.sorted { $0.datum > $1.datum }
        schreiben()
    }

    private func schreiben() {
        if let d = try? JSONFormat.kodierer(.labor).encode(befunde) { try? Dateien.schreibeAtomar(d, nach: datei) }
    }

    /// Der neueste Wert je Kennung, dazu der davor (für den Trend).
    public func verlauf(_ kennung: String) -> [(datum: String, wert: Laborwert)] {
        befunde.reversed().compactMap { b in b.werte.first { $0.kennung == kennung }.map { (b.datum, $0) } }
    }

    /// Jede Kennung, die es in irgendeinem Befund gibt, mit ihrem neuesten Wert.
    public var aktuell: [(datum: String, wert: Laborwert)] {
        var gesehen: Set<String> = []
        var liste: [(String, Laborwert)] = []
        for b in befunde {
            for w in b.werte where gesehen.insert(w.kennung).inserted { liste.append((b.datum, w)) }
        }
        return liste.map { (datum: $0.0, wert: $0.1) }
    }
}
