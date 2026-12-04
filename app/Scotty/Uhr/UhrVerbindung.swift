import Foundation
import Observation
import os
import WatchConnectivity

/// Verbindung zur Scotty-App auf der Apple Watch: schickt den Plan des Tages (applicationContext, bei jeder
/// Änderung des Stands) und nimmt fertige Trainings an (transferUserInfo, kommt auch später noch an).
/// Läuft immer mit dem echten Kern (`ScottyKern.app`), nie mit Beispieldaten.
@MainActor
final class UhrVerbindung: NSObject {
    static let shared = UhrVerbindung()

    private let log = Logger(subsystem: "de.jopfattheicher.scotty", category: "Uhr")
    private var kern: ScottyKern?
    private var letzterPlan: UhrPlan?
    /// Übertragungen, die beim Anlegen scheiterten: beim nächsten Start noch einmal.
    private static let offenSchluessel = "scotty.uhr.offen"

    func starten(kern: ScottyKern) {
        guard self.kern == nil, WCSession.isSupported() else { return }
        self.kern = kern
        let s = WCSession.default
        s.delegate = self
        s.activate()
        beobachten()
        offeneNachholen()
    }

    /// Bei jeder Änderung des Stands den Plan neu schicken.
    private func beobachten() {
        guard let kern else { return }
        withObservationTracking {
            _ = kern.standLeser.stand
        } onChange: {
            Task { @MainActor [weak self] in
                self?.planSenden()
                self?.beobachten()
            }
        }
    }

    func planSenden(erzwingen: Bool = false) {
        guard let kern, WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        let plan = UhrAbgleich.plan(stand: kern.standLeser.stand) { kern.training.saetzeVorbelegen(uebung: $0).first }
        var vergleich = plan; vergleich.erzeugt = letzterPlan?.erzeugt ?? plan.erzeugt
        if !erzwingen, vergleich == letzterPlan { return }
        do {
            try s.updateApplicationContext(plan.kontext)
            letzterPlan = plan
        } catch {
            log.error("Plan an die Uhr fehlgeschlagen: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func annehmen(_ daten: Data) {
        guard let kern, let t = WatchTraining(daten: daten) else {
            log.error("Training von der Uhr nicht lesbar")
            return
        }
        do {
            let neu = try UhrAbgleich.anlegen(t, kern: kern)
            log.info("Training von der Uhr: \(neu.count) Übungen angelegt")
            planSenden(erzwingen: true)   // Vorbelegung fürs nächste Mal
        } catch {
            log.error("Training von der Uhr nicht angelegt: \(error.localizedDescription, privacy: .public)")
            var offen = UserDefaults.standard.array(forKey: Self.offenSchluessel) as? [Data] ?? []
            offen.append(daten)
            UserDefaults.standard.set(Array(offen.suffix(20)), forKey: Self.offenSchluessel)
        }
    }

    private func offeneNachholen() {
        let offen = UserDefaults.standard.array(forKey: Self.offenSchluessel) as? [Data] ?? []
        guard !offen.isEmpty else { return }
        UserDefaults.standard.removeObject(forKey: Self.offenSchluessel)
        offen.forEach(annehmen)
    }
}

extension UhrVerbindung: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        Task { @MainActor in self.planSenden(erzwingen: true) }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Uhr gewechselt: neu verbinden.
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.planSenden(erzwingen: true) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let daten = userInfo[UhrFormat.trainingSchluessel] as? Data else { return }
        Task { @MainActor in self.annehmen(daten) }
    }
}
