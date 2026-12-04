import ActivityKit
import Foundation

/// Gemeinsamer Ordner von App und Widgets.
enum WidgetAblage {
    static let gruppe = "group.de.jopfattheicher.scotty"
    private static let warteschlangeSchluessel = "widgetWarteschlange"

    private static var datei: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: gruppe)?.appendingPathComponent("widget-stand.json")
    }

    static func lesen() -> WidgetStand? {
        guard let datei, let d = try? Data(contentsOf: datei) else { return nil }
        return try? JSONDecoder().decode(WidgetStand.self, from: d)
    }

    static func schreiben(_ s: WidgetStand) {
        guard let datei, let d = try? JSONEncoder().encode(s) else { return }
        try? d.write(to: datei, options: [.atomic])
    }

    /// Falls iOS einen Knopf in der Erweiterung statt in der App ausführt: Die App holt ihn beim nächsten Start nach.
    static func vormerken(_ a: WidgetAktion, jetzt: Date = Date()) {
        guard let u = UserDefaults(suiteName: gruppe) else { return }
        var liste = (u.data(forKey: warteschlangeSchluessel)).flatMap { try? JSONDecoder().decode([VorgemerkteAktion].self, from: $0) } ?? []
        liste.append(VorgemerkteAktion(aktion: a, zeit: jetzt))
        if let d = try? JSONEncoder().encode(liste) { u.set(d, forKey: warteschlangeSchluessel) }
    }

    static func vorgemerkteHolen() -> [VorgemerkteAktion] {
        guard let u = UserDefaults(suiteName: gruppe), let d = u.data(forKey: warteschlangeSchluessel) else { return [] }
        u.removeObject(forKey: warteschlangeSchluessel)
        return (try? JSONDecoder().decode([VorgemerkteAktion].self, from: d)) ?? []
    }
}

/// Was ein Knopf auf Sperrbildschirm, Widget oder im Kontrollzentrum auslöst.
enum WidgetAktion: Codable, Equatable, Sendable {
    /// „Satz fertig“: aktueller Satz mit den Werten des letzten Satzes bzw. der Vorbelegung.
    case satzGeschafft
    /// „Nächste Übung“: offene Übung abschließen, das nächste Gerätefoto beginnt eine neue.
    case naechsteUebung
    case wasser
    case kreatin
}

struct VorgemerkteAktion: Codable, Equatable, Sendable {
    var aktion: WidgetAktion
    var zeit: Date
}

/// Alles, was die Widgets anzeigen. Die App schreibt es, die Widgets lesen nur.
struct WidgetStand: Codable, Equatable, Sendable {
    struct GewichtPunkt: Codable, Equatable, Sendable, Identifiable {
        var datum: Date
        var kg: Double
        var id: Date { datum }
    }

    /// Bis dahin gelten die Tageswerte (Bio-Tag: bis in die Nacht hinein).
    var gueltigBis: Date
    var kcal: Double?
    var kcalZiel: Double?
    var eiweiss: Double?
    var eiweissZiel: Double?
    var trinkenMl: Double
    var trinkenZiel: Double?
    var kreatin: Bool
    var schlafMin: Int?
    var schlafBedarfMin: Int
    var erholung: Int?
    var hrv: Int?
    var pulsNacht: Int?
    var gewicht: [GewichtPunkt]
    var gewichtSchnitt: Double?
    var naechstesTraining: Date?
    /// Über dem Kalorien-Limit (nur beim Ziel „höchstens“, wie der Essen-Ring der App: `ZielRechnung.kcalLage`).
    /// Optional, damit ein älterer `widget-stand.json` lesbar bleibt (F17).
    var kcalDrueber: Bool? = nil

    func tageswerteGelten(jetzt: Date = Date()) -> Bool { jetzt < gueltigBis }

    static var beispiel: WidgetStand {
        let heute = Calendar.current.startOfDay(for: Date())
        let punkte = (0..<8).compactMap { i -> GewichtPunkt? in
            Calendar.current.date(byAdding: .day, value: i - 7, to: heute).map { GewichtPunkt(datum: $0, kg: 77 + Double(i) * 0.05) }
        }
        return WidgetStand(gueltigBis: .distantFuture, kcal: 1850, kcalZiel: 2300, eiweiss: 104, eiweissZiel: 125, trinkenMl: 1900,
                           trinkenZiel: 2500, kreatin: true, schlafMin: 479, schlafBedarfMin: 480, erholung: 5, hrv: 71,
                           pulsNacht: 61, gewicht: punkte, gewichtSchnitt: 77.2,
                           naechstesTraining: Calendar.current.date(byAdding: .hour, value: 16, to: Date()))
    }
}

/// Die Trainings-Karte auf dem Sperrbildschirm und in der Dynamic Island.
struct TrainingsKarteAttribute: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var uebung: String
        /// Nächster offener Satz (1-basiert); `nil` = alle geschafft.
        var satz: Int?
        var saetze: Int
        var gewichtKg: Double?
        var wiederholungen: Int?
        var mitGewicht: Bool
        var unterstuetzt: Bool
        /// Im Supersatz die andere Übung.
        var andere: String?
        var verbund: String?
        /// Seit dem letzten geschafften Satz (für die Pausenuhr).
        var pauseSeit: Date?
        /// Übung ohne Sätze (Laufband, Dehnen): kein „Satz fertig“.
        var ausdauer: Bool? = nil
        /// Übung über „Nächste Übung“ abgeschlossen, die nächste hat noch nicht begonnen.
        var zwischen: Bool? = nil

        var istZwischen: Bool { zwischen == true }
    }
}

/// Zahl für die Anzeige: „7,5“ statt „7.5“.
func widgetZahl(_ g: Double) -> String {
    g == g.rounded() ? String(Int(g)) : String(format: "%.1f", g).replacingOccurrences(of: ".", with: ",")
}
