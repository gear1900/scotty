import Foundation

// Nachrichtenformat zwischen iPhone und Apple Watch (WatchConnectivity). Liegt in beiden Zielen (Scotty und
// ScottyWatch); darum nur Foundation und reine Codable-Typen, nichts aus dem Kern.
//
// iPhone → Uhr: `UhrPlan` im applicationContext (immer nur der neueste zählt).
// Uhr → iPhone: `WatchTraining` per transferUserInfo (wird zugestellt, sobald das iPhone erreichbar ist, auch später).
// Beides als JSON-Daten unter einem Schlüssel, damit WatchConnectivity nur Plist-Typen sieht.

public enum UhrFormat {
    /// Steigt, wenn sich das Format inkompatibel ändert. Unbekannte Versionen werden verworfen.
    public static let version = 1
    /// Schlüssel im applicationContext für den Plan.
    public static let planSchluessel = "scotty.uhr.plan"
    /// Schlüssel in der userInfo für ein fertiges Training.
    public static let trainingSchluessel = "scotty.uhr.training"
    /// Pause zwischen zwei Sätzen, wenn nichts anderes eingestellt ist.
    public static let standardPauseSekunden = 90

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .deferredToDate
        e.outputFormatting = [.sortedKeys]
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .deferredToDate
        return d
    }
}

/// Vorgabe für eine Übung: aus dem Tagesplan oder dem Katalog (Vorbelegung fürs Eintragen auf der Uhr).
public struct UhrVorgabe: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    public var saetze: Int?
    public var wiederholungen: Int?
    public var gewichtKg: Double?
    /// Schritt fürs Gewicht an der Krone (Katalog `schritt_kg`), sonst 2,5 kg.
    public var schrittKg: Double?
    public var muskelgruppe: String?

    public var id: String { name }

    public init(name: String, saetze: Int? = nil, wiederholungen: Int? = nil, gewichtKg: Double? = nil,
                schrittKg: Double? = nil, muskelgruppe: String? = nil) {
        self.name = name; self.saetze = saetze; self.wiederholungen = wiederholungen; self.gewichtKg = gewichtKg
        self.schrittKg = schrittKg; self.muskelgruppe = muskelgruppe
    }
}

/// Was die Uhr vom iPhone weiß: Plan des Tages (falls es einen gibt) und alle Übungen für ein freies Training.
public struct UhrPlan: Codable, Hashable, Sendable {
    public var version: Int
    public var erzeugt: Date
    /// Titel des Tagesplans; `nil`: heute kein Plan, die Uhr bietet freies Training an.
    public var titel: String?
    public var hinweis: String?
    /// Übungen des Plans in Reihenfolge, schon mit Vorbelegung aus dem Katalog ergänzt.
    public var uebungen: [UhrVorgabe]
    /// Der Plan gilt bis hier (Beginn des nächsten Tages); danach zeigt die Uhr freies Training.
    public var gueltigBis: Date?
    /// Alle Übungen zur Auswahl (Katalog), alphabetisch.
    public var katalog: [UhrVorgabe]

    public init(version: Int = UhrFormat.version, erzeugt: Date, titel: String? = nil, hinweis: String? = nil,
                uebungen: [UhrVorgabe] = [], gueltigBis: Date? = nil, katalog: [UhrVorgabe] = []) {
        self.version = version; self.erzeugt = erzeugt; self.titel = titel; self.hinweis = hinweis
        self.uebungen = uebungen; self.gueltigBis = gueltigBis; self.katalog = katalog
    }

    /// Gibt es zum Zeitpunkt `jetzt` einen Plan?
    public func hatPlan(jetzt: Date = Date()) -> Bool {
        guard titel != nil, !uebungen.isEmpty else { return false }
        if let gueltigBis, jetzt >= gueltigBis { return false }
        return true
    }

    /// Vorgabe zu einer Übung: erst aus dem Plan, dann aus dem Katalog (Groß-/Kleinschreibung egal).
    public func vorgabe(fuer name: String) -> UhrVorgabe? {
        let n = UhrPlan.schluessel(name)
        return uebungen.first { UhrPlan.schluessel($0.name) == n } ?? katalog.first { UhrPlan.schluessel($0.name) == n }
    }

    static func schluessel(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public var kontext: [String: Any] {
        guard let daten = try? UhrFormat.encoder().encode(self) else { return [:] }
        return [UhrFormat.planSchluessel: daten]
    }

    public init?(kontext: [String: Any]) {
        guard let daten = kontext[UhrFormat.planSchluessel] as? Data,
              let p = try? UhrFormat.decoder().decode(UhrPlan.self, from: daten),
              p.version == UhrFormat.version else { return nil }
        self = p
    }
}

/// Ein Satz auf der Uhr: Gewicht (0 = Körpergewicht), Wiederholungen und wann „Satz fertig“ getippt wurde.
public struct UhrSatz: Codable, Hashable, Sendable {
    public var gewichtKg: Double
    public var wiederholungen: Int
    public var um: Date

    public init(gewichtKg: Double, wiederholungen: Int, um: Date) {
        self.gewichtKg = gewichtKg; self.wiederholungen = wiederholungen; self.um = um
    }
}

/// Eine Übung eines Uhr-Trainings. `id` ist die Kennung des Eintrags auf dem iPhone (UUID, Kleinbuchstaben):
/// Kommt dieselbe Übertragung doppelt an, entsteht kein zweiter Eintrag.
public struct UhrUebung: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var begonnen: Date
    public var saetze: [UhrSatz]

    public init(id: String = UUID().uuidString.lowercased(), name: String, begonnen: Date, saetze: [UhrSatz] = []) {
        self.id = id; self.name = name; self.begonnen = begonnen; self.saetze = saetze
    }
}

/// Fertiges Training von der Uhr.
public struct WatchTraining: Codable, Hashable, Sendable, Identifiable {
    public var version: Int
    /// Kennung des Workouts (UUID, Kleinbuchstaben); doppelte Übertragungen erkennt das iPhone daran.
    public var workoutId: String
    public var beginn: Date
    public var ende: Date
    /// Aktive Kilokalorien laut Workout (nur zur Info).
    public var kcal: Double?
    /// Mittlerer Puls laut Workout (nur zur Info).
    public var pulsMittel: Double?
    /// Ob das Workout in Apple Health gespeichert wurde.
    public var inHealth: Bool
    public var uebungen: [UhrUebung]

    public var id: String { workoutId }

    public init(version: Int = UhrFormat.version, workoutId: String = UUID().uuidString.lowercased(), beginn: Date,
                ende: Date, kcal: Double? = nil, pulsMittel: Double? = nil, inHealth: Bool = false,
                uebungen: [UhrUebung] = []) {
        self.version = version; self.workoutId = workoutId; self.beginn = beginn; self.ende = ende; self.kcal = kcal
        self.pulsMittel = pulsMittel; self.inHealth = inHealth; self.uebungen = uebungen
    }

    /// Anzahl gespeicherter Sätze über alle Übungen.
    public var satzAnzahl: Int { uebungen.reduce(0) { $0 + $1.saetze.count } }

    public var userInfo: [String: Any] {
        guard let daten = try? UhrFormat.encoder().encode(self) else { return [:] }
        return [UhrFormat.trainingSchluessel: daten]
    }

    public init?(userInfo: [String: Any]) {
        guard let daten = userInfo[UhrFormat.trainingSchluessel] as? Data else { return nil }
        self.init(daten: daten)
    }

    /// Aus den JSON-Daten (z. B. nach dem Herausnehmen aus der userInfo in einem anderen Thread).
    public init?(daten: Data) {
        guard let t = try? UhrFormat.decoder().decode(WatchTraining.self, from: daten),
              t.version == UhrFormat.version else { return nil }
        self = t
    }
}
