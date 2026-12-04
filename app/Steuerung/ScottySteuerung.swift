import AppIntents
import SwiftUI
import WidgetKit

/// Control „Scotty-Kamera“ für Kontrollzentrum, Sperrbildschirm, Aktionstaste und Kamerataste.
/// Löst `KameraTasteIntent` (ein `CameraCaptureIntent`) aus.
struct ScottyKameraSteuerung: ControlWidget {
    static let art = "de.jopfattheicher.scotty.kamera"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.art) {
            ControlWidgetButton(action: KameraTasteIntent()) {
                Label("Scotty", systemImage: "camera.viewfinder")
            }
        }
        .displayName("Scotty-Kamera")
        .description("Öffnet die Schnellkamera von Scotty, auch wenn das iPhone gesperrt ist.")
    }
}

/// Schnellknopf für Kontrollzentrum, Sperrbildschirm und Aktionstaste.
struct ScottyWasserSteuerung: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "de.jopfattheicher.scotty.wasser") {
            ControlWidgetButton(action: WasserEintragenIntent()) {
                Label("Wasser 0,5 l", systemImage: "drop.fill")
            }
        }
        .displayName("Wasser 0,5 l")
        .description("Trägt 0,5 Liter Wasser ein, ohne Scotty zu öffnen.")
    }
}

struct ScottyKreatinSteuerung: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "de.jopfattheicher.scotty.kreatin") {
            ControlWidgetButton(action: KreatinEintragenIntent()) {
                Label("Kreatin", systemImage: "pills.fill")
            }
        }
        .displayName("Kreatin genommen")
        .description("Trägt dein Kreatin für heute ein, höchstens einmal am Tag.")
    }
}

@main
struct ScottySteuerungen: WidgetBundle {
    var body: some Widget {
        ScottyKameraSteuerung()
        ScottyWasserSteuerung()
        ScottyKreatinSteuerung()
        TrainingsKarte()
        WeckerKarte()
        TagWidget()
        ErholungWidget()
        SchnellWidget()
        GewichtWidget()
        NaechstesTrainingWidget()
    }
}
