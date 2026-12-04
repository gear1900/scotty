import SwiftUI
import WatchKit

/// Holt ein laufendes Workout zurück, wenn die App währenddessen beendet wurde.
final class ScottyWatchDelegate: NSObject, WKApplicationDelegate {
    func handleActiveWorkoutRecovery() {
        Task { @MainActor in await WorkoutSitzung.geteilt.wiederherstellen() }
    }
}

@main
struct ScottyWatchApp: App {
    @WKApplicationDelegateAdaptor(ScottyWatchDelegate.self) private var delegate
    @State private var ablauf = TrainingsAblauf(workout: WorkoutSitzung.geteilt, empfang: UhrEmpfang.shared)

    var body: some Scene {
        WindowGroup {
            WurzelAnsicht()
                .environment(ablauf)
                .task {
                    #if DEBUG
                    if let ziel = UserDefaults.standard.string(forKey: "uhrDemo") {
                        UhrEmpfang.shared.uebernehmen(Self.demoPlan, merken: false)
                        ablauf.demo(ziel)
                        return
                    }
                    #endif
                    UhrEmpfang.shared.starten()
                }
        }
    }

    #if DEBUG
    /// Beispielplan für die Bildschirmfotos (`-uhrDemo heute|satz|pause|ende`).
    static let demoPlan = UhrPlan(
        erzeugt: Date(), titel: "Oberkörper", hinweis: "Bankdrücken lief gut, heute 2,5 kg mehr.",
        uebungen: [
            UhrVorgabe(name: "Bankdrücken", saetze: 3, wiederholungen: 10, gewichtKg: 42.5, schrittKg: 2.5),
            UhrVorgabe(name: "Rudern am Kabel", saetze: 3, wiederholungen: 10, gewichtKg: 50, schrittKg: 5),
            UhrVorgabe(name: "Schulterdrücken", saetze: 3, wiederholungen: 12, gewichtKg: 14, schrittKg: 2),
            UhrVorgabe(name: "Latzug", saetze: 3, wiederholungen: 10, gewichtKg: 45, schrittKg: 5),
        ],
        gueltigBis: Date().addingTimeInterval(3600),
        katalog: ["Bankdrücken", "Beinpresse", "Latzug", "Rudern am Kabel", "Schulterdrücken"].map { UhrVorgabe(name: $0) })
    #endif
}
