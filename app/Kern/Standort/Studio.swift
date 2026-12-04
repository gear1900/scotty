import CoreLocation
import Foundation
import Observation

/// Gemerkter Studio-Standort. Bleibt auf dem Gerät (UserDefaults), wird nie in `Eingang/` geschrieben.
public struct StudioPunkt: Codable, Sendable, Hashable {
    public var breite: Double
    public var laenge: Double
    public var gemerktAm: Date

    public init(breite: Double, laenge: Double, gemerktAm: Date = Zeitgeber.jetzt) {
        self.breite = breite
        self.laenge = laenge
        self.gemerktAm = gemerktAm
    }
}

public enum StudioRegel {
    /// „Im Studio“ = Abstand kleiner als 150 m.
    public static let radiusMeter = 150.0

    /// Reine Entscheidung: `nil`, wenn Studio oder aktueller Ort unbekannt.
    public static func imStudio(aktuell: (breite: Double, laenge: Double)?, studio: StudioPunkt?,
                                radius: Double = radiusMeter) -> Bool? {
        guard let aktuell, let studio else { return nil }
        return abstandMeter(aktuell.breite, aktuell.laenge, studio.breite, studio.laenge) < radius
    }

    /// Großkreis-Abstand (Haversine), Meter.
    public static func abstandMeter(_ b1: Double, _ l1: Double, _ b2: Double, _ l2: Double) -> Double {
        let r = 6_371_000.0
        let p1 = b1 * .pi / 180, p2 = b2 * .pi / 180
        let dp = (b2 - b1) * .pi / 180, dl = (l2 - l1) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * atan2(a.squareRoot(), (1 - a).squareRoot())
    }
}

/// Standort nur „beim Verwenden“. Ohne Erlaubnis ist `im_studio` immer `nil`.
@MainActor
@Observable
public final class StudioOrtung: NSObject, CLLocationManagerDelegate {
    public enum Berechtigung: Sendable, Equatable {
        case nichtGefragt, erlaubt, abgelehnt
    }

    public enum Fehler: Error, LocalizedError {
        case keineErlaubnis, keinOrt

        public var errorDescription: String? {
            switch self {
            case .keineErlaubnis: "Scotty darf den Standort nicht verwenden. Du kannst das in den Einstellungen ändern."
            case .keinOrt: "Der Standort konnte gerade nicht bestimmt werden. Versuch es draußen noch einmal."
            }
        }
    }

    public private(set) var berechtigung: Berechtigung = .nichtGefragt
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var warteAufErlaubnis: [CheckedContinuation<Void, Never>] = []

    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        berechtigung = Self.umrechnen(manager.authorizationStatus)
    }

    /// Fragt (einmalig) nach der Erlaubnis „Beim Verwenden der App“ und wartet auf die Antwort.
    public func erlaubnisAnfragen() async {
        guard manager.authorizationStatus == .notDetermined else {
            berechtigung = Self.umrechnen(manager.authorizationStatus)
            return
        }
        await withCheckedContinuation { fortsetzung in
            warteAufErlaubnis.append(fortsetzung)
            manager.requestWhenInUseAuthorization()
        }
    }

    /// Aktueller Ort (eine Messung, höchstens `zeitlimit` Sekunden). `nil` ohne Erlaubnis oder ohne Messung.
    public func aktuellerOrt(zeitlimit: Double = 4) async -> CLLocation? {
        guard berechtigung == .erlaubt else { return nil }
        if let letzte = manager.location, -letzte.timestamp.timeIntervalSinceNow < 60, letzte.horizontalAccuracy <= 100 {
            return letzte
        }
        return await withTaskGroup(of: CLLocation?.self) { gruppe in
            gruppe.addTask {
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if let ort = update.location, ort.horizontalAccuracy >= 0, ort.horizontalAccuracy <= 100 {
                            return ort
                        }
                        if Task.isCancelled { return nil }
                    }
                } catch {}
                return nil
            }
            gruppe.addTask {
                try? await Task.sleep(for: .seconds(zeitlimit))
                return nil
            }
            let erstes = await gruppe.next() ?? nil
            gruppe.cancelAll()
            return erstes
        }
    }

    /// „Hier ist mein Studio“: fragt bei Bedarf nach Erlaubnis, misst und speichert den Punkt in `einstellungen`.
    @discardableResult
    public func merkeStudio(in einstellungen: Einstellungen) async throws -> StudioPunkt {
        await erlaubnisAnfragen()
        guard berechtigung == .erlaubt else { throw Fehler.keineErlaubnis }
        guard let ort = await aktuellerOrt(zeitlimit: 10) else { throw Fehler.keinOrt }
        let punkt = StudioPunkt(breite: ort.coordinate.latitude, laenge: ort.coordinate.longitude)
        einstellungen.studio = punkt
        return punkt
    }

    /// `im_studio` für eine Aufnahme: `nil` ohne Studio, ohne Erlaubnis oder ohne Messung. Fragt NICHT nach Erlaubnis.
    public func imStudio(einstellungen: Einstellungen, zeitlimit: Double = 3) async -> Bool? {
        guard let studio = einstellungen.studio, berechtigung == .erlaubt else { return nil }
        guard let ort = await aktuellerOrt(zeitlimit: zeitlimit) else { return nil }
        return StudioRegel.imStudio(aktuell: (ort.coordinate.latitude, ort.coordinate.longitude), studio: studio)
    }

    // MARK: CLLocationManagerDelegate

    public nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.berechtigung = Self.umrechnen(status)
            guard status != .notDetermined else { return }
            let wartende = self.warteAufErlaubnis
            self.warteAufErlaubnis = []
            wartende.forEach { $0.resume() }
        }
    }

    private static func umrechnen(_ s: CLAuthorizationStatus) -> Berechtigung {
        switch s {
        case .authorizedAlways, .authorizedWhenInUse: .erlaubt
        case .denied, .restricted: .abgelehnt
        case .notDetermined: .nichtGefragt
        @unknown default: .abgelehnt
        }
    }
}
