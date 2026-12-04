import Foundation

/// Ein Eintrag des Bundeslebensmittelschlüssels (Werte je 100 g essbarer Anteil).
public struct BLSEintrag: Decodable, Sendable, Hashable {
    /// BLS-Code; der erste Buchstabe ist die Hauptgruppe (B Brot, N Getränke, X/Y fertige Gerichte …).
    public let c: String
    public let n: String
    public let k: Double
    public let e: Double
    public let f: Double
    public let h: Double

    public var code: String { c }
    public var name: String { n }
    public var werte: Naehrwerte100 { Naehrwerte100(kcal: k, eiweiss: e, kohlenhydrate: h, fett: f) }
}

/// Der Bundeslebensmittelschlüssel als zweite, große Nährwerttabelle (7.140 deutsche Lebensmittel und Gerichte).
/// Er springt ein, wenn weder Marke noch die eigene Tabelle passen – vor der blinden Schätzung.
/// Er kennt keine Portionen und keine Markenprodukte (keine Energy-Drinks, Proteinpulver, Trinkmahlzeiten).
///
/// Quelle (in der App zu nennen, CC BY 4.0): Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS),
/// Version 4.0 — Deutsche Nährstoffdatenbank. Karlsruhe. DOI: 10.25826/Data20251217-134202-0
public struct BLSTabelle: Sendable {
    public let eintraege: [BLSEintrag]
    public let quelle: String
    private let woerter: [[String]]

    public init(eintraege: [BLSEintrag], quelle: String = "") {
        self.eintraege = eintraege
        self.quelle = quelle
        woerter = eintraege.map { Suchtext.kernWoerter($0.n) }
    }

    private struct Datei: Decodable {
        var quelle: String
        var eintraege: [BLSEintrag]
    }

    /// Aus dem App-Bundle; leer, wenn die Datei fehlt.
    public static func ausBundle(_ bundle: Bundle = .main) -> BLSTabelle {
        guard let url = bundle.url(forResource: "BLS", withExtension: "json"), let daten = try? Data(contentsOf: url),
              let d = try? JSONFormat.dekodierer(.knapp).decode(Datei.self, from: daten) else { return BLSTabelle(eintraege: []) }
        return BLSTabelle(eintraege: d.eintraege, quelle: d.quelle)
    }

    /// Einmal geladen und geteilt (erst beim ersten Zugriff).
    public static let standard: BLSTabelle = ausBundle()

    /// Passt ein gesuchtes Wort zu einem Wort des Eintrags? Gleich (auch Mehrzahl), oder das Wort des Eintrags endet
    /// darauf („Hackfleischbällchen“ für „Fleischbällchen“, „Laugenbrezel“ für „Brezel“). Wortanfänge zählen nicht,
    /// sonst fände „Fleischbällchen“ die Fleischbrühe.
    static func passt(_ gesucht: String, _ wort: String) -> Bool {
        Suchtext.gleich(gesucht, wort) || (gesucht.count >= 5 && wort.count > gesucht.count && wort.hasSuffix(gesucht))
    }

    /// Einträge, in deren Namen jedes Wort der Suche vorkommt; die mit den wenigsten zusätzlichen Wörtern zuerst.
    public func suche(_ text: String, hoechstens: Int = 6) -> [BLSEintrag] {
        let frage = Suchtext.kernWoerter(text)
        guard !frage.isEmpty else { return [] }
        var treffer: [(index: Int, mehr: Int)] = []
        for (i, w) in woerter.enumerated() {
            guard frage.allSatisfy({ f in w.contains { Self.passt(f, $0) } }) else { continue }
            treffer.append((i, w.count - frage.count))
        }
        treffer.sort { $0.mehr != $1.mehr ? $0.mehr < $1.mehr : eintraege[$0.index].n.count < eintraege[$1.index].n.count }
        return treffer.prefix(hoechstens).map { eintraege[$0.index] }
    }

    /// Faustwert für eine Portion je Hauptgruppe, weil der BLS keine Portionen kennt. Von Claude gesetzt, nicht
    /// geeicht; ein Ergebnis damit gilt deshalb als unsicher.
    public static func portion(_ code: String) -> (menge: Double, einheit: String, getraenk: Bool) {
        switch code.first {
        case "N": return (250, "ml", true)      // Getränke
        case "P": return (200, "ml", true)      // Alkoholisches
        case "B": return (50, "g", false)       // Brot: eine Scheibe
        case "C": return (60, "g", false)       // Getreide, Flocken
        case "D": return (80, "g", false)       // Backwaren: ein Stück
        case "E": return (200, "g", false)      // Teigwaren
        case "K": return (200, "g", false)      // Kartoffeln
        case "F", "G": return (150, "g", false) // Obst, Gemüse
        case "H", "M": return (100, "g", false) // Hülsenfrüchte, Milchprodukte
        case "Q": return (10, "g", false)       // Öle, Fette
        case "R": return (5, "g", false)        // Gewürze, Zutaten
        case "S", "W": return (30, "g", false)  // Süßes, Wurst
        case "T", "U", "V": return (150, "g", false) // Fisch, Fleisch
        default: return (300, "g", false)       // X, Y: fertige Gerichte
        }
    }
}
