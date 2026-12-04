import Foundation
import HealthKit

/// Apple Health auf dem iPhone, nur lesen: Schritte, aktive Energie, Geh-/Laufstrecke, Schlaf (mit Phasen), Ruhepuls,
/// HRV (SDNN), Körpergewicht, Körperfett, Puls und Workouts (Spur A: andere Uhr über Health statt Band).
public final class HealthKitQuelle: GesundheitsQuelle, @unchecked Sendable {
    private let store = HKHealthStore()
    /// Schreiben nach Health, nur wenn der Nutzer es einschaltet (Spur C).
    public let schreiber: HealthSchreiber?

    public init() { schreiber = HealthKitSchreiber(store: store) }

    static var lesetypen: Set<HKObjectType> {
        [HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned), HKQuantityType(.distanceWalkingRunning),
         HKCategoryType(.sleepAnalysis), HKQuantityType(.restingHeartRate), HKQuantityType(.heartRateVariabilitySDNN),
         HKQuantityType(.bodyMass), HKQuantityType(.bodyFatPercentage), HKQuantityType(.heartRate),
         HKObjectType.workoutType()]
    }

    public var verfuegbar: Bool { HKHealthStore.isHealthDataAvailable() }

    public func schonGefragt() async -> Bool {
        guard verfuegbar else { return false }
        let status = try? await store.statusForAuthorizationRequest(toShare: [], read: Self.lesetypen)
        return status == .unnecessary
    }

    public func erlaubnisAnfragen() async throws {
        try await store.requestAuthorization(toShare: [], read: Self.lesetypen)
    }

    public func lese(von: Date, bis: Date, kalender: Calendar) async throws -> GesundheitsRohdaten {
        var r = GesundheitsRohdaten()
        let start = kalender.startOfDay(for: von)
        // Jeder Wert für sich: Fehlt eine Freigabe oder schlägt eine Abfrage fehl, bleiben die anderen erhalten.
        r.schritte = (try? await tageswerte(.stepCount, einheit: .count(), .cumulativeSum, start, bis, kalender)) ?? [:]
        r.aktiveKcal = (try? await tageswerte(.activeEnergyBurned, einheit: .kilocalorie(), .cumulativeSum, start, bis, kalender)) ?? [:]
        r.streckeMeter = (try? await tageswerte(.distanceWalkingRunning, einheit: .meter(), .cumulativeSum, start, bis, kalender)) ?? [:]
        r.ruhepuls = (try? await tageswerte(.restingHeartRate, einheit: .count().unitDivided(by: .minute()),
                                            .discreteAverage, start, bis, kalender)) ?? [:]
        r.hrvMs = (try? await tageswerte(.heartRateVariabilitySDNN, einheit: .secondUnit(with: .milli),
                                         .discreteAverage, start, bis, kalender)) ?? [:]
        r.gewichtKg = (try? await messwerte(.bodyMass, einheit: .gramUnit(with: .kilo), start, bis)) ?? []
        r.koerperfettAnteil = (try? await messwerte(.bodyFatPercentage, einheit: .percent(), start, bis)) ?? []
        // Schlaf ab dem Vorabend des ersten Tages (die Nacht gehört zum Aufwachtag).
        r.schlaf = (try? await schlaf(start.addingTimeInterval(-86_400), bis)) ?? []
        // Puls als Fünf-Minuten-Mittel, nur die letzten zwei Wochen (Nachtpuls, „Puls zuletzt“); Einzelproben fürs
        // Training holt `puls(von:bis:)` erst, wenn eine Seite sie braucht.
        let pulsVon = max(start.addingTimeInterval(-86_400), bis.addingTimeInterval(-Double(UhrRechnung.pulsTage) * 86_400))
        r.puls5Min = (try? await pulsFuenfMinuten(pulsVon, bis)) ?? []
        r.pulsZuletzt = try? await letztePulsProbe()
        r.workouts = (try? await workouts(start, bis)) ?? []
        return r
    }

    public func puls(von: Date, bis: Date) async throws -> [Messwert] {
        let filter = HKQuery.predicateForSamples(withStart: von, end: bis)
        let abfrage = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: filter)],
                                              sortDescriptors: [SortDescriptor(\.startDate)])
        let einheit = HKUnit.count().unitDivided(by: .minute())
        // Manche Uhren schreiben Mittel über eine Minute (Beginn ≠ Ende): dann zählt die Mitte.
        return try await abfrage.result(for: store).map { p in
            Messwert(zeit: p.startDate.addingTimeInterval(p.endDate.timeIntervalSince(p.startDate) / 2),
                     wert: p.quantity.doubleValue(for: einheit))
        }
    }

    /// F13: Gewicht und Körperfett, die eine andere App (z. B. die Renpho-App) nach Health geschrieben hat.
    public func fremdeWaagenwerte(von: Date, bis: Date) async throws -> FremdeWaagenwerte {
        func zeiten(_ id: HKQuantityTypeIdentifier) async throws -> [Date] {
            let filter = HKQuery.predicateForSamples(withStart: von, end: bis)
            let abfrage = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: filter)],
                                                  sortDescriptors: [SortDescriptor(\.startDate)])
            return try await abfrage.result(for: store)
                .filter { !$0.sourceRevision.source.bundleIdentifier.hasPrefix(UhrRechnung.scottyKennung) }
                .map(\.startDate)
        }
        // Jeder Wert für sich: Fehlt eine Freigabe, bleibt der andere erhalten.
        return FremdeWaagenwerte(gewicht: (try? await zeiten(.bodyMass)) ?? [],
                                 koerperfett: (try? await zeiten(.bodyFatPercentage)) ?? [])
    }

    private func pulsFuenfMinuten(_ von: Date, _ bis: Date) async throws -> [Messwert] {
        let typ = HKQuantityType(.heartRate)
        let filter = HKQuery.predicateForSamples(withStart: von, end: bis)
        let abfrage = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: typ, predicate: filter), options: .discreteAverage, anchorDate: von,
            intervalComponents: DateComponents(minute: 5))
        let sammlung = try await abfrage.result(for: store)
        let einheit = HKUnit.count().unitDivided(by: .minute())
        var aus: [Messwert] = []
        sammlung.enumerateStatistics(from: von, to: bis) { statistik, _ in
            if let m = statistik.averageQuantity() {
                aus.append(Messwert(zeit: statistik.startDate, wert: m.doubleValue(for: einheit)))
            }
        }
        return aus
    }

    private func letztePulsProbe() async throws -> Date? {
        let abfrage = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.heartRate))],
                                              sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        return try await abfrage.result(for: store).first?.endDate
    }

    private func workouts(_ von: Date, _ bis: Date) async throws -> [UhrTraining] {
        let filter = HKQuery.predicateForSamples(withStart: von, end: bis)
        let abfrage = HKSampleQueryDescriptor(predicates: [.workout(filter)], sortDescriptors: [SortDescriptor(\.startDate)])
        return try await abfrage.result(for: store).map { w in
            let kennung = w.sourceRevision.source.bundleIdentifier
            let energie = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            let strecke = [HKQuantityTypeIdentifier.distanceWalkingRunning, .distanceCycling, .distanceSwimming]
                .compactMap { w.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meter()) }.first
            return UhrTraining(von: w.startDate, bis: w.endDate, art: Self.artText(w.workoutActivityType),
                               quelle: kennung.hasPrefix("com.apple") ? "Apple Watch" : w.sourceRevision.source.name,
                               quelleKennung: kennung, kcal: energie, streckeMeter: strecke)
        }
    }

    /// Art des Workouts im Klartext, so wie man es im Studio sagt.
    static func artText(_ typ: HKWorkoutActivityType) -> String {
        switch typ {
        case .running: "Laufen"
        case .walking: "Gehen"
        case .hiking: "Wandern"
        case .cycling: "Radfahren"
        case .swimming: "Schwimmen"
        case .rowing: "Rudern"
        case .elliptical: "Crosstrainer"
        case .stairClimbing, .stairs, .stepTraining: "Treppensteigen"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Krafttraining"
        case .highIntensityIntervalTraining: "HIIT"
        case .coreTraining: "Rumpftraining"
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .flexibility, .cooldown: "Dehnen"
        case .dance, .socialDance, .cardioDance: "Tanzen"
        case .mixedCardio: "Ausdauer"
        case .soccer: "Fußball"
        case .tennis: "Tennis"
        case .boxing, .kickboxing: "Boxen"
        case .climbing: "Klettern"
        case .crossTraining: "Zirkeltraining"
        default: "Training"
        }
    }

    private func tageswerte(_ id: HKQuantityTypeIdentifier, einheit: HKUnit, _ art: HKStatisticsOptions,
                            _ von: Date, _ bis: Date, _ kalender: Calendar) async throws -> [String: Double] {
        let typ = HKQuantityType(id)
        let filter = HKQuery.predicateForSamples(withStart: von, end: bis)
        let abfrage = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: typ, predicate: filter), options: art, anchorDate: von,
            intervalComponents: DateComponents(day: 1))
        let sammlung = try await abfrage.result(for: store)
        var aus: [String: Double] = [:]
        sammlung.enumerateStatistics(from: von, to: bis) { statistik, _ in
            let menge = art == .cumulativeSum ? statistik.sumQuantity() : statistik.averageQuantity()
            if let menge {
                aus[VertragsZeit.tagText(statistik.startDate, zone: kalender.timeZone)] = menge.doubleValue(for: einheit)
            }
        }
        return aus
    }

    private func messwerte(_ id: HKQuantityTypeIdentifier, einheit: HKUnit, _ von: Date, _ bis: Date) async throws -> [Messwert] {
        let filter = HKQuery.predicateForSamples(withStart: von, end: bis)
        let abfrage = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: filter)],
                                              sortDescriptors: [SortDescriptor(\.startDate)])
        return try await abfrage.result(for: store).map { Messwert(zeit: $0.startDate, wert: $0.quantity.doubleValue(for: einheit)) }
    }

    private func schlaf(_ von: Date, _ bis: Date) async throws -> [SchlafProbe] {
        let filter = HKQuery.predicateForSamples(withStart: von, end: bis)
        let abfrage = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: filter)],
                                              sortDescriptors: [SortDescriptor(\.startDate)])
        return try await abfrage.result(for: store).compactMap { p in
            switch HKCategoryValueSleepAnalysis(rawValue: p.value) {
            case .asleepUnspecified: return SchlafProbe(von: p.startDate, bis: p.endDate, art: .schlaf)
            case .asleepCore: return SchlafProbe(von: p.startDate, bis: p.endDate, art: .schlaf, phase: .leicht)
            case .asleepDeep: return SchlafProbe(von: p.startDate, bis: p.endDate, art: .schlaf, phase: .tief)
            case .asleepREM: return SchlafProbe(von: p.startDate, bis: p.endDate, art: .schlaf, phase: .rem)
            case .inBed: return SchlafProbe(von: p.startDate, bis: p.endDate, art: .imBett)
            case .awake: return SchlafProbe(von: p.startDate, bis: p.endDate, art: .wach, phase: .wach)
            default: return nil
            }
        }
    }
}
