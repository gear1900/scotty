import UIKit

/// Bittet iOS um etwas Zeit, damit eine laufende Arbeit (Foto speichern) fertig wird, auch wenn der Nutzer die App
/// direkt nach dem Auslösen verlässt. Läuft die Zeit ab, wird die Bitte sauber beendet; die Rohaufnahme liegt
/// dann schon auf der Platte und wird beim nächsten Start nachgeholt.
@MainActor
enum Hintergrundzeit {
    private final class Kennung: @unchecked Sendable {
        var wert: UIBackgroundTaskIdentifier = .invalid
    }

    static func sichern<T>(_ name: String, _ arbeit: () async throws -> T) async rethrows -> T {
        let kennung = Kennung()
        kennung.wert = UIApplication.shared.beginBackgroundTask(withName: name) {
            UIApplication.shared.endBackgroundTask(kennung.wert)
            kennung.wert = .invalid
        }
        defer {
            if kennung.wert != .invalid {
                UIApplication.shared.endBackgroundTask(kennung.wert)
                kennung.wert = .invalid
            }
        }
        return try await arbeit()
    }
}
