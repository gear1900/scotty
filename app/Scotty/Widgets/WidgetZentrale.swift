import ActivityKit
import OSLog
import UIKit
import WidgetKit

/// Hält Sperrbildschirm und Widgets aktuell: Trainings-Karte starten, ändern, beenden, Widget-Werte schreiben und Knöpfe
/// ausführen. Darf beliebig oft laufen, geschrieben wird nur bei Änderungen.
@MainActor
final class WidgetZentrale {
    static let shared = WidgetZentrale()

    private let log = Logger(subsystem: "de.jopfattheicher.scotty", category: "Widgets")
    private var letzterStand: WidgetStand?
    private var letzteKarte: TrainingsKarteAttribute.ContentState?
    private var kartenUebung: String?
    private var geschafft = 0
    private var pauseSeit: Date?
    /// „Nächste Übung“ auf dem Sperrbildschirm: seitdem wartet die Karte auf die nächste Übung.
    private var zwischenSeit: Date?
    private var hochfahren: Task<Void, Never>?

    /// Startet den Kern genau einmal, auch wenn ein Knopf die App im Hintergrund weckt.
    func kernStarten(_ kern: ScottyKern) async {
        if hochfahren == nil { hochfahren = Task { await kern.hochfahren() } }
        await hochfahren?.value
    }

    func ausfuehren(_ a: WidgetAktion) async {
        let kern = ScottyKern.app
        await kernStarten(kern)
        if a == .naechsteUebung, kern.training.offeneUebung() != nil { zwischenSeit = Zeitgeber.jetzt }
        do { try kern.widgetAktion(a) } catch { log.error("Knopf fehlgeschlagen: \(error.localizedDescription, privacy: .public)") }
        await abgleichen(kern)
    }

    func abgleichen(_ kern: ScottyKern) async {
        for v in WidgetAblage.vorgemerkteHolen() {
            do { try kern.widgetAktion(v.aktion, jetzt: v.zeit) }
            catch { log.error("Vorgemerkter Knopf fehlgeschlagen: \(error.localizedDescription, privacy: .public)") }
        }
        let stand = kern.widgetStand()
        if stand != letzterStand {
            letzterStand = stand
            WidgetAblage.schreiben(stand)
            WidgetCenter.shared.reloadAllTimelines()
        }
        await karteAbgleichen(kern)
    }

    private func karteAbgleichen(_ kern: ScottyKern) async {
        guard let o = kern.training.offeneUebung() else {
            kartenUebung = nil
            geschafft = 0
            // Nach „Nächste Übung“ bleibt die Karte stehen, bis die nächste Übung beginnt (oder die Wartezeit um ist).
            if let seit = zwischenSeit, let a = Activity<TrainingsKarteAttribute>.activities.first,
               let zustand = ScottyKern.zwischenKarte(seit: seit, pauseSeit: pauseSeit).map({ TrainingsKarteAttribute.ContentState($0) }) {
                guard zustand != letzteKarte else { return }
                letzteKarte = zustand
                await a.update(ActivityContent(state: zustand, staleDate: seit.addingTimeInterval(ScottyKern.zwischenDauer)))
                return
            }
            letzteKarte = nil
            pauseSeit = nil
            zwischenSeit = nil
            for a in Activity<TrainingsKarteAttribute>.activities { await a.end(nil, dismissalPolicy: .immediate) }
            return
        }
        zwischenSeit = nil
        // Pausenuhr: läuft ab dem letzten geschafften Satz dieser Übung.
        let zahl = o.bestaetigteSaetze.count + (o.andere?.bestaetigt ?? 0)
        if kartenUebung != o.traegerId {
            kartenUebung = o.traegerId
            geschafft = zahl
            pauseSeit = nil
        } else if zahl > geschafft {
            pauseSeit = Zeitgeber.jetzt
            geschafft = zahl
        } else if zahl < geschafft {
            geschafft = zahl
        }
        let zustand = TrainingsKarteAttribute.ContentState(kern.trainingsKarte(o, pauseSeit: pauseSeit))
        let inhalt = ActivityContent(state: zustand, staleDate: o.geaendert.addingTimeInterval(OffeneUebung.ablauf))
        if let a = Activity<TrainingsKarteAttribute>.activities.first {
            guard zustand != letzteKarte else { return }
            letzteKarte = zustand
            await a.update(inhalt)
        } else if UIApplication.shared.applicationState == .active, ActivityAuthorizationInfo().areActivitiesEnabled {
            // iOS erlaubt den Start nur, solange Scotty im Vordergrund ist.
            do {
                _ = try Activity.request(attributes: TrainingsKarteAttribute(), content: inhalt)
                letzteKarte = zustand
            } catch {
                log.error("Karte nicht gestartet: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

extension ScottyKern {
    /// Die eine Instanz der App, auch für Knöpfe auf dem Sperrbildschirm.
    static let app = ScottyKern(erinnerungen: ErinnerungsPlaner.shared)
}

extension TrainingsKarteAttribute.ContentState {
    /// Zustand der Live-Aktivität aus den Werten des Kerns (`TrainingsKarte`).
    init(_ k: TrainingsKarte) {
        self.init(uebung: k.uebung, satz: k.satz, saetze: k.saetze, gewichtKg: k.gewichtKg, wiederholungen: k.wiederholungen,
                  mitGewicht: k.mitGewicht, unterstuetzt: k.unterstuetzt, andere: k.andere, verbund: k.verbund,
                  pauseSeit: k.pauseSeit, ausdauer: k.ausdauer, zwischen: k.zwischen)
    }
}
