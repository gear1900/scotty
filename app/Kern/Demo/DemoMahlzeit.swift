import Foundation

/// Demo einer Mahlzeit mit drei Fotos – Teller, Nachschlag, Rest – samt Urteilen von Claude, für die Ziele `mahlzeit`,
/// `heute-claude`, `claude-durchsicht` und `nachschlag`. Das Mittagessen aus `DemoDaten` wird dafür der Teller; im
/// Demo-Stand stehen die drei Fotos als eigene Posten, damit „Heute bisher“ sie als eine Mahlzeit zeigt.
/// Die Werte sind erfunden.
public enum DemoMahlzeit {
    public static let tellerId = "0f6c2d7e-1a2b-4c3d-8e9f-000000000004"
    public static let nachschlagId = "0f6c2d7e-1a2b-4c3d-8e9f-000000000201"
    public static let restId = "0f6c2d7e-1a2b-4c3d-8e9f-000000000202"
    public static let ids = [tellerId, nachschlagId, restId]
    /// Fotos, bei denen Claude unsicher war (Durchsicht: erst der Teller, dann „Dasselbe oder Nachschlag?“).
    public static let unsicher = [tellerId, nachschlagId]

    static let claudeModell = "claude-sonnet-5-5"

    /// Legt Nachschlag- und Rest-Foto an und schreibt die Auswertungen (iPhone, dann Claude).
    @MainActor
    public static func einrichten(kern: ScottyKern, jetzt: Date) {
        let teller = DemoDaten.heute(12, 20, jetzt: jetzt)
        let fotos: [(id: String, zeit: Date, variante: Int, rest: Bool)] = [
            (nachschlagId, teller.addingTimeInterval(14 * 60), 1, false),
            (restId, teller.addingTimeInterval(32 * 60), 0, true),
        ]
        for f in fotos where kern.speicher.eintrag(f.id) == nil {
            var e = Eintrag(id: f.id, revision: 1, aufgenommen: f.zeit, geaendert: f.zeit, artVermutung: .essen,
                            artQuelle: .geraet, notiz: f.rest ? "Rest" : "")
            if f.rest { e.restZu = tellerId }
            try? kern.speicher.uebernehme(e, jpeg: Beispielfotos.jpeg(.essen, variante: f.variante))
        }
        for a in auswertungen(teller: teller) { kern.schreibeAuswertung(a) }
    }

    /// Auswertungen der drei Fotos, wie Scotty sie nach der Claude-Kontrolle ablegt.
    static func auswertungen(teller: Date) -> [GeraetAuswertung] {
        func p(_ name: String, _ g: Double, _ kcal: Double, _ eiweiss: Double, _ q: NaehrwertQuelle = .claude) -> GeraetPosten {
            GeraetPosten(name: name, menge: g, kcal: kcal, eiweissG: eiweiss, quelle: q)
        }
        let iphoneTeller = [p("Schweinefilet", 160, 230, 36, .tabelle), p("Spätzle", 220, 410, 14, .tabelle),
                            p("Pilzrahmsoße", 120, 250, 4, .tabelle)]
        var a = GeraetAuswertung(eintragId: tellerId, revision: 1, erzeugt: teller.addingTimeInterval(40), art: .essen,
                                 weg: .bestandteile, posten: [p("Schweinefilet", 180, 260, 40), p("Spätzle", 260, 490, 17),
                                                              p("Pilzrahmsoße", 140, 290, 4)],
                                 sicherheit: "mittel", beschreibung: "Schweinefilet mit Spätzle und Pilzrahmsoße",
                                 modell: "K10", sekunden: 3.8)
        var c = ClaudePruefung(modell: claudeModell, erzeugt: teller.addingTimeInterval(55), revision: 1, sekunden: 7.4,
                               beschreibung: "Schweinefilet mit Spätzle und Pilzrahmsoße", iphonePosten: iphoneTeller,
                               iphoneBeschreibung: "Schweinefilet, Spätzle, Pilzrahmsoße", kcalVon: 820, kcalBis: 1280,
                               stufe: 2, grund: "Die Soße deckt die Spätzle zu, die Menge darunter ist schwer zu schätzen.",
                               unsicher: true)
        a.claude = c

        let nachschlag = teller.addingTimeInterval(14 * 60)
        var b = GeraetAuswertung(eintragId: nachschlagId, revision: 1, erzeugt: nachschlag.addingTimeInterval(40),
                                 art: .essen, weg: .bestandteile, posten: [p("Pilzrahmsoße", 60, 125, 2)],
                                 sicherheit: "mittel", beschreibung: "Spätzle mit Pilzrahmsoße", modell: "K10", sekunden: 3.1)
        c = ClaudePruefung(modell: claudeModell, erzeugt: nachschlag.addingTimeInterval(50), revision: 1, sekunden: 6.9,
                           beschreibung: "Spätzle mit etwas Pilzrahmsoße", iphonePosten: [p("Spätzle", 150, 280, 10, .tabelle),
                                                                                         p("Pilzrahmsoße", 60, 125, 2, .tabelle)],
                           iphoneBeschreibung: "Spätzle, Pilzrahmsoße", kcalVon: 120, kcalBis: 420, stufe: 2,
                           grund: "Die Spätzle sehen aus wie auf dem ersten Foto. Dasselbe oder ein Nachschlag?",
                           unsicher: true)
        c.weggelassen = [p("Spätzle", 150, 290, 10)]
        c.schonAuf = teller
        b.claude = c

        let restZeit = teller.addingTimeInterval(32 * 60)
        var r = GeraetAuswertung(eintragId: restId, revision: 1, erzeugt: restZeit.addingTimeInterval(40), art: .essen,
                                 weg: .bestandteile, posten: [p("Spätzle", -80, -150, -5), p("Pilzrahmsoße", -30, -60, -1)],
                                 sicherheit: "hoch", beschreibung: "Rest: Spätzle und Soße", modell: "K10", sekunden: 2.7)
        r.claude = ClaudePruefung(modell: claudeModell, erzeugt: restZeit.addingTimeInterval(50), revision: 1, sekunden: 5.2,
                                  beschreibung: "Rest: Spätzle und etwas Soße", iphonePosten: [], iphoneBeschreibung: "",
                                  kcalVon: -240, kcalBis: -170, stufe: 4, grund: "Gut zu sehen, was übrig blieb.",
                                  unsicher: false)
        return [a, b, r]
    }

    /// Stand mit den drei Fotos als eigene Posten statt einem Mittagessen.
    public static func stand(_ s: Stand, jetzt: Date) -> Stand {
        var s = s
        guard var h = s.heute else { return s }
        let teller = DemoDaten.heute(12, 20, jetzt: jetzt)
        h.mahlzeiten.removeAll { $0.eintragId == tellerId }
        h.mahlzeiten += [
            Mahlzeit(zeit: teller, titel: "Schweinefilet, Spätzle, Pilzrahmsoße", kcal: 1040, eiweissG: 61, eintragId: tellerId),
            Mahlzeit(zeit: teller.addingTimeInterval(14 * 60), titel: "Pilzrahmsoße", kcal: 125, eiweissG: 2,
                     eintragId: nachschlagId),
            Mahlzeit(zeit: teller.addingTimeInterval(32 * 60), titel: "Rest: Spätzle und Soße", kcal: -210, eiweissG: -6,
                     eintragId: restId),
        ]
        h.mahlzeiten.sort { ($0.zeit ?? .distantPast) < ($1.zeit ?? .distantPast) }
        h.kcal = (h.kcal ?? 0) + 125 - 210
        s.heute = h
        return s
    }
}

/// Claude im Demo-Modus: macht „Daten und KI“ bedienbar. Gefragt wird er nie (im Demo läuft keine Auswertung).
public struct BeispielClaude: ClaudeDienst {
    public init() {}
    public func pruefen(jpeg: Data?, frage: String, produkte: [ClaudeKontrolle.BekanntesProdukt],
                        kontext: ClaudeKontrolle.Kontext) async throws -> ClaudeKontrolle.Antwort {
        throw URLError(.notConnectedToInternet)
    }
}

extension DemoMahlzeit {
    /// Claude an (Einwilligung gegeben), wie bei jemandem, der die Kontrolle eingeschaltet hat.
    @MainActor
    public static func claudeAn(_ kern: ScottyKern) {
        kern.claudeDienst = BeispielClaude()
        kern.einstellungen.claudeZugestimmt = true
        kern.einstellungen.claudePruefen = true
    }
}
