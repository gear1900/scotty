import Foundation
import Observation
import WatchConnectivity

/// WatchConnectivity auf der Uhr: nimmt den Plan vom iPhone an (applicationContext, wird gemerkt) und schickt
/// fertige Trainings per transferUserInfo (WatchConnectivity stellt sie zu, sobald das iPhone erreichbar ist).
@MainActor
@Observable
final class UhrEmpfang: NSObject {
    static let shared = UhrEmpfang()

    /// Zuletzt empfangener Plan (überlebt einen Neustart der Uhr-App).
    private(set) var plan: UhrPlan?
    /// Trainings, die noch nicht beim iPhone angekommen sind.
    private(set) var unterwegs = 0

    private static let planSchluessel = "scotty.uhr.letzterPlan"
    private static let zusendenSchluessel = "scotty.uhr.zusenden"

    override init() {
        super.init()
        if let daten = UserDefaults.standard.data(forKey: Self.planSchluessel),
           let p = UhrPlan(kontext: [UhrFormat.planSchluessel: daten]) {
            plan = p
        }
    }

    func starten() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Plan setzen (vom iPhone oder für die Bildschirmfotos).
    func uebernehmen(_ p: UhrPlan, merken: Bool = true) {
        plan = p
        if merken, let daten = p.kontext[UhrFormat.planSchluessel] as? Data {
            UserDefaults.standard.set(daten, forKey: Self.planSchluessel)
        }
    }

    /// Trainings merken (bis das iPhone den Empfang bestätigt hat) und senden. Überlebt Absturz und Neustart.
    func senden(_ t: WatchTraining) {
        var offen = Self.offene()
        if let daten = try? UhrFormat.encoder().encode(t) { offen[t.workoutId] = daten }
        UserDefaults.standard.set(offen, forKey: Self.zusendenSchluessel)
        starten()
        abgleichen()
    }

    /// Alles Offene (neu) senden, was nicht schon in der WatchConnectivity-Warteschlange liegt.
    private func abgleichen() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let inWarteschlange = Set(WCSession.default.outstandingUserInfoTransfers.compactMap {
            WatchTraining(userInfo: $0.userInfo)?.workoutId
        })
        for (id, daten) in Self.offene() where !inWarteschlange.contains(id) {
            WCSession.default.transferUserInfo([UhrFormat.trainingSchluessel: daten])
        }
        zaehlen()
    }

    private func bestaetigt(_ id: String) {
        var offen = Self.offene()
        offen[id] = nil
        UserDefaults.standard.set(offen, forKey: Self.zusendenSchluessel)
        zaehlen()
    }

    private static func offene() -> [String: Data] {
        UserDefaults.standard.dictionary(forKey: zusendenSchluessel) as? [String: Data] ?? [:]
    }

    private func zaehlen() {
        guard WCSession.isSupported() else { return }
        unterwegs = Self.offene().count
    }
}

extension UhrEmpfang: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        let daten = session.receivedApplicationContext[UhrFormat.planSchluessel] as? Data
        Task { @MainActor in
            if let daten, let p = UhrPlan(kontext: [UhrFormat.planSchluessel: daten]) { self.uebernehmen(p) }
            if activationState == .activated { self.abgleichen() } else { self.zaehlen() }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let daten = applicationContext[UhrFormat.planSchluessel] as? Data else { return }
        Task { @MainActor in
            if let p = UhrPlan(kontext: [UhrFormat.planSchluessel: daten]) { self.uebernehmen(p) }
        }
    }

    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer,
                             error: (any Error)?) {
        // Nur bei Erfolg aus dem Merkzettel streichen; sonst bleibt es offen und geht bei der nächsten Aktivierung
        // erneut raus (das iPhone legt jedes Training nur einmal an).
        let id = error == nil ? WatchTraining(userInfo: userInfoTransfer.userInfo)?.workoutId : nil
        Task { @MainActor in
            if let id { self.bestaetigt(id) } else { self.zaehlen() }
        }
    }
}
