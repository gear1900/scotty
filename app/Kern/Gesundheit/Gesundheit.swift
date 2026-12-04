import Foundation
import Observation

/// Apple Health in der App: Verbindungszustand, gelesene Tage und das Schreiben von
/// `Gesundheit/gesundheit.json` (Vertrag 1.1) in den Ablageordner.
///
/// Geschrieben wird beim Start, beim Wechsel in den Vordergrund und nach jedem Foto – höchstens alle
/// 15 Minuten, und nur, wenn der Nutzer Apple Health verbunden hat. Die Erlaubnis wird nie von selbst angefragt
/// (nicht beim Kaltstart über die Kamera), nur über „Apple Health verbinden“.
@MainActor
@Observable
public final class Gesundheit {
    public enum Zustand: Sendable, Equatable {
        /// Kein Apple Health auf diesem Gerät.
        case nichtVerfuegbar
        /// Noch nie verbunden: Hinweis auf „Heute“, Zeile in den Einstellungen.
        case nichtVerbunden
        /// Erlaubnis wurde angefragt. Welche Werte der Nutzer freigegeben hat, sieht Scotty nur an den Daten.
        case verbunden
    }

    public private(set) var zustand: Zustand = .nichtVerbunden
    /// Die letzten 30 Tage (älteste zuerst), sobald einmal gelesen.
    public private(set) var tage: [GesundheitsTag] = []
    public private(set) var gelesenUm: Date?
    public private(set) var geschriebenUm: Date?
    public private(set) var fehler: String?
    public private(set) var verbindet = false
    /// Spur A – was eine Uhr nach Health schreibt, in der Form des Bandes: Nächte mit Phasen und Nachtpuls
    /// (älteste zuerst), Nachtpuls-Kurven je Aufwachtag, Workouts der letzten 30 Tage (alle Quellen) und die
    /// jüngste Pulsprobe.
    public private(set) var naechte: [BandTag] = []
    public private(set) var nachtPuls: [String: [NachtPulsPunkt]] = [:]
    public private(set) var workouts: [UhrTraining] = []
    public private(set) var pulsZuletzt: Date?
    /// Health ist schon verbunden, aber für neu dazugekommene Werte (Puls, Workouts) wurde noch nie gefragt:
    /// HealthKit liefert dafür still nichts. Dann bietet die Oberfläche „Puls und Workouts erlauben“ an.
    public private(set) var neueFreigaben = false

    @ObservationIgnored let quelle: GesundheitsQuelle
    @ObservationIgnored private let einstellungen: Einstellungen
    @ObservationIgnored private let workoutsDatei: URL?
    @ObservationIgnored private var laufend: Task<Void, Never>?
    @ObservationIgnored public var kalender: Calendar = .current
    /// Wird gerufen, wenn sich die Workouts aus Health geändert haben (dann rechnet der Kern den Stand neu).
    @ObservationIgnored public var nachNeuenWorkouts: (@MainActor () -> Void)?

    /// - Parameter workoutsDatei: Hier merkt sich die App die zuletzt gelesenen Workouts, damit `stand.json`
    ///   nach einem Kaltstart nicht ohne sie neu gerechnet wird (nil: nur im Speicher).
    public init(quelle: GesundheitsQuelle, einstellungen: Einstellungen, workoutsDatei: URL? = nil) {
        self.quelle = quelle
        self.einstellungen = einstellungen
        self.workoutsDatei = workoutsDatei
        if let workoutsDatei, let d = try? Data(contentsOf: workoutsDatei),
           let geladen = try? JSONFormat.dekodierer(.knapp).decode([UhrTraining].self, from: d) {
            workouts = geladen
        }
        if !quelle.verfuegbar {
            zustand = .nichtVerfuegbar
        } else if einstellungen.gesundheitGefragt {
            zustand = .verbunden
        }
    }

    /// Standardquelle: echtes Apple Health auf dem iPhone, Beispielwerte im Simulator und im Demo.
    public static func standardQuelle(demoZiel: String?) -> GesundheitsQuelle {
        if let demoZiel {
            return BeispielGesundheit(gefragt: !demoZiel.hasSuffix("-ohne-health"), mitUhr: demoZiel.hasSuffix("-ohne-band"),
                                      schreibt: true)
        }
        #if targetEnvironment(simulator)
        return BeispielGesundheit(gefragt: false)
        #else
        return HealthKitQuelle()
        #endif
    }

    /// Gleicht den Zustand mit Apple Health ab (z. B. nach Neuinstallation: Erlaubnis gibt es schon).
    public func zustandPruefen() async {
        guard quelle.verfuegbar else { zustand = .nichtVerfuegbar; return }
        if await quelle.schonGefragt() {
            einstellungen.gesundheitGefragt = true
        }
        zustand = einstellungen.gesundheitGefragt ? .verbunden : .nichtVerbunden
        let gefragt = await quelle.schonGefragt()
        neueFreigaben = einstellungen.gesundheitGefragt && !gefragt
    }

    /// „Apple Health verbinden“: Erlaubnis-Dialog (nur lesen), danach sofort lesen und schreiben.
    public func verbinden(ort: Ablageort) async {
        guard quelle.verfuegbar else { zustand = .nichtVerfuegbar; return }
        verbindet = true
        defer { verbindet = false }
        do {
            try await quelle.erlaubnisAnfragen()
            einstellungen.gesundheitGefragt = true
            zustand = .verbunden
            neueFreigaben = false
            fehler = nil
            await aktualisieren(ort: ort, erzwingen: true)
        } catch {
            fehler = "Apple Health hat nicht geantwortet: \(error.localizedDescription)"
        }
    }

    /// Liest die letzten 30 Tage und schreibt `gesundheit.json` – höchstens alle 15 Minuten
    /// (außer `erzwingen`). Ohne Verbindung passiert nichts.
    public func aktualisieren(ort: Ablageort, erzwingen: Bool = false, jetzt: Date = Zeitgeber.jetzt) async {
        guard zustand == .verbunden else { return }
        if let laufend {
            await laufend.value
            if !erzwingen { return }
        }
        let zuletzt = geschriebenUm ?? Dateien.aenderungsdatum(ort.gesundheitDatei)
        guard GesundheitsRechnung.sollSchreiben(zuletzt: zuletzt, jetzt: jetzt, erzwingen: erzwingen) else {
            if tage.isEmpty { await nurLesen(jetzt: jetzt) }
            return
        }
        let aufgabe = Task { await lesenUndSchreiben(ort: ort, jetzt: jetzt) }
        laufend = aufgabe
        await aufgabe.value
        laufend = nil
    }

    private func nurLesen(jetzt: Date) async {
        let k = kalender
        guard let von = k.date(byAdding: .day, value: -(GesundheitsRechnung.anzahlTage - 1), to: k.startOfDay(for: jetzt)),
              let roh = try? await quelle.lese(von: von, bis: jetzt, kalender: k) else { return }
        uebernehmen(roh, jetzt: jetzt)
    }

    /// Gelesene Rohdaten übernehmen: Tage für `gesundheit.json`, dazu die Uhr-Werte (nur im Speicher).
    private func uebernehmen(_ roh: GesundheitsRohdaten, jetzt: Date) {
        let k = kalender
        tage = GesundheitsRechnung.tage(aus: roh, jetzt: jetzt, kalender: k)
        naechte = UhrRechnung.naechte(roh, kalender: k)
        nachtPuls = UhrRechnung.nachtPuls(roh, naechte: naechte)
        let neueWorkouts = roh.workouts != workouts
        workouts = roh.workouts
        if neueWorkouts { workoutsMerken(roh.workouts) }
        if neueWorkouts { nachNeuenWorkouts?() }
        pulsZuletzt = roh.pulsZuletzt
        gelesenUm = jetzt
    }

    /// Sichert die Workouts. Eine leere Liste überschreibt die Datei nie (ein fehlgeschlagenes Lesen liefert leer).
    private func workoutsMerken(_ liste: [UhrTraining]) {
        guard let workoutsDatei, !liste.isEmpty, let d = try? JSONFormat.kodierer(.knapp).encode(liste) else { return }
        try? Dateien.schreibeAtomar(d, nach: workoutsDatei)
    }

    /// Pulsproben aus Health für einen Zeitraum (Training). Leer ohne Verbindung.
    public func pulsProben(von: Date, bis: Date) async -> [Messwert] {
        guard zustand == .verbunden, bis > von else { return [] }
        return (try? await quelle.puls(von: von, bis: bis)) ?? []
    }

    private func lesenUndSchreiben(ort: Ablageort, jetzt: Date) async {
        let k = kalender
        guard let von = k.date(byAdding: .day, value: -(GesundheitsRechnung.anzahlTage - 1), to: k.startOfDay(for: jetzt)) else { return }
        do {
            let roh = try await quelle.lese(von: von, bis: jetzt, kalender: k)
            uebernehmen(roh, jetzt: jetzt)
            let neu = tage
            let datei = GesundheitsDatei(erzeugt: jetzt, tage: neu)
            let ziel = ort.gesundheitDatei
            try await Task.detached(priority: .utility) {
                let daten = try JSONFormat.kodierer(.vertrag).encode(datei)
                try Dateien.koordiniertSchreiben(daten, nach: ziel)
            }.value
            geschriebenUm = jetzt
            fehler = nil
        } catch {
            fehler = error.localizedDescription
        }
    }

    /// Heute aus Health (falls gelesen).
    public var heute: GesundheitsTag? {
        tage.first { $0.datum == VertragsZeit.tagText(Zeitgeber.jetzt, zone: kalender.timeZone) }
    }
}
