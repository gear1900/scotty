import LockedCameraCapture
import SwiftUI

@main
struct ScottyApp: App {
    /// Knöpfe in Mitteilungen gehen auch dann nicht verloren, wenn iOS Scotty dafür erst startet (F16).
    @UIApplicationDelegateAdaptor(AppStart.self) private var appStart
    @State private var appKern = AppKern.shared
    private var kern: ScottyKern { appKern.aktiv }
    @State private var navigation = Navigation.shared
    @State private var airpods = AirPodsTrainer()
    @State private var modell = ModellPruefung.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if let bericht = appKern.geloescht {
                    GeloeschtAnsicht(bericht: bericht)
                } else if modell.zeigtSeite {
                    // Ohne Apples Sprachmodell eine klare Seite statt einer halben App (Stufe 4).
                    GeraeteSperreAnsicht(zustand: modell.zustand, meldung: modell.meldung) { modell.weiterOhneModell = true }
                } else {
                    wurzel
                }
            }
            .onChange(of: phase, initial: true) { _, neu in
                if neu == .active { modell.pruefen() }
            }
            // F30: Fotos, die ohne Modell „Unbekannt“ blieben, gleich neu auswerten, sobald es bereit ist.
            .onChange(of: modell.zustand) { alt, neu in
                if neu == .bereit, alt != .bereit { kern.consumerAnstossen() }
            }
        }
    }

    private var wurzel: some View {
        WurzelAnsicht()
            // Wechsel zwischen echtem Kern und Beispieldaten baut die Oberfläche neu auf.
            .id(ObjectIdentifier(kern))
            .overlay(alignment: .top) {
                if appKern.istDemo { DemoStreifen() }
            }
            .environment(kern)
            .environment(navigation)
            .environment(airpods)
            // Hell/dunkel folgt dem iPhone; unter „Ich“ lässt es sich fest einstellen.
            .preferredColorScheme(Darstellung.schema(kern.einstellungen.darstellung))
            .task {
                // Zweiter Durchgang von „Alle Daten löschen“ lief beim Start: auch Mitteilungen und Wecker abräumen.
                if ScottyKern.app.frischGeloescht { await SystemAufraeumen.ausfuehren() }
                await WidgetZentrale.shared.kernStarten(ScottyKern.app)
                // Fotos aus der Sperrbildschirm-Kamera übernehmen (läuft, solange die App lebt).
                SperrfotoUebernahme.starten(kern: kern)
                // Apple Watch: Plan des Tages hin, fertige Trainings zurück (immer der echte Kern).
                UhrVerbindung.shared.starten(kern: ScottyKern.app)
            }
            // Aus der Sperrbildschirm-Kamera „In Scotty öffnen“ → Schnellkamera, Notiz oder „Nur Text“.
            // Mit `userInfo` (SperrAktion): Notiz zu einem Sperrfoto bzw. „Nur Text“ öffnen.
            .onContinueUserActivity(NSUserActivityTypeLockedCameraCapture) { aktivitaet in
                SperrfotoUebernahme.oeffnen(SperrAktion(userInfo: aktivitaet.userInfo), kern: kern,
                                            navigation: navigation)
            }
            .onChange(of: phase) { _, neu in
                if neu == .active, !kern.angehalten {
                    Task {
                        await kern.aktivGeworden()
                        // Wecker nur im Vordergrund stellen: bei jedem Öffnen nachziehen.
                        if Funktionen.wecker { await WeckerAnsicht.stellen(kern) }
                    }
                }
                if neu == .background {
                    kern.inaktivGeworden()
                    navigation.inDenHintergrund()
                }
            }
    }
}
