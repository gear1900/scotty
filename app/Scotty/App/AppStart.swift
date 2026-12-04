import UIKit

/// Was beim Start feststehen muss, bevor iOS eine Antwort auf eine Mitteilung zustellt (F16): Ein Knopf wie
/// „Genommen“ weckt Scotty im Hintergrund, ohne dass eine Seite aufgeht. Ohne Empfänger schon beim Start ginge er
/// verloren (Apple: den Empfänger vor dem Ende von `didFinishLaunching` setzen).
final class AppStart: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        ErinnerungsPlaner.shared.anzeigeEinrichten()
        return true
    }
}
