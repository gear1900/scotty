import Foundation

/// Demo-Ziele der Übersicht (Startargument `-demo <ziel>`), für Bildschirmfotos mit realistischen Beispieldaten:
/// acht Wochen Training mit neun Übungen, Einträge über drei Tage, 90 Tage Kalorien/Eiweiß, Gewicht.
///
/// | Ziel | Bildschirm |
/// |---|---|
/// | `uebersicht`, `heute`, `verlauf`, `training`, `eintraege` | jeweiliger Bereich |
/// | `verlauf-3monate` | Verlauf, Zeitraum 3 Monate |
/// | `uebung-detail` / `uebung-koerper` / `uebung-beine` | Übung im Detail (Bankdrücken / Klimmzüge mit Körpergewicht / Kniebeuge) |
/// | `heute-mitte` | Heute, aufgeschlagen bei Trinken/Koffein/Supplements |
/// | `<ziel>-unten` | wie `<ziel>`, aber lange Seiten unten aufgeschlagen (z. B. `heute-unten`, `einstellungen-unten`) |
/// | `einheit` | letzte Trainingseinheit im Detail |
/// | `eintrag` / `eintrag-essen` | Eintrag im Detail (Training von heute / Mittagessen) |
/// | `foto` | Foto eines Eintrags im Vollbild |
/// | `einstellungen` | Einstellungen (Studio gemerkt) |
/// | `<ziel>-ohne-health` | wie `<ziel>`, aber Apple Health nicht verbunden (A5), z. B. `heute-mitte-ohne-health` |
/// | `eintrag-text` | Text-Eintrag ohne Foto im Detail (A5) |
/// | `puls` / `puls-unten` | Detailseite „Puls“ mit Beispielband (A10) |
/// | `<ziel>-ohne-band` | wie `<ziel>`, aber kein Polar Loop gekoppelt, z. B. `heute-ohne-band`, `koppeln-ohne-band` (A10) |
/// | `band` / `band-fehler` / `band-unten` | Ich › Polar Loop: Größe geschrieben bzw. abgelehnt (F33), unten die Software nach „Nach Update suchen“ (F34) |
/// | `heute-alt` | Heute, aber die letzte Auswertung ist von gestern |
/// | `supplements` / `supplements-pause` | Ich › Supplements: „Erinnerungen aussetzen …“ bzw. ausgesetzt (F16) |
/// | `supplements-spaet` / `supplements-morgen` | Ich › Supplements nach „Um 21 Uhr“ bzw. „Morgen früh“ in der Mitteilung (F16) |
/// | `essen-pause` / `aussetzen` | Essen an einem ausgesetzten Tag bzw. die Auswahl nach „Aussetzen …“ in der Mitteilung (F16) |
/// | `muskeln-uhr` | Muskelbild mit einem Lauf der Apple Watch von gestern Abend (F12) |
/// | `heute-abend` | Heute nach 20:30: der Abendbericht statt „Von Scotty“ (F32; der Rundgang startet Ziele auf `-abend` um 21:15) |
/// | `training-frei` | Training an einem Tag ohne Plan |
/// | `heute-leer`, `verlauf-leer`, `training-leer`, `eintraege-leer` | leere Zustände (keine Auswertung, keine Fotos) |
/// | `mahlzeit` | Mahlzeit mit drei Fotos: Teller, Nachschlag, Rest (`DemoMahlzeit`) |
/// | `heute-claude` | Heute mit der Karte „2 unsicher“ und der Mahlzeit aus drei Fotos |
/// | `claude-durchsicht` / `nachschlag` | Claude-Durchsicht: unsicheres Foto bzw. „Dasselbe oder Nachschlag?“ |
/// | `plan-fragen` | Trainingsplan-Fragen, unten aufgeschlagen (Dauer, Tage, Wünsche) |
/// | `plan-anpassen` | Tagesvorschlag anpassen |
/// | `daten` / `daten-health` | „Daten und KI“ (Claude an) bzw. mit „In Apple Health schreiben“ an |
/// | `tresor` | Tresor-Seite, Tresor eingerichtet |
/// | `daten-ohne-kennung` | „Daten und KI“ in einem Build ohne Claude-Kennung: Schalter aus, ehrlicher Hinweis |
/// | `ueber-scotty` / `ueber-scotty-unten` | Ich › Über Scotty, oben bzw. unten (Eingebundene Software, Kontakt) |
/// | `willkommen` | Willkommen wie beim ersten Start; „Einrichten“ führt durch Ziele, Supplements, Geräte, Plan |
@MainActor
enum UebersichtDemo {
    /// Alle Ziele der Übersicht (ohne Endungen wie `-unten`, `-ohne-band`, `-leer`).
    static let bekannt: Set<String> = [
        "uebersicht", "heute", "verlauf", "training", "eintraege", "verlauf-3monate", "uebung-detail", "uebung-koerper",
        "uebung-beine", "einheit", "eintrag", "eintrag-essen", "foto", "einstellungen", "heute-alt", "training-frei",
        "eintrag-text", "puls", "schlaf", "energie", "muskeln", "koppeln", "analysen", "koerper", "essen", "essen-verlauf",
        "ich", "start", "story", "abnehmen", "essen-abnehmen", "start-koerper", "start-ergebnis", "koerper-verlauf",
        "einheit-uebung", "wecker", "wecker-neu", "wecker-aendern", "statusbild", "statusbild-neu", "statusbild-kamera",
        "labor", "labor-neu", "labor-pruefen", "labor-wert", "wochen", "plan", "plan-ergebnis", "plan-vorschlag",
        "plan-woche", "mahlzeit", "heute-claude", "claude-durchsicht", "nachschlag", "plan-fragen", "plan-anpassen",
        "daten", "daten-health", "tresor", "willkommen", "band", "band-fehler", "ueber-scotty", "daten-ohne-kennung",
        "heute-abend", "supplements", "supplements-pause", "essen-pause", "aussetzen", "muskeln-uhr",
        "supplements-spaet", "supplements-morgen",
    ]

    /// Kennt die Übersicht dieses Ziel? Gleiche Endungen wie in `ausfuehren`.
    static func kennt(_ ziel: String) -> Bool {
        if ziel.hasSuffix("-leer") {
            let name = String(ziel.dropLast(5))
            return Navigation.UebersichtBereich(rawValue: name) != nil || name == "eintraege" || name == "verlauf"
        }
        var z = ziel
        for endung in ["-ohne-health", "-ohne-band"] where z.hasSuffix(endung) { z = String(z.dropLast(endung.count)) }
        if z == "heute-mitte" || z == "einstellungen-mitte" { z = String(z.dropLast("-mitte".count)) }
        if z.hasSuffix("-unten") { z = String(z.dropLast(6)) }
        return bekannt.contains(z)
    }

    static let trainingHeuteId = "0f6c2d7e-1a2b-4c3d-8e9f-000000000005"
    static let essenHeuteId = "0f6c2d7e-1a2b-4c3d-8e9f-000000000004"
    /// „Nur Text“ von heute Nachmittag (ohne Foto).
    static let textGesternId = "0f6c2d7e-1a2b-4c3d-8e9f-000000000112"

    /// Text-Eintrag ohne Foto (Vertrag 1.1) für Liste und Detail.
    static func textEintrag(jetzt: Date, kalender: Calendar = .current) -> Eintrag {
        let zeit = DemoDaten.heute(16, 30, jetzt: jetzt, kalender: kalender)
        return Eintrag(id: textGesternId, revision: 1, aufgenommen: zeit, geaendert: zeit.addingTimeInterval(2 * 3600),
                       artVermutung: .sonstiges, artQuelle: .geraet,
                       notiz: "Nachmittags noch ein Proteinriegel, vergessen zu fotografieren",
                       mitFoto: false)
    }

    /// Führt ein Übersichts-Ziel aus. `false`, wenn das Ziel nicht zur Übersicht gehört.
    static func ausfuehren(_ ziel: String, kern: ScottyKern, navigation: Navigation) async -> Bool {
        let z = UebersichtZustand.shared
        func bereich(_ b: Navigation.UebersichtBereich) { navigation.anfordern(.uebersicht(b)) }

        if ziel.hasSuffix("-leer") {
            let name = String(ziel.dropLast(5))
            // Einträge und Verlauf sind keine eigenen Bereiche mehr, sondern liegen unter Heute bzw. Körper.
            guard let b = Navigation.UebersichtBereich(rawValue: name)
                    ?? (name == "eintraege" ? .heute : name == "verlauf" ? .koerper : nil) else { return false }
            kern.einstellungen.studio = nil
            bereich(b)
            if name == "eintraege" { z.heutePfad = [.eintraege] }
            if name == "verlauf" { z.koerperVerlauf = true }
            return true
        }

        var ziel = ziel
        // „-ohne-health“: Apple Health nicht verbunden (setzt der Kern), sonst wie das Ziel davor.
        if ziel.hasSuffix("-ohne-health") { ziel = String(ziel.dropLast("-ohne-health".count)) }
        // „-ohne-band“: kein Polar Loop gekoppelt (setzt der Kern), sonst wie das Ziel davor.
        if ziel.hasSuffix("-ohne-band") { ziel = String(ziel.dropLast("-ohne-band".count)) }
        if ziel == "heute-mitte" || ziel == "einstellungen-mitte" {
            z.demoMitte = true
            ziel = String(ziel.dropLast("-mitte".count))
        }
        if ziel.hasSuffix("-unten") {
            z.demoUnten = true
            ziel = String(ziel.dropLast(6))
        }
        guard Self.bekannt.contains(ziel) else { return false }

        await anreichern(kern: kern, variante: ziel)
        // Die Demo behält ihre Einstellungen zwischen zwei Starts: ein Profil vom letzten Lauf erst weg.
        if !ziel.hasPrefix("start") { kern.einstellungen.profil = Profil() }

        switch ziel {
        case "uebersicht", "heute", "heute-alt", "heute-abend": bereich(.heute)
        case "verlauf":
            bereich(.koerper)
            z.koerperVerlauf = true
        case "verlauf-3monate":
            z.zeitraum = .dreiMonate
            bereich(.koerper)
            z.koerperVerlauf = true
        case "training", "training-frei": bereich(.training)
        case "eintraege":
            bereich(.heute)
            z.heutePfad = [.eintraege]
        case "uebung-detail":
            bereich(.training)
            z.trainingPfad = [.uebung("Bankdrücken")]
        case "uebung-koerper":
            bereich(.training)
            z.trainingPfad = [.uebung("Klimmzüge")]
        case "uebung-beine":
            bereich(.training)
            z.trainingPfad = [.uebung("Kniebeuge")]
        case "einheit":
            bereich(.training)
            if let e = kern.standLeser.stand?.training.einheiten.max(by: { $0.datum < $1.datum }) {
                z.trainingPfad = [.einheit(e.id)]
            }
        case "eintrag":
            bereich(.heute)
            z.heutePfad = [.eintraege, .eintrag(trainingHeuteId)]
        case "eintrag-essen":
            bereich(.heute)
            z.heutePfad = [.eintraege, .eintrag(essenHeuteId)]
        case "eintrag-text":
            bereich(.heute)
            z.heutePfad = [.eintraege, .eintrag(textGesternId)]
        case "foto":
            bereich(.heute)
            z.heutePfad = [.eintraege, .eintrag(essenHeuteId)]
            await uebersichtSteht()
            try? await Task.sleep(for: .milliseconds(600))
            z.vollbildFoto = essenHeuteId
        case "puls":
            bereich(.heute)
            // Erst abgleichen lassen, damit Tagesverlauf und letzte Nacht stehen.
            for _ in 0..<60 where kern.band.abgeglichenUm == nil { try? await Task.sleep(for: .milliseconds(50)) }
            z.heutePfad = [.puls]
        case "schlaf":
            bereich(.heute)
            for _ in 0..<60 where kern.band.abgeglichenUm == nil { try? await Task.sleep(for: .milliseconds(50)) }
            z.heutePfad = [.schlaf]
        case "analysen":
            bereich(.heute)
            for _ in 0..<60 where kern.band.abgeglichenUm == nil { try? await Task.sleep(for: .milliseconds(50)) }
            z.heutePfad = [.analysen]
        case "muskeln", "muskeln-uhr":
            bereich(.training)
            z.trainingPfad = [.muskeln]
        case "energie":
            bereich(.heute)
            for _ in 0..<60 where kern.band.abgeglichenUm == nil { try? await Task.sleep(for: .milliseconds(50)) }
            // Zwei Beispiel-Rückmeldungen (die Demo hat eigene UserDefaults, Reste vom letzten Lauf erst weg).
            for m in kern.befinden.marken { kern.befinden.loesche(m) }
            if let wach = kern.band.nachtVonHeute()?.schlafBis {
                kern.befinden.merke(.muede, jetzt: wach.addingTimeInterval(600))
                kern.befinden.merke(.energie, jetzt: max(wach.addingTimeInterval(1800), Zeitgeber.jetzt.addingTimeInterval(-900)))
            }
            z.heutePfad = [.energie]
        case "koppeln":
            bereich(.heute)
            await uebersichtSteht()
            z.bandKoppelnOffen = true
        case "einstellungen":
            bereich(.heute)
            await uebersichtSteht()
            z.einstellungenOffen = true
        case "koerper":
            bereich(.koerper)
            for _ in 0..<60 where kern.band.abgeglichenUm == nil { try? await Task.sleep(for: .milliseconds(50)) }
        case "essen": bereich(.essen)
        case "essen-pause", "aussetzen":
            // F16: Kreatin ist genommen, Magnesium (ab 20 Uhr) noch offen; heute ausgesetzt bzw. gerade „Aussetzen …“.
            supplementeEinrichten(kern)
            if ziel == "essen-pause" {
                kern.einstellungen.supplementPause = SupplementPause(bisTag: VertragsZeit.tagText(Zeitgeber.jetzt))
            }
            bereich(.essen)
            if ziel == "aussetzen" {
                await uebersichtSteht()
                z.supplementPauseFragen = true
            }
        case "supplements", "supplements-pause", "supplements-spaet", "supplements-morgen":
            supplementeEinrichten(kern)
            let jetzt = Zeitgeber.jetzt, kalender = Calendar.current
            if ziel == "supplements-pause", let drei = SupplementPause.auswahl(jetzt: jetzt, kalender: kalender)
                .first(where: { $0.titel == "3 Tage" }) {
                kern.einstellungen.supplementPause = SupplementPause(bisTag: drei.bisTag)
            }
            // Wie nach den Abend-Knöpfen der Mitteilung (Entscheid 4.12.).
            if ziel == "supplements-spaet" {
                kern.einstellungen.supplementPause = SupplementPause(spaeterAb: SupplementPause.um21(jetzt: jetzt,
                                                                                                    kalender: kalender))
            }
            if ziel == "supplements-morgen" {
                kern.einstellungen.supplementPause = SupplementPause(
                    bisTag: VertragsZeit.tagText(jetzt, kalender: kalender),
                    frueh: SupplementPause.morgenFrueh(jetzt: jetzt, kalender: kalender), fruehNamen: ["Magnesium"])
            }
            bereich(.heute)
            await uebersichtSteht()
            z.einstellungenOffen = true
            try? await Task.sleep(for: .milliseconds(700))
            z.demoSupplementeOffen = true
        case "essen-verlauf":
            bereich(.essen)
            z.essenVerlauf = true
        case "ich":
            bereich(.heute)
            await uebersichtSteht()
            z.einstellungenOffen = true
        case "einheit-uebung":
            bereich(.training)
            if let e = kern.standLeser.stand?.training.einheiten.max(by: { $0.datum < $1.datum }),
               let b = Tagebuch.bloecke(e, kalender: kern.band.kalender).first {
                // Beispiel-Pulskurve für diesen Block: fünf Sätze als fünf Spitzen, ein Wert je Sekunde.
                if let von = b.beginn {
                    let werte = (0..<840).map { s -> Int in
                        let phase = Double(s % 168) / 168
                        let spitze = phase < 0.3 ? phase / 0.3 : max(0, 1 - (phase - 0.3) / 0.7)
                        return 112 + Int(46 * spitze) + s / 60
                    }
                    let kurve = BandSekunden(von: von, sekundenJeWert: 1, werte: werte)
                    let ordner = kern.ort.bandDatei.deletingLastPathComponent().appendingPathComponent("band_sekunden", isDirectory: true)
                    if let d = try? JSONFormat.kodierer(.knapp).encode(kurve) {
                        try? Dateien.schreibeAtomar(d, nach: ordner.appendingPathComponent(kurve.dateiname(zone: kern.band.kalender.timeZone)))
                    }
                }
                z.trainingPfad = [.einheit(e.id), .block(einheit: e.id, block: b.id)]
            }
        case "wecker", "wecker-neu", "wecker-aendern":
            bereich(.koerper)
            for _ in 0..<60 where kern.band.abgeglichenUm == nil { try? await Task.sleep(for: .milliseconds(50)) }
            if ziel != "wecker-neu" {
                kern.wecker.wecker = [Wecker(minuten: 5 * 60 + 45, tage: [2, 4, 6], name: "Training"),
                                      Wecker(minuten: 9 * 60, tage: [1, 7], an: false, name: "Wochenende")]
                let k = Calendar.current
                let heute = k.startOfDay(for: Zeitgeber.jetzt)
                kern.wecker.setzeNaechte((0..<6).compactMap { i -> AufwachNacht? in
                    guard let tag = k.date(byAdding: .day, value: -i, to: heute) else { return nil }
                    let weckzeit = WeckerRechnung.weckzeit(am: tag, wecker: kern.wecker.wecker, kalender: k)
                    let wach = weckzeit.map { $0.addingTimeInterval(i == 2 ? -22 * 60 : 60) }
                        ?? tag.addingTimeInterval(Double(7 * 60 + 40 + i * 9) * 60)
                    return AufwachNacht(datum: VertragsZeit.tagText(tag), aufgewacht: wach, weckzeit: weckzeit,
                                        art: WeckerRechnung.aufwachart(aufgewacht: wach, weckzeit: weckzeit))
                })
            } else {
                kern.wecker.wecker = []
                kern.wecker.setzeNaechte([])
            }
            z.koerperPfad = [.wecker]
        case "statusbild", "statusbild-neu", "statusbild-kamera":
            bereich(.koerper)
            for b in kern.statusbilder.bilder { kern.statusbilder.loeschen(b) }
            if ziel != "statusbild-neu" {
                // Neun Beispielbilder über acht Wochen.
                for i in 0..<9 {
                    let zeit = Calendar.current.date(byAdding: .day, value: -(8 - i) * 7, to: Zeitgeber.jetzt) ?? Zeitgeber.jetzt
                    _ = try? kern.statusbilder.speichern(StatusbildForm.beispiel(nummer: i), zeit: zeit.addingTimeInterval(-3600))
                }
            }
            z.koerperPfad = [.statusbilder]
        case "labor", "labor-neu", "labor-pruefen", "labor-wert":
            bereich(.koerper)
            if ziel == "labor-neu" || ziel == "labor-pruefen" {
                kern.labor.setze([])
            } else {
                // Zwei Befunde: der Beispieltext von heute und ein älterer mit etwas anderen Werten.
                let neu = LaborLeser.lies(LaborErkennung.beispiel)
                let alt = neu.map { w -> Laborwert in
                    var w = w
                    w.wert = (w.wert * (w.kennung == "ferritin" ? 1.5 : (w.kennung == "vitamin_d" ? 1.6 : 0.96)) * 100).rounded() / 100
                    return w
                }
                kern.labor.setze([Befund(datum: "2026-11-20", werte: neu), Befund(datum: "2026-05-12", werte: alt)])
            }
            z.koerperPfad = [.labor]
        case "plan", "plan-fragen":
            bereich(.training)
            await uebersichtSteht()
            if ziel == "plan-fragen" { z.demoUnten = true }
            z.planEinrichtung = true
            z.planOffen = true
        case "plan-anpassen":
            await kern.planErstellen(TrainingsWunsch(proWoche: 4), mitClaude: false)
            kern.einstellungen.trainingstage.insert(Calendar.current.component(.weekday, from: Zeitgeber.jetzt))
            kern.einstellungen.trainingsbeginnMinuten = 23 * 60 + 50
            bereich(.training)
            await uebersichtSteht()
            try? await Task.sleep(for: .milliseconds(200))
            if let tag = kern.vorschlagsTag(), let v = kern.vorschlag(fuer: tag) { z.demoAnpassen = v }
        case "willkommen":
            bereich(.heute)
            await uebersichtSteht()
            z.willkommenOffen = true
        case "daten", "daten-health", "tresor", ClaudeKontrolle.demoOhneKennung:
            bereich(.heute)
            // Ohne Kennung kein Claude-Dienst: der Hinweis kommt aus `ClaudeZugang` (Demo-Ziel zählt als „ohne Kennung“).
            if ziel != ClaudeKontrolle.demoOhneKennung { DemoMahlzeit.claudeAn(kern) }
            if ziel == "daten-health" { kern.einstellungen.healthSchreiben = true }
            if ziel == "tresor" {
                kern.einstellungen.tresorZugestimmt = true
                kern.einstellungen.betriebsart = .tresor
                kern.tresorZuletzt = Zeitgeber.jetzt.addingTimeInterval(-18 * 60)
            }
            z.demoTresorOffen = ziel == "tresor"   // „Daten und KI“ schlägt den Tresor dann selbst auf
            await uebersichtSteht()
            z.einstellungenOffen = true
            try? await Task.sleep(for: .milliseconds(700))
            z.demoDatenOffen = true
        case "ueber-scotty":
            bereich(.heute)
            await uebersichtSteht()
            z.einstellungenOffen = true
            try? await Task.sleep(for: .milliseconds(700))
            z.demoUeberOffen = true
        case "band", "band-fehler":
            // Ich › Polar Loop: nach „Größe aufs Band schreiben“ (F33); `band-unten` nach „Nach Update suchen“ (F34).
            bereich(.heute)
            for _ in 0..<60 where kern.band.abgeglichenUm == nil { try? await Task.sleep(for: .milliseconds(50)) }
            if z.demoUnten {
                await kern.band.firmwarePruefen()
            } else if let k = kern.band.koerper {
                if ziel == "band" {
                    await kern.band.koerperSchreiben(groesseCm: k.groesseCm + 1, gewichtKg: k.gewichtKg)
                } else {
                    kern.band.koerperMeldung = .koerper(ok: false, groesseCm: k.groesseCm + 1)
                }
            }
            await uebersichtSteht()
            z.einstellungenOffen = true
            try? await Task.sleep(for: .milliseconds(700))
            z.demoBandOffen = true
        case "mahlzeit":
            bereich(.heute)
            z.heutePfad = [.mahlzeit(DemoMahlzeit.ids)]
        case "heute-claude":
            bereich(.heute)
        case "claude-durchsicht", "nachschlag":
            bereich(.heute)
            await uebersichtSteht()
            z.durchsicht = ziel == "nachschlag" ? [DemoMahlzeit.nachschlagId] : DemoMahlzeit.unsicher
        case "plan-ergebnis":
            await kern.planErstellen(TrainingsWunsch(proWoche: 3), mitClaude: false)
            bereich(.training)
            await uebersichtSteht()
            z.planOffen = true
        case "plan-vorschlag":
            await kern.planErstellen(TrainingsWunsch(proWoche: 4), mitClaude: false)
            // Heute als Trainingstag, damit der Vorschlag zu jeder Uhrzeit erscheint.
            kern.einstellungen.trainingstage.insert(Calendar.current.component(.weekday, from: Zeitgeber.jetzt))
            kern.einstellungen.trainingsbeginnMinuten = 23 * 60 + 50
            bereich(.training)
        case "plan-woche":
            await kern.planErstellen(TrainingsWunsch(proWoche: 2, festeTage: false), mitClaude: false)
            bereich(.training)
            await uebersichtSteht()
            z.wocheOffen = true
        case "wochen":
            bereich(.heute)
            await uebersichtSteht()
            z.wochenOffen = true
        case "koerper-verlauf":
            bereich(.koerper)
            z.koerperVerlauf = true
        case "start", "start-koerper", "start-ergebnis":
            bereich(.heute)
            await uebersichtSteht()
            z.startOffen = true
        case "story":
            bereich(.heute)
            // Beide Nebenziele gewählt und zwei „sehr müde“ nach den kürzesten Nächten der letzten Woche: So zeigt der
            // Rückblick die Karten „Besser schlafen“ und „Mehr Energie“ (Stufe 4).
            for _ in 0..<60 where kern.band.abgeglichenUm == nil { try? await Task.sleep(for: .milliseconds(50)) }
            var p = kern.einstellungen.profil
            p.nebenziele.formUnion([.energie, .schlaf])
            kern.setzeProfil(p)
            for m in kern.befinden.marken { kern.befinden.loesche(m) }
            let k = kern.band.kalender
            let woche = Set(WochenKarten.tage(ab: WochenKarten.montagDerLetztenWoche(jetzt: Zeitgeber.jetzt, kalender: k), kalender: k))
            let kurz = kern.band.tage.filter { woche.contains($0.datum) && ($0.schlafMin ?? 0) > 0 }
                .sorted { ($0.schlafMin ?? 0) < ($1.schlafMin ?? 0) }.prefix(2)
            for n in kurz {
                if let wach = n.schlafBis { kern.befinden.merke(.muede, jetzt: wach.addingTimeInterval(5 * 3600)) }
            }
            await uebersichtSteht()
            z.storyOffen = true
        case "abnehmen", "essen-abnehmen":
            // Jemand anderes mit dem Ziel Abnehmen: Kalorien werden zur Obergrenze.
            kern.setzeProfil(Profil(name: "Mia", hauptziel: .abnehmen, nebenziele: [.energie], groesseCm: 168, gewichtKg: 68,
                                    geburtsjahr: 1996, geschlecht: .weiblich, eingerichtet: Zeitgeber.jetzt))
            bereich(ziel == "abnehmen" ? .heute : .essen)
        default: break
        }
        return true
    }

    /// Wartet, bis die Übersicht auf dem Bildschirm steht (höchstens 10 s), dann den Übergang (0,4 s). Vorher wartete
    /// jedes Ziel fest 0,4 s ab dem Wechsel; unter Last öffneten Blätter so zu früh (F25).
    /// Zwei Supplements wie nach der Einrichtung: Kreatin morgens, Magnesium abends; ohne Pause.
    static func supplementeEinrichten(_ kern: ScottyKern) {
        kern.einstellungen.supplements = [SupplementKatalog.neu("Kreatin", stuendlich: true),
                                          SupplementKatalog.neu("Magnesium", stuendlich: true)]
        kern.einstellungen.supplementPause = SupplementPause()
    }

    static func uebersichtSteht() async {
        for _ in 0..<200 where !UebersichtZustand.shared.sichtbar { try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .milliseconds(400))
    }

    /// Ersetzt den Kern-Demo-Stand durch einen reicheren und legt ältere Einträge an.
    static func anreichern(kern: ScottyKern, variante: String, jetzt: Date = Zeitgeber.jetzt) async {
        let extra = weitereEintraege(jetzt: jetzt)
        for e in extra where kern.speicher.eintrag(e.id) == nil {
            let jpeg = Beispielfotos.jpeg(e.art, variante: e.variante)
            let eintrag = Eintrag(id: e.id, revision: 1, aufgenommen: e.zeit, geaendert: e.zeit, artVermutung: e.art,
                                  artQuelle: .geraet, notiz: e.notiz, imStudio: e.imStudio, training: e.training)
            try? kern.speicher.uebernehme(eintrag, jpeg: jpeg)
        }
        let text = textEintrag(jetzt: jetzt)
        if kern.speicher.eintrag(text.id) == nil { try? kern.speicher.uebernehmeText(text) }
        kern.einstellungen.studio = StudioPunkt(breite: 48.14, laenge: 11.58,
                                                gemerktAm: jetzt.addingTimeInterval(-12 * 86_400))

        // Waage: Körperwerte zu den Gewichten des Stands (gleiche Formel), die letzten zwei Wochen täglich.
        if kern.waage.messungen.isEmpty {
            for minus in stride(from: 88, through: 0, by: -1) where minus < 14 || minus % 2 == 0 {
                guard let tag = Calendar.current.date(byAdding: .day, value: -minus, to: jetzt),
                      let zeit = Calendar.current.date(bySettingHour: 6, minute: 50, second: 0, of: tag), zeit <= jetzt else { continue }
                let kg = minus == 0 ? 77.0 : 79.2 - Double(88 - minus) * 0.025 + 0.25 * sin(Double(minus) / 2.0)
                let lauf = Double(88 - minus)
                kern.waage.aufnehmen(WaagenErgebnis(
                    zeit: zeit, gewichtKg: (kg * 10).rounded() / 10,
                    koerperfettWaage: ((17.8 - lauf * 0.02 + 0.3 * sin(Double(minus) * 1.3)) * 10).rounded() / 10,
                    skelettmuskelProzent: ((44.6 + lauf * 0.015 + 0.2 * cos(Double(minus) * 0.9)) * 10).rounded() / 10,
                    viszeralfett: 5))
            }
        }

        var s = stand(jetzt: jetzt)
        if variante == "heute-alt", var h = s.heute {
            let gestern = Calendar.current.date(byAdding: .day, value: -1, to: jetzt) ?? jetzt
            h.datum = VertragsZeit.tagText(gestern)
            s.heute = h
            s.erzeugt = Calendar.current.date(bySettingHour: 21, minute: 58, second: 0, of: gestern)
        }
        if variante == "training-frei" { s.training.planHeute = nil }
        if variante == "muskeln-uhr", let von = Calendar.current.date(byAdding: .hour, value: -20, to: jetzt) {
            // F12: ein Lauf der Apple Watch, 45 Minuten, gestern Abend (so wie die Zentrale ihn aus Health übernimmt).
            let lauf = UhrTraining(von: von, bis: von.addingTimeInterval(45 * 60), art: "Laufen", quelle: "Apple Watch",
                                   quelleKennung: "com.apple.health")
            s.training.einheiten = UhrRechnung.einheiten(s.training.einheiten, mit: [lauf], ab: "",
                                                         tag: { VertragsZeit.tagText($0) }, uhrzeit: { Formate.uhrzeit($0) })
        }
        if variante == "heute-abend" {
            // F32: Der Abendbericht von 20:30 steht auf „Heute“, so wie er in der Mitteilung stand.
            let tag = VertragsZeit.tagText(jetzt)
            let zeit = Calendar.current.date(bySettingHour: ErinnerungsPlan.abendberichtStunde,
                                             minute: ErinnerungsPlan.abendberichtMinute, second: 0, of: jetzt) ?? jetzt
            let lage = ErinnerungsLage.bauen(stand: s, eintraege: kern.speicher.eintraege, jetzt: jetzt)
            kern.abendberichte[tag] = .init(tag: tag, zeit: zeit, text: ErinnerungsPlan.abendberichtErsatztext(lage))
        }
        if ["mahlzeit", "heute-claude", "claude-durchsicht", "nachschlag"].contains(variante) {
            DemoMahlzeit.claudeAn(kern)
            DemoMahlzeit.einrichten(kern: kern, jetzt: jetzt)
            s = DemoMahlzeit.stand(s, jetzt: jetzt)
        }
        guard let daten = try? JSONFormat.kodierer(.vertrag).encode(s) else { return }
        try? Dateien.schreibeAtomar(daten, nach: kern.ort.standDatei)
        for _ in 0..<40 {
            await kern.standLeser.neuLaden()
            if let g = kern.standLeser.stand, g.training == s.training, g.heute?.datum == s.heute?.datum { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    // MARK: Daten

    struct Uebung {
        var name: String
        var gruppe: String
        var start: Double
        var schritt: Double
        var wdh: Int
        var koerper: Bool
    }

    static let einheitenFolge: [(titel: String, uebungen: [Uebung])] = [
        ("Brust", [Uebung(name: "Bankdrücken", gruppe: "Brust", start: 42.5, schritt: 2.5, wdh: 8, koerper: false),
                   Uebung(name: "Schrägbankdrücken", gruppe: "Brust", start: 30, schritt: 2.5, wdh: 10, koerper: false),
                   Uebung(name: "Dips", gruppe: "Brust", start: 0, schritt: 0, wdh: 8, koerper: true)]),
        ("Rücken", [Uebung(name: "Klimmzüge", gruppe: "Rücken", start: 0, schritt: 0, wdh: 4, koerper: true),
                    Uebung(name: "Rudern am Kabel", gruppe: "Rücken", start: 45, schritt: 2.5, wdh: 10, koerper: false),
                    Uebung(name: "Bizepscurls", gruppe: "Arme", start: 12, schritt: 1, wdh: 10, koerper: false)]),
        ("Beine und Schultern", [Uebung(name: "Kniebeuge", gruppe: "Beine", start: 60, schritt: 2.5, wdh: 8, koerper: false),
                                 Uebung(name: "Beinpresse", gruppe: "Beine", start: 100, schritt: 5, wdh: 10, koerper: false),
                                 Uebung(name: "Schulterdrücken", gruppe: "Schultern", start: 14, schritt: 1, wdh: 10, koerper: false)]),
    ]

    /// Sätze einer Einheit: n-te Einheit dieser Übung (0 = älteste).
    static func saetze(_ u: Uebung, n: Int) -> [Satz] {
        if u.koerper {
            let w = u.wdh + n / 2
            return (0..<5).map { i in Satz(gewichtKg: 0, wiederholungen: max(1, w - (i >= 3 ? 1 : 0) - (i == 4 ? 1 : 0))) }
        }
        let g = u.start + Double(n / 2) * u.schritt
        let schwer = n % 2 == 0   // erste Einheit auf neuem Gewicht: letzte Sätze etwas weniger
        return (0..<5).map { i in
            Satz(gewichtKg: g, wiederholungen: u.wdh - (schwer && i >= 3 ? (i == 4 ? 2 : 1) : 0))
        }
    }

    /// Reicher Beispiel-Stand nach Vertrag.
    static func stand(jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> Stand {
        var s = DemoDaten.stand(jetzt: jetzt, kalender: kalender)
        let heute = kalender.startOfDay(for: jetzt)
        // Trainingstage Mo/Mi/Fr der letzten 8 Wochen, ohne heute, älteste zuerst.
        let tage: [Date] = (1...56).compactMap { m in
            guard let d = kalender.date(byAdding: .day, value: -m, to: heute) else { return nil }
            return [2, 4, 6].contains(kalender.component(.weekday, from: d)) ? d : nil
        }.reversed()

        var verlauf: [String: [VerlaufsPunkt]] = [:]
        var letzte: [String: LetzteEinheit] = [:]
        var zaehler: [String: Int] = [:]
        var einheiten: [Einheit] = []
        // Die letzte Einheit vor heute soll „Beine und Schultern“ sein (heute ist Brust geplant).
        let versatz = (3 - tage.count % 3) % 3
        for (i, tag) in tage.enumerated() {
            let folge = einheitenFolge[(i + versatz) % 3]
            let datum = VertragsZeit.tagText(tag)
            var eu: [EinheitsUebung] = []
            for u in folge.uebungen {
                let n = zaehler[u.name, default: 0]
                zaehler[u.name] = n + 1
                let ss = saetze(u, n: n)
                let bestes = ss.compactMap(\.gewichtKg).max() ?? 0
                let besteW = ss.filter { $0.gewichtKg == bestes }.map(\.wiederholungen).max()
                verlauf[u.name, default: []].append(VerlaufsPunkt(datum: datum, bestesGewichtKg: bestes, besteWiederholungen: besteW,
                                                                  volumenKg: ss.volumenKg))
                letzte[u.name] = LetzteEinheit(datum: datum, saetze: ss)
                // Uhrzeit je Übung (06:40, dann alle 14 Minuten), damit Blöcke einen Zeitraum für den Puls haben.
                let minuten = 6 * 60 + 40 + 14 * eu.count
                eu.append(EinheitsUebung(uebung: u.name, saetze: ss, uhrzeit: String(format: "%02d:%02d", minuten / 60, minuten % 60)))
            }
            einheiten.append(Einheit(datum: datum, titel: folge.titel, uebungen: eu))
        }
        s.training.uebungen = einheitenFolge.flatMap(\.uebungen).map { u in
            UebungsStand(uebung: u.name, muskelgruppe: u.gruppe, letzte: letzte[u.name], verlauf: verlauf[u.name] ?? [])
        }
        s.training.einheiten = Array(einheiten.suffix(10))
        let bank = letzte["Bankdrücken"]?.saetze.first?.gewichtKg ?? 50
        let schraeg = letzte["Schrägbankdrücken"]?.saetze.first?.gewichtKg ?? 35
        s.training.planHeute = TagesPlan(
            titel: "Brust",
            hinweis: "Bankdrücken: versuch \(Zahlformat.gewicht(bank + 2.5)) kg. Bei den Dips langsam runter, das hilft beim Muscle-up.",
            uebungen: [PlanUebung(uebung: "Bankdrücken", saetze: 5, wiederholungen: 8, gewichtKg: bank + 2.5),
                       PlanUebung(uebung: "Schrägbankdrücken", saetze: 4, wiederholungen: 10, gewichtKg: schraeg + 2.5),
                       PlanUebung(uebung: "Dips", saetze: 4, wiederholungen: 12, gewichtKg: 0)])

        s.verarbeitet += weitereEintraege(jetzt: jetzt).compactMap { e in
            e.ergebnis.map { Verarbeitet(id: e.id, revision: 1, art: e.art, ergebnis: $0) }
        }
        s.training.katalog = demoKatalog
        s.verarbeitet.append(Verarbeitet(id: textGesternId, revision: 1, art: .essen,
                                         ergebnis: "Proteinriegel · 210 kcal · 20 g Eiweiß"))
        return s
    }

    /// Beispiel-Katalog (Vertrag 1.3), Auszug wie am Mac.
    static let demoKatalog: [KatalogUebung] = {
        func k(_ u: String, _ m: String, _ g: KatalogUebung.Geraet?, _ tag: String?, _ schritt: Double?, _ w: Int?, _ kg: Double?,
               _ q: String) -> KatalogUebung {
            KatalogUebung(uebung: u, muskelgruppe: m, geraet: g, tag: tag, schrittKg: schritt,
                          vorschlag: .init(saetze: 5, wiederholungen: w, gewichtKg: kg, quelle: q))
        }
        var bank = k("Bankdrücken", "Brust", .langhantel, "mo", 2.5, 8, 52.5, "letztes_mal")
        bank.muskelnHaupt = ["brust", "schulter_vorn"]
        bank.muskelnNeben = ["trizeps"]
        bank.tipps = ["Schulterblätter nach hinten unten ziehen und auf der Bank halten.",
                      "Füße fest auf den Boden, Po bleibt auf der Bank.",
                      "Stange kontrolliert zur unteren Brust senken, Ellbogen etwa 45 bis 70 Grad vom Körper."]
        bank.film = "bankdruecken"
        bank.fehler = ["Stange von der Brust abprallen lassen.",
                       "Po hebt beim Drücken von der Bank ab.",
                       "Ellbogen im rechten Winkel nach außen gestellt."]
        var klimm = k("Klimmzüge", "Rücken", .koerper, "fr", 0, 5, 0, "letztes_mal")
        klimm.muskelnHaupt = ["lat"]
        klimm.muskelnNeben = ["bizeps", "armbeuger", "schulter_hinten", "unterarme", "oberer_ruecken"]
        klimm.film = "klimmzug"
        var beuge = k("Kniebeuge", "Beine", .langhantel, "mi", 2.5, 8, 70, "letztes_mal")
        beuge.muskelnHaupt = ["quadrizeps", "gesaess", "adduktoren", "unterer_ruecken"]
        beuge.muskelnNeben = ["waden"]   // ohne Film: zeigt den Platzhalter
        return [
            k("Hammer-Curls", "Arme", .kurzhantel, "fr", 1, 10, 7.5, "schaetzung"),
            k("Kabel-Curls", "Arme", .kabel, "fr", 2.25, 12, 14, "schaetzung"),
            k("Kurzhantel-Curls", "Arme", .kurzhantel, "fr", 1, 12, 5, "letztes_mal"),
            k("Trizepsdrücken am Kabel", "Arme", .kabel, "fr", 2.25, 12, 18, "letztes_mal"),
            k("Beinpresse", "Beine", .maschine, "mi", 5, 10, 120, "letztes_mal"),
            beuge,
            bank,
            k("Brustpresse", "Brust", .maschine, "mo", 7, 10, 39, "schaetzung"),
            klimm,
            k("Klimmzughilfe", "Rücken", .maschineUnterstuetzt, "fr", 7, 8, 25, "schaetzung"),
            k("Latziehen", "Rücken", .kabel, "fr", 7, 12, 39, "letztes_mal"),
            k("Rudern am Kabel", "Rücken", .kabel, "fr", 7, 10, 32, "letztes_mal"),
            k("Schulterdrücken Kurzhantel", "Schultern", .kurzhantel, "mi", 1, 10, 12, "schaetzung"),
        ]
    }()

    /// Ältere Einträge (gestern, vorgestern) und ein zweites Trainingsfoto von heute.
    static func weitereEintraege(jetzt: Date, kalender: Calendar = .current) -> [DemoDaten.DemoEintrag] {
        func zeit(_ minusTage: Int, _ h: Int, _ m: Int) -> Date {
            let tag = kalender.date(byAdding: .day, value: -minusTage, to: jetzt) ?? jetzt
            return kalender.date(bySettingHour: h, minute: m, second: 0, of: tag) ?? tag
        }
        func id(_ n: Int) -> String { String(format: "0f6c2d7e-1a2b-4c3d-8e9f-0000000001%02d", n) }
        let heute18 = DemoDaten.heute(18, 35, jetzt: jetzt, kalender: kalender)
        return [
            DemoDaten.DemoEintrag(id: id(1), art: .training, quelle: .geraet, zeit: heute18, notiz: "", imStudio: true,
                                  training: TrainingsAngabe(uebung: "Schrägbankdrücken", uebungQuelle: .plan,
                                                            saetze: Array(repeating: Satz(gewichtKg: 37.5, wiederholungen: 10), count: 4)),
                                  ergebnis: nil, variante: 1),
            DemoDaten.DemoEintrag(id: id(2), art: .waage, quelle: .geraet, zeit: zeit(1, 6, 48), notiz: "", imStudio: false,
                                  training: nil, ergebnis: "77,2 kg", variante: 0),
            DemoDaten.DemoEintrag(id: id(3), art: .essen, quelle: .geraet, zeit: zeit(1, 7, 45), notiz: "", imStudio: false,
                                  training: nil, ergebnis: "Haferflocken mit Skyr und Beeren · 430 kcal · 38 g Eiweiß", variante: 1),
            DemoDaten.DemoEintrag(id: id(4), art: .getraenk, quelle: .geraet, zeit: zeit(1, 10, 15), notiz: "", imStudio: false,
                                  training: nil, ergebnis: "Kaffee 250 ml · 95 mg Koffein", variante: 0),
            DemoDaten.DemoEintrag(id: id(5), art: .essen, quelle: .geraet, zeit: zeit(1, 13, 5), notiz: "Kantine, große Portion Reis",
                                  imStudio: false, training: nil,
                                  ergebnis: "Hähnchen, Reis, Brokkoli · 720 kcal · 58 g Eiweiß", variante: 0),
            DemoDaten.DemoEintrag(id: id(6), art: .supplement, quelle: .geraet, zeit: zeit(1, 13, 10), notiz: "", imStudio: false,
                                  training: nil, ergebnis: "Kreatin 5 g", variante: 0),
            DemoDaten.DemoEintrag(id: id(7), art: .essen, quelle: .geraet, zeit: zeit(1, 19, 30), notiz: "selbst gekocht",
                                  imStudio: false, training: nil,
                                  ergebnis: "Lachs, Kartoffeln, Salat · 810 kcal · 46 g Eiweiß", variante: 1),
            DemoDaten.DemoEintrag(id: id(8), art: .essen, quelle: .geraet, zeit: zeit(2, 12, 30), notiz: "", imStudio: false,
                                  training: nil, ergebnis: "Linsencurry mit Reis · 650 kcal · 27 g Eiweiß", variante: 0),
            DemoDaten.DemoEintrag(id: id(9), art: .training, quelle: .geraet, zeit: zeit(2, 18, 5), notiz: "letzter Satz war zäh",
                                  imStudio: true,
                                  training: TrainingsAngabe(uebung: "Kniebeuge", uebungQuelle: .aehnlichkeit,
                                                            saetze: [Satz(gewichtKg: 70, wiederholungen: 8), Satz(gewichtKg: 70, wiederholungen: 8),
                                                                     Satz(gewichtKg: 70, wiederholungen: 8), Satz(gewichtKg: 70, wiederholungen: 7),
                                                                     Satz(gewichtKg: 70, wiederholungen: 6)]),
                                  ergebnis: "Kniebeuge · 5 Sätze, bis 70 kg", variante: 0),
            DemoDaten.DemoEintrag(id: id(10), art: .training, quelle: .geraet, zeit: zeit(2, 18, 30), notiz: "", imStudio: true,
                                  training: TrainingsAngabe(uebung: "Beinpresse", uebungQuelle: .aehnlichkeit,
                                                            saetze: Array(repeating: Satz(gewichtKg: 120, wiederholungen: 10), count: 5)),
                                  ergebnis: "Beinpresse · 5 × 10 mit 120 kg", variante: 1),
            DemoDaten.DemoEintrag(id: id(11), art: .getraenk, quelle: .geraet, zeit: zeit(2, 19, 10), notiz: "Proteinshake mit Milch",
                                  imStudio: true, training: nil, ergebnis: "Proteinshake 400 ml · 280 kcal · 35 g Eiweiß",
                                  variante: 1),
        ]
    }
}
