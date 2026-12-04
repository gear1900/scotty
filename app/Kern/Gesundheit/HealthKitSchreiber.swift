import Foundation
import HealthKit

/// Schreibt nach Apple Health: Essen als `HKCorrelation` vom Typ `.food` (Energie, Eiweiß, Kohlenhydrate, Fett, Koffein,
/// Wasser), Gewicht und Körperfett. Jede Probe trägt `HKMetadataKeySyncIdentifier` und `HKMetadataKeySyncVersion`;
/// Ändern = alte Fassung löschen, neue schreiben; gelöscht wird nur, was diese App selbst geschrieben hat
/// (HealthKit erlaubt nichts anderes).
public final class HealthKitSchreiber: HealthSchreiber, @unchecked Sendable {
    private let store: HKHealthStore

    public init(store: HKHealthStore) { self.store = store }

    static let essenTypen: [HKQuantityTypeIdentifier] = [
        .dietaryEnergyConsumed, .dietaryProtein, .dietaryCarbohydrates, .dietaryFatTotal, .dietaryCaffeine, .dietaryWater]

    static var schreibtypen: Set<HKSampleType> {
        var t: Set<HKSampleType> = Set(essenTypen.map { HKQuantityType($0) })
        t.insert(HKQuantityType(.bodyMass))
        t.insert(HKQuantityType(.bodyFatPercentage))
        // Kein `HKCorrelationType(.food)`: Für Korrelationen darf man keine Freigabe anfragen (HealthKit bricht mit einer
        // Ausnahme ab, 30.11. am 16 Pro); das Speichern einer Mahlzeit braucht nur die Freigabe der Werte darin.
        t.insert(HKQuantityType(.stepCount))
        return t
    }

    public var verfuegbar: Bool { HKHealthStore.isHealthDataAvailable() }

    public func schreibErlaubnisAnfragen() async throws -> Bool {
        guard verfuegbar else { return false }
        try await store.requestAuthorization(toShare: Self.schreibtypen, read: [])
        // Beim Schreiben verrät HealthKit die Antwort (anders als beim Lesen).
        return store.authorizationStatus(for: HKQuantityType(.dietaryEnergyConsumed)) == .sharingAuthorized
            && store.authorizationStatus(for: HKQuantityType(.bodyMass)) == .sharingAuthorized
    }

    public func schreibe(_ p: HealthProbe) async throws {
        // Ersetzen: erst die alte Fassung weg (so bleibt keine verwaiste Probe, wenn z. B. das Koffein entfällt).
        if p.ersetzt { try await loesche(kennung: p.kennung) }
        let meta: [String: Any] = [HKMetadataKeySyncIdentifier: p.kennung, HKMetadataKeySyncVersion: p.version]
        func probe(_ id: HKQuantityTypeIdentifier, _ wert: Double, _ einheit: HKUnit,
                   teil: String? = nil) -> HKQuantitySample {
            // Teilproben einer Mahlzeit bekommen eigene Kennungen (Endung), die Korrelation die Hauptkennung.
            let m = teil.map { [HKMetadataKeySyncIdentifier: p.kennung + $0, HKMetadataKeySyncVersion: p.version] as [String: Any] } ?? meta
            return HKQuantitySample(type: HKQuantityType(id), quantity: HKQuantity(unit: einheit, doubleValue: wert),
                                    start: p.zeit, end: p.zeit, metadata: m)
        }
        switch p.inhalt {
        case .gewicht(let kg):
            try await store.save(probe(.bodyMass, kg, .gramUnit(with: .kilo)))
        case .koerperfett(let anteil):
            try await store.save(probe(.bodyFatPercentage, anteil, .percent()))
        case .schritte(let anzahl, let sekunden):
            // Wer den Schalter vor den Schritten eingeschaltet hat, wird beim ersten Mal noch einmal gefragt.
            let typ = HKQuantityType(.stepCount)
            if store.authorizationStatus(for: typ) == .notDetermined {
                try await store.requestAuthorization(toShare: [typ], read: [])
            }
            let band = HKDevice(name: "Polar Loop", manufacturer: "Polar", model: "Loop", hardwareVersion: nil,
                                firmwareVersion: nil, softwareVersion: nil, localIdentifier: nil, udiDeviceIdentifier: nil)
            let s = HKQuantitySample(type: typ, quantity: HKQuantity(unit: .count(), doubleValue: Double(anzahl)),
                                     start: p.zeit, end: p.zeit.addingTimeInterval(TimeInterval(sekunden)),
                                     device: band, metadata: meta)
            try await store.save(s)
        case .mahlzeit(let m):
            var proben: [HKQuantitySample] = []
            if let v = m.kcal { proben.append(probe(.dietaryEnergyConsumed, v, .kilocalorie(), teil: ".kcal")) }
            if let v = m.eiweissG { proben.append(probe(.dietaryProtein, v, .gram(), teil: ".eiweiss")) }
            if let v = m.kohlenhydrateG { proben.append(probe(.dietaryCarbohydrates, v, .gram(), teil: ".kh")) }
            if let v = m.fettG { proben.append(probe(.dietaryFatTotal, v, .gram(), teil: ".fett")) }
            if let v = m.koffeinMg { proben.append(probe(.dietaryCaffeine, v, .gramUnit(with: .milli), teil: ".koffein")) }
            if let v = m.wasserMl { proben.append(probe(.dietaryWater, v, .literUnit(with: .milli), teil: ".wasser")) }
            guard !proben.isEmpty else { return }
            let essen = HKCorrelation(type: HKCorrelationType(.food), start: p.zeit, end: p.zeit,
                                      objects: Set(proben), metadata: meta)
            try await store.save(essen)
        }
    }

    static let teilEndungen = [".kcal", ".eiweiss", ".kh", ".fett", ".koffein", ".wasser"]

    public func loesche(kennung: String) async throws {
        let filter = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier,
                                                 allowedValues: [kennung] + Self.teilEndungen.map { kennung + $0 })
        // Mahlzeit: die Korrelation selbst heraussuchen und als Objekt löschen (wie Apples Beispiel „Fit“); nach dem
        // Korrelationstyp zu fragen oder nach ihm zu löschen, lässt HealthKit nicht zu.
        let essen = HKSampleQueryDescriptor(
            predicates: [.sample(type: HKCorrelationType(.food),
                                 predicate: HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier,
                                                                        allowedValues: [kennung]))],
            sortDescriptors: [])
        if let gefunden = try? await essen.result(for: store), !gefunden.isEmpty {
            try await store.delete(gefunden)
        }
        var typen: [HKSampleType] = Self.essenTypen.map { HKQuantityType($0) }
        typen += [HKQuantityType(.bodyMass), HKQuantityType(.bodyFatPercentage), HKQuantityType(.stepCount)]
        for t in typen { _ = try await store.deleteObjects(of: t, predicate: filter) }
    }
}
