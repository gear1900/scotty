import AppIntents

/// „Foto aufnehmen“: öffnet Scotty direkt in der Schnellkamera (für Aktionstaste und Kurzbefehle).
struct FotoAufnehmenIntent: AppIntent {
    static let title: LocalizedStringResource = "Foto aufnehmen"
    static let description = IntentDescription("Öffnet Scotty direkt in der Kamera, bereit für das nächste Foto.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        Navigation.shared.anfordern(.kamera)
        return .result()
    }
}

/// „Letztes Foto kommentieren“: öffnet die Notiz zum letzten Foto.
struct LetztesFotoKommentierenIntent: AppIntent {
    static let title: LocalizedStringResource = "Letztes Foto kommentieren"
    static let description = IntentDescription("Öffnet die Notiz zu deinem letzten Foto. Diktieren geht über das Mikrofon der Tastatur.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        Navigation.shared.anfordern(.notizZumLetztenFoto)
        return .result()
    }
}

/// „Sätze eintragen“: öffnet die Sätze zum letzten Trainingsfoto.
struct SaetzeEintragenIntent: AppIntent {
    static let title: LocalizedStringResource = "Sätze eintragen"
    static let description = IntentDescription("Öffnet die Sätze zu deinem letzten Trainingsfoto.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        Navigation.shared.anfordern(.saetzeZumLetztenTraining)
        return .result()
    }
}

/// „Übersicht öffnen“.
struct UebersichtOeffnenIntent: AppIntent {
    static let title: LocalizedStringResource = "Übersicht öffnen"
    static let description = IntentDescription("Öffnet die Übersicht mit Tageswerten, Verlauf, Training und Einträgen.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        Navigation.shared.anfordern(.uebersicht(nil))
        return .result()
    }
}

/// „Text notieren“: öffnet „Nur Text“ für Vergessenes – ein Eintrag ohne Foto.
struct TextNotierenIntent: AppIntent {
    static let title: LocalizedStringResource = "Text notieren"
    static let description = IntentDescription("Öffnet ein Textfeld für etwas, das du vergessen hast zu fotografieren. Der Eintrag wird als „ohne Foto“ gekennzeichnet.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        Navigation.shared.anfordern(.text)
        return .result()
    }
}

/// „Bin müde“: merkt die Rückmeldung mit Uhrzeit, ohne die App zu öffnen (für Aktionstaste, Rückseitentippen …).
struct BinMuedeIntent: AppIntent {
    static let title: LocalizedStringResource = "Bin sehr müde"
    static let description = IntentDescription("Merkt mit Uhrzeit, dass du gerade sehr müde bist. Scotty vergleicht das mit der Energiekurve.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let m = Befinden.shared.merke(.muede)
        return .result(dialog: "Notiert: sehr müde um \(Formate.uhrzeit(m.zeit)).")
    }
}

/// „Viel Energie“: das Gegenstück.
struct VielEnergieIntent: AppIntent {
    static let title: LocalizedStringResource = "Habe viel Energie"
    static let description = IntentDescription("Merkt mit Uhrzeit, dass du gerade viel Energie hast. Scotty vergleicht das mit der Energiekurve.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let m = Befinden.shared.merke(.energie)
        return .result(dialog: "Notiert: viel Energie um \(Formate.uhrzeit(m.zeit)).")
    }
}

/// Macht die Intents ohne Einrichtung in Kurzbefehle, Spotlight und für die Aktionstaste verfügbar.
struct ScottyKurzbefehle: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: FotoAufnehmenIntent(),
                    phrases: ["Foto mit \(.applicationName) aufnehmen",
                              "\(.applicationName) Foto aufnehmen",
                              "\(.applicationName) Kamera"],
                    shortTitle: "Foto aufnehmen",
                    systemImageName: "camera.fill")
        AppShortcut(intent: LetztesFotoKommentierenIntent(),
                    phrases: ["Letztes Foto in \(.applicationName) kommentieren",
                              "\(.applicationName) Notiz zum letzten Foto"],
                    shortTitle: "Letztes Foto kommentieren",
                    systemImageName: "text.bubble")
        AppShortcut(intent: SaetzeEintragenIntent(),
                    phrases: ["Sätze in \(.applicationName) eintragen",
                              "\(.applicationName) Sätze eintragen"],
                    shortTitle: "Sätze eintragen",
                    systemImageName: "dumbbell.fill")
        AppShortcut(intent: TextNotierenIntent(),
                    phrases: ["Text in \(.applicationName) notieren",
                              "\(.applicationName) Text notieren"],
                    shortTitle: "Text notieren",
                    systemImageName: "text.alignleft")
        AppShortcut(intent: BinMuedeIntent(),
                    phrases: ["\(.applicationName) bin müde", "Bin müde in \(.applicationName) merken"],
                    shortTitle: "Bin sehr müde",
                    systemImageName: "battery.25percent")
        AppShortcut(intent: VielEnergieIntent(),
                    phrases: ["\(.applicationName) viel Energie", "Viel Energie in \(.applicationName) merken"],
                    shortTitle: "Habe viel Energie",
                    systemImageName: "bolt.fill")
        AppShortcut(intent: UebersichtOeffnenIntent(),
                    phrases: ["\(.applicationName) Übersicht öffnen",
                              "Übersicht in \(.applicationName) zeigen"],
                    shortTitle: "Übersicht öffnen",
                    systemImageName: "square.grid.2x2")
    }
}
