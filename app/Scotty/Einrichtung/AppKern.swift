import Observation
import SwiftUI

/// Welcher Kern gerade angezeigt wird: der echte oder einer mit Beispieldaten („Erst mal umsehen“).
/// Der Beispiel-Kern hat eigene Ablage und eigene Einstellungen (`DemoModus`), echte Daten bleiben unberührt.
/// Widgets und Kurzbefehle arbeiten immer mit dem echten Kern (`ScottyKern.app`).
@MainActor
@Observable
final class AppKern {
    static let shared = AppKern()

    private(set) var aktiv: ScottyKern = ScottyKern.app
    var istDemo: Bool { aktiv !== ScottyKern.app }
    /// Nach dem Verlassen der Beispieldaten gleich die Einrichtung öffnen.
    var einrichtenNachDemo = false
    /// Gesetzt nach „Alle Daten löschen“: Die App zeigt nur noch die Abschlussseite.
    var geloescht: AlleDatenLoeschen.Bericht?

    func demoStarten() {
        let demo = ScottyKern(demoZiel: "heute", erinnerungen: ErinnerungsPlaner.shared)
        Navigation.shared.bildschirm = .uebersicht
        aktiv = demo
        Task { await demo.hochfahren() }
    }

    /// Beispieldaten verlassen; mit `einrichten` öffnet die Übersicht danach die Einrichtung.
    func demoBeenden(einrichten: Bool) {
        guard istDemo else { return }
        einrichtenNachDemo = einrichten
        Navigation.shared.bildschirm = .uebersicht
        aktiv = ScottyKern.app
    }
}

/// Streifen oben, solange Beispieldaten zu sehen sind.
struct DemoStreifen: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "eye")
            Text("Beispieldaten").font(.subheadline.weight(.semibold))
            Spacer(minLength: 8)
            Button("Jetzt einrichten") { AppKern.shared.demoBeenden(einrichten: true) }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            Button {
                AppKern.shared.demoBeenden(einrichten: false)
            } label: {
                Image(systemName: "xmark")
            }
            .accessibilityLabel("Beispieldaten schließen")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .padding(.horizontal, 12)
    }
}
