import AppIntents
import Foundation
#if !SCOTTY_APP
import WidgetKit
#endif

/// Die Knöpfe laufen als `LiveActivityIntent`, also ohne Entsperren und ohne dass Scotty aufgeht. Führt iOS einen doch in
/// der Erweiterung aus, wird er vorgemerkt und die App holt ihn nach: So geht kein Satz und kein Glas Wasser verloren.
@MainActor
private func ausfuehren(_ a: WidgetAktion) async {
    #if SCOTTY_APP
    await WidgetZentrale.shared.ausfuehren(a)
    #else
    WidgetAblage.vormerken(a)
    if var s = WidgetAblage.lesen() {
        if a == .wasser { s.trinkenMl += 500 }
        if a == .kreatin { s.kreatin = true }
        WidgetAblage.schreiben(s)
    }
    WidgetCenter.shared.reloadAllTimelines()
    #endif
}

struct KarteSatzIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Satz fertig"
    static let description = IntentDescription("Trägt den offenen Satz der laufenden Übung mit den Werten des letzten Satzes ein.")

    @MainActor
    func perform() async throws -> some IntentResult {
        await ausfuehren(.satzGeschafft)
        return .result()
    }
}

struct KarteNaechsteUebungIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Nächste Übung"
    static let description = IntentDescription("Schließt die laufende Übung ab. Das nächste Gerätefoto beginnt die nächste.")

    @MainActor
    func perform() async throws -> some IntentResult {
        await ausfuehren(.naechsteUebung)
        return .result()
    }
}

struct WasserEintragenIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Wasser 0,5 l"
    static let description = IntentDescription("Trägt 0,5 Liter Wasser ein, ohne Scotty zu öffnen.")

    @MainActor
    func perform() async throws -> some IntentResult {
        await ausfuehren(.wasser)
        return .result()
    }
}

struct KreatinEintragenIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Kreatin genommen"
    static let description = IntentDescription("Trägt dein Kreatin für heute ein, höchstens einmal am Tag.")

    @MainActor
    func perform() async throws -> some IntentResult {
        await ausfuehren(.kreatin)
        return .result()
    }
}
