import Foundation

/// Was der Kern zum Planen der Mitteilungen braucht (B9): Erlaubnis fragen, die Erinnerungen des Tages planen, alles
/// entfernen und Erinnerungen auch bei offener App zeigen. Die Regeln stehen im Kern (`ErinnerungsLage`), das System
/// (UserNotifications) bedient die App mit `ErinnerungsPlaner`. Ohne Dienst (Tests) plant der Kern nichts.
@MainActor
public protocol Erinnerungsdienst: AnyObject {
    /// Fragt die Erlaubnis für Mitteilungen an (nur auf Tipp des Nutzers). `true` = erlaubt.
    func erlaubnisAnfragen() async -> Bool
    /// Entfernt alle Erinnerungen (Schalter in „Daten und KI“ aus).
    func alleEntfernen() async
    /// Plant die restlichen Erinnerungen des Tages neu, dazu für die nächsten Tage die Supplement-Erinnerungen
    /// (`voraus`) und den Abendbericht mit festem Text (`ErinnerungsPlan.gesamt`).
    /// Der Zustand (was schon gesendet ist) liegt in `zustandsDatei`.
    func planen(lage: ErinnerungsLage, voraus: [ErinnerungsSupplement], zustandsDatei: URL,
                abendbericht: @escaping @Sendable (ErinnerungsLage) async -> String, jetzt: Date) async
    /// Erinnerungen auch bei offener App zeigen (einmal beim Start).
    func anzeigeEinrichten()
}
