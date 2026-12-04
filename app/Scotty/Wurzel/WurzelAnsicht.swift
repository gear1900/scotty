import SwiftUI

/// Wurzel der App: Schnellkamera oder Übersicht (aus `Navigation.bildschirm`) und darüber die Sheets
/// „Notiz“ und „Sätze eintragen“ (aus `Navigation.blatt`). Beim normalen Start erscheint die Schnellkamera.
struct WurzelAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(AirPodsTrainer.self) private var airpods
    @State private var kamera = KameraSitzung()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        @Bindable var navigation = navigation
        ZStack {
            switch navigation.bildschirm {
            case .kamera:
                KameraAnsicht(sitzung: kamera)
                    .transition(.opacity)
            case .uebersicht:
                UebersichtAnsicht()
                    .transition(.move(edge: .bottom))
            }
        }
        .animation(.snappy, value: navigation.bildschirm)
        .sheet(item: $navigation.blatt) { blatt in
            switch blatt {
            case .notiz(let id):
                NotizSheet(eintragId: id)
            case .saetze(let id):
                SaetzeSheet(eintragId: id)
            case .text:
                TextSheet()
            case .uebungWaehlen:
                UebungWaehlenSheet()
            }
        }
        // Consumer (Vertrag 1.28): Menge des frisch ausgewerteten Essensfotos bestätigen.
        .sheet(item: Binding(get: { navigation.blatt == nil ? kern.mengeOffen.map(MengenAnfrage.init) : nil },
                             set: { if $0 == nil { kern.mengeOffen = nil } })) { anfrage in
            MengenBlatt(auswertung: anfrage.auswertung, produkte: Produktliste.laden(kern.ort),
                        fotoURL: kern.speicher.eintrag(anfrage.auswertung.eintragId)?.foto != nil ? kern.fotoURL(fuer: anfrage.auswertung.eintragId) : nil) { bestaetigt in
                kern.mengeBestaetigen(bestaetigt)
            }
        }
        .onAppear {
            navigation.verbinde(kern)
            navigation.offeneUebungZeigen()
        }
        // AirPods: läuft nur bei offener Übung (oder „Übung wählen“), mit verbundenen AirPods und eingeschaltet.
        .task {
            while !Task.isCancelled {
                airpods.pruefen(kern: kern, navigation: navigation)
                await WidgetZentrale.shared.abgleichen(kern)
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onChange(of: kern.training.trainingsmodus.regel.offen) { _, _ in
            airpods.pruefen(kern: kern, navigation: navigation)
            Task { await WidgetZentrale.shared.abgleichen(kern) }
        }
        .onChange(of: kern.standLeser.stand) { _, _ in Task { await WidgetZentrale.shared.abgleichen(kern) } }
        .onChange(of: navigation.blatt) { _, _ in airpods.pruefen(kern: kern, navigation: navigation) }
        .onChange(of: kern.einstellungen.airpodsEingabe) { _, _ in airpods.pruefen(kern: kern, navigation: navigation) }
        .onChange(of: kern.einstellungen.airpodsAnsage) { _, _ in airpods.pruefen(kern: kern, navigation: navigation) }
        // Nach Sperren/Entsperren oder App-Wechsel: offene Übung wieder zeigen.
        .onChange(of: phase) { _, neu in
            if neu == .active { navigation.offeneUebungZeigen() }
            Task { await WidgetZentrale.shared.abgleichen(kern) }
        }
        .task { await DemoStart.ausfuehren(kern: kern, navigation: navigation) }
    }
}

/// Hülle fürs Mengen-Blatt (`sheet(item:)` braucht `Identifiable`).
struct MengenAnfrage: Identifiable {
    let auswertung: GeraetAuswertung
    var id: String { auswertung.eintragId + "-\(auswertung.revision)" }
}
