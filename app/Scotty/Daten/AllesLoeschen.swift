import ActivityKit
import AlarmKit
import SwiftUI
import UserNotifications
import WidgetKit

/// Was die Oberfläche bei „Alle Daten löschen“ selbst abräumt: Mitteilungen, Systemwecker, Live-Aktivitäten,
/// Widgets. Die Logik (Dateien, Einstellungen, Schlüssel, Tresor) steht in `AlleDatenLoeschen` (Kern).
enum SystemAufraeumen {
    @MainActor
    static func ausfuehren() async {
        let mitteilungen = UNUserNotificationCenter.current()
        mitteilungen.removeAllPendingNotificationRequests()
        mitteilungen.removeAllDeliveredNotifications()
        for a in (try? AlarmManager.shared.alarms) ?? [] { try? AlarmManager.shared.cancel(id: a.id) }
        for a in Activity<TrainingsKarteAttribute>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
    }
}

extension AppKern {
    /// Hält den Kern an, löscht alles und zeigt danach die Abschlussseite (`geloescht`).
    func allesLoeschen(tresorOrdnerMit: Bool) async {
        let echt = ScottyKern.app
        let tresor = tresorOrdnerMit ? TresorSpiegel.gemerkterOrdner() : nil
        if istDemo { demoBeenden(einrichten: false) }
        echt.anhalten()
        geloescht = await AlleDatenLoeschen.ausfuehren(tresorOrdner: tresor, system: { await SystemAufraeumen.ausfuehren() })
    }
}

/// Abschnitt unter Ich › Daten und KI. Erste Abfrage: alles außer dem Tresor-Ordner. Den Tresor-Ordner gibt es nur
/// als eigene, zweite Wahl mit eigener Rückfrage, weil er die einzige Sicherung sein kann.
struct AllesLoeschenAbschnitt: View {
    @State private var fragen = false
    @State private var tresorFragen = false
    @State private var loescht = false

    private var tresorOrdner: String? { TresorSpiegel.gemerkterOrdnerName }

    var body: some View {
        Section {
            Button(role: .destructive) {
                fragen = true
            } label: {
                HStack(spacing: 10) {
                    if loescht { ProgressView() } else { Image(systemName: "trash") }
                    Text(loescht ? "Wird gelöscht …" : "Alle Daten löschen")
                }
                .foregroundStyle(.red)
                .frame(minHeight: 44)
            }
            .disabled(loescht)
        } footer: {
            Text("Löscht Einträge, Fotos, Auswertungen, Messungen von Band und Waage, Profil, Ziele, Einstellungen, geplante Erinnerungen\(Funktionen.wecker ? " und Wecker" : "") sowie den Tresor-Schlüssel auf diesem iPhone und im iCloud-Schlüsselbund. Scotty startet danach wie frisch installiert. Apple Health und die Daten auf Band und Waage bleiben unberührt.")
        }
        .confirmationDialog("Alle Daten in Scotty löschen?", isPresented: $fragen, titleVisibility: .visible) {
            Button("Alle Daten löschen", role: .destructive) { loeschen(tresorMit: false) }
            if tresorOrdner != nil {
                Button("Auch den Tresor-Ordner leeren …", role: .destructive) { tresorFragen = true }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(tresorOrdner == nil
                 ? "Das lässt sich nicht rückgängig machen."
                 : "Das lässt sich nicht rückgängig machen. Der Tresor-Ordner „\(tresorOrdner ?? "")“ bleibt stehen, ohne den Schlüssel aber nur mit deinem Wiederherstellungscode lesbar.")
        }
        .alert("Auch den Tresor-Ordner leeren?", isPresented: $tresorFragen) {
            Button("Alles samt Tresor löschen", role: .destructive) { loeschen(tresorMit: true) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Der Tresor kann deine einzige Sicherung sein. Scotty entfernt darin alle eigenen Dateien. Danach gibt es keine Kopie deiner Daten mehr, auch nicht für ein zweites iPhone oder deine KI.")
        }
    }

    private func loeschen(tresorMit: Bool) {
        loescht = true
        Task { await AppKern.shared.allesLoeschen(tresorOrdnerMit: tresorMit) }
    }
}

/// Nach dem Löschen: Scotty hält nichts mehr fest und will einmal ganz geschlossen werden.
struct GeloeschtAnsicht: View {
    let bericht: AlleDatenLoeschen.Bericht

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Image(systemName: "checkmark.circle")
                .font(.system(size: 48))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text("Alle Daten sind gelöscht")
                .font(.largeTitle.weight(.bold))
            Text("Schließe Scotty jetzt ganz: vom unteren Rand nach oben wischen und Scotty nach oben wegschieben. Beim nächsten Öffnen startet Scotty wie frisch installiert.")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            if bericht.tresorDateien > 0 {
                Text("Aus dem Tresor-Ordner entfernt: \(bericht.tresorDateien) \(bericht.tresorDateien == 1 ? "Datei" : "Dateien").")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !bericht.fehler.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nicht alles ließ sich entfernen. Beim nächsten Start versucht Scotty es noch einmal.")
                        .font(.subheadline.weight(.semibold))
                    ForEach(bericht.fehler.prefix(5), id: \.self) { Text($0).font(.footnote) }
                }
                .foregroundStyle(.red)
            }
            Spacer()
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.systemBackground))
    }
}
