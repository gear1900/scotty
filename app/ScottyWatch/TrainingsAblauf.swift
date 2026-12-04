import Foundation
import Observation
import WatchKit

/// Ablauf eines Trainings auf der Uhr: Übung wählen, Sätze eintragen, Pause, nächste Übung, Ende.
@MainActor
@Observable
final class TrainingsAblauf {
    enum Phase: Equatable {
        case bereit
        case satz
        case pause(bis: Date)
        case ende
    }

    private(set) var phase: Phase = .bereit
    /// Übungen dieses Trainings; die letzte ist die aktuelle.
    private(set) var uebungen: [UhrUebung] = []
    private(set) var vorgabe: UhrVorgabe?
    private(set) var beginn: Date?
    private(set) var workoutId = UUID().uuidString.lowercased()
    /// Nach dem Ende: was ans iPhone ging.
    private(set) var fertig: WatchTraining?
    var gewichtKg: Double = 20
    var wiederholungen: Double = 10
    var zeigtAuswahl = false
    var pauseSekunden: Int {
        didSet { UserDefaults.standard.set(pauseSekunden, forKey: "scotty.uhr.pause") }
    }

    let workout: WorkoutSitzung
    let empfang: UhrEmpfang
    private var pauseTask: Task<Void, Never>?
    private var startAufgabe: Task<Void, Never>?

    private static let laufendSchluessel = "scotty.uhr.laufend"

    /// Zwischenstand eines laufenden Trainings (überlebt einen Absturz der Uhr-App).
    private struct Laufend: Codable {
        var beginn: Date
        var workoutId: String
        var uebungen: [UhrUebung]
    }

    /// Übungen, wenn das iPhone noch nichts geschickt hat.
    static let grundUebungen = ["Bankdrücken", "Beinpresse", "Bizepscurls", "Kniebeugen", "Kreuzheben", "Latzug",
                                "Rudern am Kabel", "Schulterdrücken", "Trizepsdrücken"]

    init(workout: WorkoutSitzung, empfang: UhrEmpfang) {
        self.workout = workout
        self.empfang = empfang
        let p = UserDefaults.standard.integer(forKey: "scotty.uhr.pause")
        pauseSekunden = p > 0 ? p : UhrFormat.standardPauseSekunden
        if let daten = UserDefaults.standard.data(forKey: Self.laufendSchluessel),
           let l = try? UhrFormat.decoder().decode(Laufend.self, from: daten), !l.uebungen.isEmpty {
            beginn = l.beginn
            workoutId = l.workoutId
            uebungen = l.uebungen
            vorgabe = l.uebungen.last.flatMap { empfang.plan?.vorgabe(fuer: $0.name) }
            phase = .satz
        }
    }

    private func merken() {
        guard let beginn, !uebungen.isEmpty,
              let daten = try? UhrFormat.encoder().encode(Laufend(beginn: beginn, workoutId: workoutId, uebungen: uebungen))
        else { return }
        UserDefaults.standard.set(daten, forKey: Self.laufendSchluessel)
    }

    var plan: UhrPlan? { empfang.plan.flatMap { $0.hatPlan() ? $0 : nil } }

    var aktuelle: UhrUebung? { uebungen.last }

    var schrittKg: Double { vorgabe?.schrittKg.flatMap { $0 > 0 ? $0 : nil } ?? 2.5 }

    /// Satznummer des nächsten Satzes (1, 2, …) und Ziel aus dem Plan.
    var satzNummer: Int { (aktuelle?.saetze.count ?? 0) + 1 }
    var satzZiel: Int? { vorgabe?.saetze }

    var satzAnzahl: Int { uebungen.reduce(0) { $0 + $1.saetze.count } }

    /// Planübungen, die in diesem Training noch nicht dran waren.
    var offenePlanUebungen: [UhrVorgabe] {
        (plan?.uebungen ?? []).filter { v in !uebungen.contains { UhrPlan.schluessel($0.name) == UhrPlan.schluessel(v.name) && !$0.saetze.isEmpty } }
    }

    /// Alle Übungen zur Auswahl (Katalog vom iPhone, sonst eine kurze Grundliste).
    var alleUebungen: [UhrVorgabe] {
        let k = empfang.plan?.katalog ?? []
        return k.isEmpty ? Self.grundUebungen.map { UhrVorgabe(name: $0) } : k
    }

    /// Nächste Übung laut Plan (nicht die aktuelle).
    var naechstePlanUebung: UhrVorgabe? {
        offenePlanUebungen.first { UhrPlan.schluessel($0.name) != UhrPlan.schluessel(aktuelle?.name ?? "") }
    }

    // MARK: Abläufe

    func trainingStarten() {
        let jetzt = Date()
        beginn = jetzt
        workoutId = UUID().uuidString.lowercased()
        uebungen = []
        fertig = nil
        if let erste = plan?.uebungen.first {
            waehle(erste)
        } else {
            phase = .satz
            zeigtAuswahl = true
        }
        merken()
        let id = workoutId
        startAufgabe = Task { await workout.starten(beginn: jetzt, kennung: id) }
    }

    func waehle(_ v: UhrVorgabe) {
        zeigtAuswahl = false
        pauseTask?.cancel()
        // Aktuelle Übung ohne Satz einfach ersetzen.
        if let a = aktuelle, a.saetze.isEmpty { uebungen.removeLast() }
        let vorlage = (empfang.plan?.vorgabe(fuer: v.name)).map { p in
            UhrVorgabe(name: v.name, saetze: v.saetze ?? p.saetze, wiederholungen: v.wiederholungen ?? p.wiederholungen,
                       gewichtKg: v.gewichtKg ?? p.gewichtKg, schrittKg: v.schrittKg ?? p.schrittKg,
                       muskelgruppe: v.muskelgruppe ?? p.muskelgruppe)
        } ?? v
        vorgabe = vorlage
        uebungen.append(UhrUebung(name: v.name, begonnen: Date()))
        gewichtKg = vorlage.gewichtKg ?? 0
        wiederholungen = Double(vorlage.wiederholungen ?? 10)
        phase = .satz
        merken()
    }

    func satzFertig(jetzt: Date = Date()) {
        guard !uebungen.isEmpty else { return }
        let satz = UhrSatz(gewichtKg: max(0, (gewichtKg / 0.25).rounded() * 0.25),
                           wiederholungen: max(0, Int(wiederholungen.rounded())), um: jetzt)
        uebungen[uebungen.count - 1].saetze.append(satz)
        merken()
        WKInterfaceDevice.current().play(.success)
        pauseStarten(bis: jetzt.addingTimeInterval(Double(pauseSekunden)))
    }

    func pauseStarten(bis: Date) {
        phase = .pause(bis: bis)
        pauseTask?.cancel()
        pauseTask = Task { [weak self] in
            let rest = bis.timeIntervalSinceNow
            if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
            guard !Task.isCancelled, let self, case .pause = self.phase else { return }
            WKInterfaceDevice.current().play(.notification)
            self.phase = .satz
        }
    }

    /// Pause verlängern oder kürzen (merkt sich die Länge auch fürs nächste Mal).
    func pauseAendern(um sekunden: Int) {
        guard case .pause(let bis) = phase else { return }
        pauseSekunden = min(600, max(15, pauseSekunden + sekunden))
        let neu = bis.addingTimeInterval(Double(sekunden))
        if neu <= Date() { pauseBeenden() } else { pauseStarten(bis: neu) }
    }

    func pauseBeenden() {
        pauseTask?.cancel()
        if case .pause = phase { phase = .satz }
    }

    /// Weiter zur nächsten Planübung, sonst Auswahl öffnen.
    func naechsteUebung() {
        pauseBeenden()
        if let n = naechstePlanUebung { waehle(n) } else { zeigtAuswahl = true }
    }

    func trainingBeenden() async {
        pauseTask?.cancel()
        // Erst fertig starten lassen (wartet ggf. auf die Health-Freigabe), sonst bliebe die Sitzung verwaist.
        await startAufgabe?.value
        startAufgabe = nil
        let ende = Date()
        let start = beginn ?? ende
        let gespeichert = await workout.beenden(ende: ende)
        let t = WatchTraining(workoutId: workoutId, beginn: start, ende: ende, kcal: workout.kcal,
                            pulsMittel: workout.pulsMittel, inHealth: gespeichert,
                            uebungen: uebungen.filter { !$0.saetze.isEmpty })
        fertig = t
        if !t.uebungen.isEmpty { empfang.senden(t) }
        phase = .ende
        // Das Training liegt jetzt im Merkzettel der Übertragung, der Zwischenstand wird nicht mehr gebraucht.
        UserDefaults.standard.removeObject(forKey: Self.laufendSchluessel)
    }

    func zurueckZumStart() {
        UserDefaults.standard.removeObject(forKey: Self.laufendSchluessel)
        phase = .bereit
        uebungen = []
        vorgabe = nil
        beginn = nil
        fertig = nil
    }

    // MARK: Bildschirmfotos (nur Debug, per Startargument)

    #if DEBUG
    func demo(_ ziel: String) {
        let jetzt = Date()
        beginn = jetzt.addingTimeInterval(-24 * 60)
        guard ziel != "heute", let p = empfang.plan else { return }
        waehle(p.uebungen[0])
        for i in 0..<3 {
            uebungen[0].saetze.append(UhrSatz(gewichtKg: 42.5, wiederholungen: 10,
                                              um: jetzt.addingTimeInterval(Double(-20 + i * 3) * 60)))
        }
        waehle(p.uebungen[1])
        uebungen[1].saetze.append(UhrSatz(gewichtKg: 50, wiederholungen: 10, um: jetzt.addingTimeInterval(-120)))
        switch ziel {
        case "pause": phase = .pause(bis: jetzt.addingTimeInterval(72))
        case "ende":
            fertig = WatchTraining(workoutId: workoutId, beginn: beginn ?? jetzt, ende: jetzt, kcal: 186,
                                 pulsMittel: 112, inHealth: true, uebungen: uebungen)
            phase = .ende
        default: phase = .satz
        }
    }
    #endif
}
