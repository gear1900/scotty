import SwiftUI

/// Prüfstand: eigene kleine Test-App für die Essens-Erkennung auf dem iPhone.
/// Nimmt eingepackte Fotos (mit Claudes Werten als Maßstab), lässt die Schritte der Kette einzeln oder ganz laufen,
/// zeigt live, was gelesen, gefragt und geantwortet wird, und schreibt jeden Lauf nach `Documents/Laeufe/`.
/// Rührt die Scotty-App und deren Daten nicht an.
@main
struct PruefstandApp: App {
    @State private var labor = Pruefstand()
    @State private var batterie = BatterieLauf()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                FallListe()
            }
            .environment(labor)
            .environment(batterie)
            // Vom Mac gestartet (`-batterie <name>`): Fragen-Reihe gleich laufen lassen.
            .task {
                batterie.autostart(faelle: labor.faelle)
                // Vom Mac gestartet (`-vergleich YES`): alle Fotos mit K6 und K7 rechnen.
                if UserDefaults.standard.bool(forKey: "vergleich") { await labor.allesVergleichen() }
                // Vom Mac gestartet (`-art YES`): Art und Supplement je Foto (F46, F47).
                if UserDefaults.standard.bool(forKey: "art") { await labor.artUndSupplement() }
            }
        }
    }
}
