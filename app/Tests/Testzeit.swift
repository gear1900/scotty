import Foundation
@testable import Scotty

/// Feste Zeitpunkte für Tests (Bauregel 3 in `CLAUDE.md`): nie `Date()`, immer Europe/Berlin.
/// Die Testaktion des Schemas setzt `TZ=Europe/Berlin`, damit auch Code mit `Calendar.current` in Berlin rechnet.
/// Was der Kern intern als „jetzt“ nimmt, kommt aus `Zeitgeber.jetzt`. Diese Uhr beginnt im Testlauf fest am 30.11.2026
/// um 14:30 (`SCOTTY_JETZT` im Schema); `werkzeuge/pruefen.sh --mitternacht` lässt alle Tests zusätzlich mit 23:59 und
/// 00:01 laufen. Abläufe durch den Kern, die intern die Uhr lesen, nehmen deshalb `Zeitgeber.jetzt`, reine Rechnungen
/// `Testzeit.jetzt`.
enum Testzeit {
    static let zone = TimeZone(identifier: "Europe/Berlin")!

    static var kalender: Calendar {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = zone
        k.locale = Locale(identifier: "de_DE")
        return k
    }

    /// Zeitpunkt in Berlin: „2026-11-30 14:30“ oder „2026-11-30 14:30:15“.
    static func um(_ text: String) -> Date {
        guard let d = Zeitgeber.zeitpunkt(text, zone: zone) else { fatalError("Testzeit unlesbar: \(text)") }
        return d
    }

    /// Standard-„jetzt“ der Tests: Montag, 30. November 2026, 14:30 in Berlin.
    static let jetzt = um("2026-11-30 14:30")
}
