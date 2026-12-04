import AppIntents

/// Intent für die Kamerataste (Camera Control), das Control in Kontrollzentrum/Sperrbildschirm und die
/// Aktionstaste. Erfüllt `CameraCaptureIntent`: Damit erscheint Scotty unter Einstellungen › Kamera ›
/// Kamerasteuerung als startbare App. Ist das iPhone gesperrt, startet iOS die Sperrbildschirm-Kamera
/// (`ScottySperrkamera`), sonst Scotty selbst – dort öffnet `perform()` die Schnellkamera.
///
/// Apple verlangt dieselbe Datei in App, Control-Erweiterung und Sperrbildschirm-Erweiterung
/// („Include the CameraCaptureIntent in your app target, control widget extension target, and camera
/// capture extension target“). Nur die App kennt `Navigation` (Bedingung `SCOTTY_APP`).
struct KameraTasteIntent: CameraCaptureIntent {
    static let title: LocalizedStringResource = "Scotty-Kamera"
    static let description = IntentDescription("Öffnet die Schnellkamera von Scotty, auch aus dem Sperrbildschirm.")

    @MainActor
    func perform() async throws -> some IntentResult {
        #if SCOTTY_APP
        Navigation.shared.anfordern(.kamera)
        #endif
        return .result()
    }
}
