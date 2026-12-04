import Foundation
import HealthKit
import Observation
import os

/// Echtes Workout auf der Uhr (Krafttraining): HKWorkoutSession mit HKLiveWorkoutBuilder, live Puls und aktive kcal.
/// Am Ende speichert der Builder das Workout in Apple Health (zählt für die Ringe).
@MainActor
@Observable
final class WorkoutSitzung: NSObject {
    private(set) var puls: Double?
    private(set) var kcal: Double?
    private(set) var pulsMittel: Double?
    private(set) var laeuft = false

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var endeWarten: CheckedContinuation<Void, Never>?
    private let log = Logger(subsystem: "de.jopfattheicher.scotty.watchkitapp", category: "Workout")

    /// Eine Sitzung für die ganze App (auch der Wiederherstellungs-Einstieg in `ScottyWatchApp` kommt hier heran).
    static let geteilt = WorkoutSitzung()

    static var verfuegbar: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Freigabe: Workouts (und die dabei gemessene aktive Energie) schreiben, Puls und aktive Energie lesen.
    func freigabeAnfragen() async {
        guard Self.verfuegbar else { return }
        let schreiben: Set<HKSampleType> = [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)]
        let lesen: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned),
                                        HKObjectType.workoutType()]
        do { try await store.requestAuthorization(toShare: schreiben, read: lesen) }
        catch { log.error("Health-Freigabe: \(error.localizedDescription, privacy: .public)") }
    }

    /// Startet das Workout. Ohne Health (oder ohne Freigabe) läuft das Training trotzdem, nur ohne Workout.
    func starten(beginn: Date, kennung: String) async {
        guard Self.verfuegbar else { return }
        // Verwaiste alte Sitzung beenden statt blockieren (ohne sie als Workout zu speichern).
        if let alt = session {
            alt.end()
            builder?.discardWorkout()
            session = nil; builder = nil; laeuft = false
        }
        await freigabeAnfragen()
        let konfig = HKWorkoutConfiguration()
        konfig.activityType = .traditionalStrengthTraining
        konfig.locationType = .indoor
        do {
            let s = try HKWorkoutSession(healthStore: store, configuration: konfig)
            let b = s.associatedWorkoutBuilder()
            b.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: konfig)
            s.delegate = self
            b.delegate = self
            session = s; builder = b
            s.startActivity(with: beginn)
            try await b.beginCollection(at: beginn)
            // Kennung fürs iPhone: Health-Workouts mit dieser Kennung kennt Scotty schon.
            try? await b.addMetadata([HKMetadataKeyExternalUUID: kennung])
            laeuft = true
        } catch {
            log.error("Workout nicht gestartet: \(error.localizedDescription, privacy: .public)")
            session?.end()
            session = nil; builder = nil
        }
    }

    /// Nach einem Absturz oder Neustart während des Workouts: laufende Sitzung zurückholen und wieder anhängen.
    func wiederherstellen() async {
        guard Self.verfuegbar, session == nil else { return }
        do {
            guard let s = try await store.recoverActiveWorkoutSession() else { return }
            let b = s.associatedWorkoutBuilder()
            s.delegate = self
            b.delegate = self
            session = s; builder = b
            laeuft = true
        } catch {
            log.error("Workout nicht wiederhergestellt: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Beendet das Workout und speichert es in Apple Health. `true`, wenn es gespeichert wurde.
    func beenden(ende: Date) async -> Bool {
        guard let s = session, let b = builder else { return false }
        if s.state != .ended {
            await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
                endeWarten = k
                s.end()
            }
        }
        defer { session = nil; builder = nil; laeuft = false }
        do {
            try await b.endCollection(at: ende)
            return try await b.finishWorkout() != nil
        } catch {
            log.error("Workout nicht gespeichert: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private func zustand(_ neu: HKWorkoutSessionState) {
        if neu == .ended || neu == .stopped, let k = endeWarten {
            endeWarten = nil
            k.resume()
        }
    }

    private func werte(puls: Double?, mittel: Double?, kcal: Double?) {
        if let puls { self.puls = puls }
        if let mittel { pulsMittel = mittel }
        if let kcal { self.kcal = kcal }
    }
}

extension WorkoutSitzung: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in self.zustand(toState) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        Task { @MainActor in self.zustand(.ended) }
    }
}

extension WorkoutSitzung: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let proMinute = HKUnit.count().unitDivided(by: .minute())
        let pulsStat = workoutBuilder.statistics(for: HKQuantityType(.heartRate))
        let puls = pulsStat?.mostRecentQuantity()?.doubleValue(for: proMinute)
        let mittel = pulsStat?.averageQuantity()?.doubleValue(for: proMinute)
        let kcal = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?
            .doubleValue(for: .kilocalorie())
        Task { @MainActor in self.werte(puls: puls, mittel: mittel, kcal: kcal) }
    }
}
