import Foundation
import Observation

/// Liest `Stand/stand.json` und meldet Änderungen an die Oberfläche (über `@Observable`).
///
/// `neuLaden()` beim Aktivwerden der App, nach jedem eigenen Rechnen und alle 30 s, solange `starten()` läuft.
/// Ändert sich der Inhalt nicht, wird `stand` nicht neu gesetzt (keine unnötigen Neuzeichnungen).
@MainActor
@Observable
public final class StandLeser {
    public enum Zustand: Equatable, Sendable {
        /// Noch nie gelesen.
        case unbekannt
        /// Datei fehlt → „Noch keine Auswertung“.
        case keineDatei
        /// `stand` ist gültig.
        case bereit
        /// Datei vorhanden, aber nicht lesbar.
        case fehler(String)
    }

    public private(set) var stand: Stand?
    public private(set) var zustand: Zustand = .unbekannt
    /// Zeitpunkt, an dem die App den Stand zuletzt erfolgreich gelesen hat.
    public private(set) var gelesenUm: Date?

    @ObservationIgnored public let ort: Ablageort
    @ObservationIgnored private var takt: Task<Void, Never>?
    @ObservationIgnored private var zuletztGelesen: Data?
    @ObservationIgnored private var liest = false

    /// Wird nach jedem neu gelesenen (geänderten) Stand aufgerufen, z. B. zum Lernen der Übungsnamen.
    @ObservationIgnored public var beiNeuemStand: (@MainActor (Stand) -> Void)?

    public init(ort: Ablageort) {
        self.ort = ort
    }

    /// Startet Beobachtung und Takt; liest sofort.
    public func starten() {
        stoppen()
        takt = Task { [weak self] in
            while !Task.isCancelled {
                await self?.neuLaden()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    public func stoppen() {
        takt?.cancel()
        takt = nil
    }

    /// Liest die Datei jetzt (im Hintergrund, koordiniert).
    public func neuLaden() async {
        guard !liest else { return }
        liest = true
        defer { liest = false }
        let url = ort.standDatei
        let ergebnis = await Task.detached(priority: .utility) { StandLeser.ladeDatei(url) }.value
        uebernehme(ergebnis)
    }

    // MARK: Reine Teile (testbar)

    public enum Ladeergebnis: Sendable {
        case fehlt
        case daten(Data)
        case fehler(String)
    }

    /// Prüft und liest die Datei (koordiniert).
    public nonisolated static func ladeDatei(_ url: URL) -> Ladeergebnis {
        guard FileManager.default.fileExists(atPath: url.path) else { return .fehlt }
        do {
            return .daten(try Dateien.koordiniertLesen(url))
        } catch {
            return .fehler(error.localizedDescription)
        }
    }

    /// Dekodiert `stand.json`.
    public nonisolated static func dekodiere(_ daten: Data) throws -> Stand {
        try JSONFormat.dekodierer(.vertrag).decode(Stand.self, from: daten)
    }

    // MARK: Intern

    private func uebernehme(_ ergebnis: Ladeergebnis) {
        switch ergebnis {
        case .fehlt:
            if stand == nil { zustand = .keineDatei }
        case .fehler(let text):
            if stand == nil { zustand = .fehler(text) }
        case .daten(let daten):
            if daten == zuletztGelesen, stand != nil {
                gelesenUm = Zeitgeber.jetzt
                return
            }
            do {
                let neu = try StandLeser.dekodiere(daten)
                zuletztGelesen = daten
                stand = neu
                zustand = .bereit
                gelesenUm = Zeitgeber.jetzt
                beiNeuemStand?(neu)
            } catch {
                if stand == nil { zustand = .fehler("Die Auswertung ist nicht lesbar.") }
            }
        }
    }
}
