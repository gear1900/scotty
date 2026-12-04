import Foundation

/// Demo-Modus für Bildschirmfotos: Startargument `-demo <ziel>` (z. B. `-demo heute`, `-demo training`).
/// Der Demo-Modus arbeitet in einem eigenen, bei jedem Start neu angelegten Ordner und berührt die echten Daten nicht.
/// Mit `-demo-zeit 2026-11-30T14:30` beginnt die Uhr der App zu dieser Zeit (`Zeitgeber`), damit Bilder vergleichbar sind.
public enum DemoModus {
    /// Startargument für eine feste Startzeit im Demo-Modus.
    public static let zeitArgument = "-demo-zeit"
    /// Eigene Einstellungen der Demo (bleiben zwischen zwei Starts, außer mit `-demo-zeit`).
    public static let suite = "scotty.demo"

    /// Läuft die Demo mit fester Uhr (`-demo-zeit`)? Dann beginnt sie auch ohne Einstellungen vom letzten Lauf.
    public static func festeZeit(argumente: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        ziel(argumente: argumente) != nil && argumente.contains(zeitArgument)
    }

    /// Alle Ziele für den Bildschirm-Rundgang, in dieser Reihenfolge (`werkzeuge/bildschirme.sh` liest die Liste; ein
    /// Test prüft, dass die App jedes Ziel kennt). Neues sichtbares Ziel → hier eintragen (Bauregel 7 in `CLAUDE.md`).
    public static let rundgang: [String] = [
        // Kamera und Eingabe (`DemoStart`)
        "kamera", "kamera-training", "vorschau", "vorschau-training", "bestaetigung", "artwahl", "notiz", "text",
        "saetze", "saetze-einzeln", "uebung", "erlaubnis", "abgelehnt",
        "modus-kamera", "modus-saetze", "modus-katalog", "modus-vorschau", "modus-schild", "modus-eintraege", "modus-eintrag",
        // Heute und Einträge (`UebersichtDemo`)
        "heute", "heute-mitte", "heute-unten", "heute-alt", "heute-abend", "heute-leer", "heute-ohne-health", "heute-ohne-band",
        "abnehmen", "eintraege", "eintraege-leer", "eintrag", "eintrag-essen", "eintrag-text", "foto",
        "analysen", "wochen", "story",
        // Essen und Claude
        "essen", "essen-verlauf", "essen-abnehmen", "essen-leer", "essen-pause", "aussetzen", "mahlzeit", "heute-claude",
        "claude-durchsicht", "nachschlag",
        // Training
        "training", "training-frei", "training-leer", "uebung-detail", "uebung-koerper", "uebung-beine", "einheit",
        "einheit-uebung", "muskeln", "muskeln-uhr", "plan", "plan-fragen", "plan-ergebnis", "plan-vorschlag", "plan-anpassen", "plan-woche",
        // Körper
        "koerper", "koerper-verlauf", "verlauf", "verlauf-3monate", "verlauf-leer", "puls", "puls-unten", "schlaf",
        "energie", "koppeln", "koppeln-ohne-band", "wecker", "wecker-neu", "wecker-aendern", "statusbild",
        "statusbild-neu", "statusbild-kamera", "labor", "labor-neu", "labor-pruefen", "labor-wert",
        // Ich, Einrichtung, Daten
        "ich", "einstellungen", "einstellungen-mitte", "einstellungen-unten", "start", "start-koerper", "start-ergebnis",
        "willkommen", "daten", "daten-health", "tresor", "band", "band-fehler", "band-unten", "ueber-scotty",
        "ueber-scotty-unten", "daten-ohne-kennung", "supplements", "supplements-pause", "supplements-spaet",
        "supplements-morgen",
        // Sperrseite ohne Apples Sprachmodell (`GeraeteModell.demoZiele`)
        "modell-laedt", "modell-aus", "modell-ungeeignet",
    ]

    /// Ziel aus den Startargumenten, z. B. „heute“. `nil` = kein Demo-Modus.
    public static func ziel(argumente: [String] = ProcessInfo.processInfo.arguments) -> String? {
        guard let i = argumente.firstIndex(of: "-demo") else { return nil }
        let n = argumente.index(after: i)
        guard n < argumente.endIndex, !argumente[n].hasPrefix("-") else { return "heute" }
        return argumente[n].lowercased()
    }

    /// Wurzel des Demo-Ordners.
    public static var wurzel: URL {
        Dateien.appSupport.appendingPathComponent("Demo", isDirectory: true)
    }

    /// Marke „Ziel steht“: `Application Support/Demo/demo-bereit` mit dem Namen des Ziels. Der Bildschirm-Rundgang
    /// wartet darauf statt nur auf eine feste Zeit (F25: unter Last landeten Bilder sonst auf dem falschen Bildschirm).
    /// Jeder Start im Demo-Modus legt den Ordner neu an, eine alte Marke ist dann weg.
    public static var bereitDatei: URL { wurzel.appendingPathComponent("demo-bereit") }

    /// Meldet, dass das Demo-Ziel fertig aufgebaut ist.
    public static func bereitMelden(_ ziel: String) {
        try? Dateien.schreibeAtomar(Data(ziel.utf8), nach: bereitDatei)
    }
}

/// Beispieldaten nach Vertrag: ein `stand.json` und ein paar Einträge mit gezeichneten Fotos.
public enum DemoDaten {

    /// Uhrzeit heute; liegt sie in der Zukunft, wird der Vortag genommen.
    static func heute(_ stunde: Int, _ minute: Int, jetzt: Date, kalender: Calendar = .current) -> Date {
        let t = kalender.date(bySettingHour: stunde, minute: minute, second: 0, of: jetzt) ?? jetzt
        return t > jetzt ? t.addingTimeInterval(-86_400) : t
    }

    struct DemoEintrag {
        var id: String
        var art: Art
        var quelle: ArtQuelle
        var zeit: Date
        var notiz: String
        var imStudio: Bool?
        var training: TrainingsAngabe?
        var ergebnis: String?
        var variante: Int
    }

    static func eintraege(jetzt: Date) -> [DemoEintrag] {
        [
            DemoEintrag(id: "0f6c2d7e-1a2b-4c3d-8e9f-000000000001", art: .waage, quelle: .geraet, zeit: heute(6, 52, jetzt: jetzt),
                        notiz: "", imStudio: false, training: nil, ergebnis: "77,0 kg", variante: 0),
            DemoEintrag(id: "0f6c2d7e-1a2b-4c3d-8e9f-000000000002", art: .supplement, quelle: .geraet, zeit: heute(7, 5, jetzt: jetzt),
                        notiz: "5 g", imStudio: false, training: nil, ergebnis: "Kreatin 5 g", variante: 0),
            DemoEintrag(id: "0f6c2d7e-1a2b-4c3d-8e9f-000000000003", art: .getraenk, quelle: .geraet, zeit: heute(9, 0, jetzt: jetzt),
                        notiz: "", imStudio: false, training: nil, ergebnis: "Kaffee 250 ml · 95 mg Koffein · Quelle: Richtwert Filterkaffee", variante: 0),
            DemoEintrag(id: "0f6c2d7e-1a2b-4c3d-8e9f-000000000004", art: .essen, quelle: .geraet, zeit: heute(12, 20, jetzt: jetzt),
                        notiz: "halbe Portion Spätzle", imStudio: false, training: nil,
                        ergebnis: "Schweinefilet, Spätzle, Pilzrahmsoße · 1040 kcal · 67 g Eiweiß · Quelle: geschätzt (Restaurantportion)", variante: 0),
            DemoEintrag(id: "0f6c2d7e-1a2b-4c3d-8e9f-000000000005", art: .training, quelle: .geraet, zeit: heute(18, 10, jetzt: jetzt),
                        notiz: "ging leicht", imStudio: true,
                        training: TrainingsAngabe(uebung: "Bankdrücken", uebungQuelle: .aehnlichkeit,
                                                  saetze: Array(repeating: Satz(gewichtKg: 52.5, wiederholungen: 8), count: 5)),
                        ergebnis: nil, variante: 0),
            DemoEintrag(id: "0f6c2d7e-1a2b-4c3d-8e9f-000000000006", art: .getraenk, quelle: .nutzer, zeit: heute(18, 40, jetzt: jetzt),
                        notiz: "", imStudio: true, training: nil, ergebnis: nil, variante: 1),
        ]
    }

    /// Ein vollständiger Beispiel-Stand (90 Tage Verlauf, Gewicht, Training, Plan).
    public static func stand(jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> Stand {
        let heuteText = VertragsZeit.tagText(jetzt)
        func tag(_ minus: Int) -> Date { kalender.date(byAdding: .day, value: -minus, to: jetzt) ?? jetzt }
        func tagText(_ minus: Int) -> String { VertragsZeit.tagText(tag(minus)) }

        // Trainingstage Mo/Mi/Fr der letzten 90 Tage
        let trainingstage: Set<Int> = [2, 4, 6]
        var tage: [TagesWerte] = []
        for minus in stride(from: 89, through: 0, by: -1) {
            let d = tag(minus)
            let welle = sin(Double(minus) / 3.1)
            let trainiert = trainingstage.contains(kalender.component(.weekday, from: d))
            if minus == 0 {
                tage.append(TagesWerte(datum: tagText(0), kcal: 1470, eiweissG: 127, trinkenMl: 800, koffeinMg: 160,
                                       trainiert: trainiert))
            } else {
                tage.append(TagesWerte(datum: tagText(minus), kcal: (2150 + 260 * welle).rounded(),
                                       eiweissG: (118 + 18 * cos(Double(minus) / 2.3)).rounded(),
                                       trinkenMl: (2200 + 400 * welle).rounded(), koffeinMg: (190 + 80 * welle).rounded(),
                                       trainiert: trainiert))
            }
        }

        var gewicht: [Gewichtsmessung] = []
        for minus in stride(from: 88, through: 0, by: -2) {
            let kg = 79.2 - Double(88 - minus) * 0.025 + 0.25 * sin(Double(minus) / 2.0)
            gewicht.append(Gewichtsmessung(datum: tagText(minus), kg: (kg * 10).rounded() / 10,
                                           koerperfettProzent: minus % 14 == 0 ? (17.8 - Double(88 - minus) * 0.01) : nil))
        }
        if let i = gewicht.indices.last { gewicht[i].kg = 77.0 }

        // Training: Verlauf der letzten 12 Einheiten je Übung
        let uebungen: [(String, String, Double, Int)] = [
            ("Bankdrücken", "Brust", 42.5, 8), ("Schrägbankdrücken", "Brust", 30, 10),
            ("Klimmzüge", "Rücken", 0, 5), ("Dips", "Brust", 0, 10), ("Kniebeuge", "Beine", 60, 8),
        ]
        var uebungsStand: [UebungsStand] = []
        var einheiten: [Einheit] = []
        let trainingsTage = (1...40).compactMap { m -> Int? in
            trainingstage.contains(kalender.component(.weekday, from: tag(m))) ? m : nil
        }.prefix(12).reversed()
        for (name, gruppe, start, wdh) in uebungen {
            var verlauf: [VerlaufsPunkt] = []
            var letzte: LetzteEinheit?
            for (n, m) in trainingsTage.enumerated() {
                let gew = start == 0 ? 0 : start + Double(n / 3) * 2.5
                let w = wdh + (start == 0 ? n / 3 : 0)
                verlauf.append(VerlaufsPunkt(datum: tagText(m), bestesGewichtKg: gew, besteWiederholungen: w,
                                             volumenKg: max(gew, 1) * Double(w * 5)))
                letzte = LetzteEinheit(datum: tagText(m), saetze: Array(repeating: Satz(gewichtKg: gew, wiederholungen: w), count: 5))
            }
            uebungsStand.append(UebungsStand(uebung: name, muskelgruppe: gruppe, letzte: letzte, verlauf: verlauf))
        }
        for m in trainingsTage.suffix(4) {
            einheiten.append(Einheit(datum: tagText(m), titel: m % 2 == 0 ? "Brust" : "Rücken und Beine",
                                     uebungen: uebungsStand.prefix(3).map {
                                         EinheitsUebung(uebung: $0.uebung, saetze: $0.letzte?.saetze ?? [])
                                     }))
        }

        let verarbeitet = eintraege(jetzt: jetzt).compactMap { e -> Verarbeitet? in
            guard let ergebnis = e.ergebnis else { return nil }
            return Verarbeitet(id: e.id, revision: 1, art: e.art, ergebnis: ergebnis)
        }

        return Stand(
            vertrag: vertragsVersion,
            erzeugt: jetzt.addingTimeInterval(-25 * 60),
            ziele: Ziele(kcal: 2300, eiweissG: 125, trinkenMl: 2500, koffeinMgMax: 400),
            heute: Heute(datum: heuteText, kcal: 1470, eiweissG: 127, kohlenhydrateG: 100, fettG: 62, trinkenMl: 800,
                         koffeinMg: 160, letztesKoffein: heute(14, 10, jetzt: jetzt),
                         supplements: [SupplementStatus(name: "Kreatin", genommen: true),
                                       SupplementStatus(name: "Vitamin D", genommen: false)],
                         scottyNotiz: "Eiweiß passt, es fehlen noch rund 800 kcal. Trink heute noch 1,5 Liter.",
                         mahlzeiten: [
                            Mahlzeit(zeit: heute(7, 40, jetzt: jetzt), titel: "Haferflocken mit Skyr und Beeren", kcal: 430,
                                     eiweissG: 38),
                            Mahlzeit(zeit: heute(12, 20, jetzt: jetzt), titel: "Schweinefilet, Spätzle, Pilzrahmsoße",
                                     kcal: 1040, eiweissG: 67, eintragId: "0f6c2d7e-1a2b-4c3d-8e9f-000000000004"),
                         ],
                         getraenke: [
                            GetraenkPosten(zeit: heute(9, 0, jetzt: jetzt), titel: "Kaffee", mengeMl: 250, kcal: 5,
                                           koffeinMg: 95, eintragId: "0f6c2d7e-1a2b-4c3d-8e9f-000000000003"),
                            GetraenkPosten(zeit: heute(14, 10, jetzt: jetzt), titel: "Monster Rehab", mengeMl: 500, kcal: 50,
                                           koffeinMg: 65),
                         ]),
            tage: tage,
            gewicht: gewicht,
            training: TrainingsStand(
                planHeute: TagesPlan(titel: "Brust", hinweis: "Bankdrücken: versuch 52,5 kg.",
                                     uebungen: [
                                        PlanUebung(uebung: "Bankdrücken", saetze: 5, wiederholungen: 8, gewichtKg: 52.5),
                                        PlanUebung(uebung: "Schrägbankdrücken", saetze: 4, wiederholungen: 10, gewichtKg: 37.5),
                                        PlanUebung(uebung: "Dips", saetze: 4, wiederholungen: 12, gewichtKg: 0),
                                     ]),
                uebungen: uebungsStand,
                einheiten: einheiten),
            verarbeitet: verarbeitet)
    }

    /// Legt Stand und Einträge im Demo-Ordner an.
    @MainActor
    public static func einrichten(speicher: EintragsSpeicher, ort: Ablageort, jetzt: Date = Zeitgeber.jetzt) throws {
        let s = stand(jetzt: jetzt)
        try Dateien.schreibeAtomar(JSONFormat.kodierer(.vertrag).encode(s), nach: ort.standDatei)
        for e in eintraege(jetzt: jetzt) {
            let jpeg = Beispielfotos.jpeg(e.art, variante: e.variante)
            let eintrag = Eintrag(id: e.id, revision: 1, aufgenommen: e.zeit, geaendert: e.zeit, artVermutung: e.art,
                                  artQuelle: e.quelle, notiz: e.notiz, imStudio: e.imStudio, training: e.training)
            try speicher.uebernehme(eintrag, jpeg: jpeg)
        }
    }
}
