import Foundation

// Spur A (2026-11-29): Eine andere Uhr über Apple Health (Amazfit über Zepp, Garmin, Apple Watch) ersetzt das Band.
// Was die Uhr nach Health schreibt, nutzt Scotty so, als käme es vom Polar Loop: Puls im Training und in der Nacht,
// Schlafphasen, Workouts. Hier steht nur die reine Logik (getestet in `UhrTests`); gelesen wird in `HealthKitQuelle`,
// zusammengeführt in `Gesundheit` und `ScottyKern+Uhr.swift`.

/// Ein Workout aus Apple Health.
public struct UhrTraining: Sendable, Hashable, Codable {
    public var von: Date
    public var bis: Date
    /// Art im Klartext: „Laufen“, „Radfahren“, „Krafttraining“ …
    public var art: String
    /// Woher es kommt, im Klartext: „Apple Watch“, „Zepp“, „Garmin Connect“ …
    public var quelle: String
    /// `sourceRevision.source.bundleIdentifier` (entscheidet über „stammt von Scotty“).
    public var quelleKennung: String
    public var kcal: Double?
    public var streckeMeter: Double?

    public init(von: Date, bis: Date, art: String, quelle: String, quelleKennung: String, kcal: Double? = nil,
                streckeMeter: Double? = nil) {
        self.von = von; self.bis = bis; self.art = art; self.quelle = quelle; self.quelleKennung = quelleKennung
        self.kcal = kcal; self.streckeMeter = streckeMeter
    }

    /// Dauer in ganzen Minuten (mindestens 1), gerundet für die Anzeige.
    public var dauerMin: Int { max(1, Int((bis.timeIntervalSince(von) / 60).rounded())) }
    /// Genaue Dauer in ganzen Sekunden (abgeschnitten): 19:59 bleibt unter 20 Minuten.
    public var dauerSek: Int { max(0, Int(bis.timeIntervalSince(von).rounded(.down))) }
}

/// Woher der Puls für einen Zeitraum kommt.
public enum PulsHerkunft: Sendable, Equatable {
    case band
    case health
}

public enum UhrRechnung {
    /// Alles, was Scotty selbst nach Health schreibt (App, Watch-App von Spur B), beginnt mit dieser Kennung.
    public static let scottyKennung = "de.jopfattheicher.scotty"
    /// Liegt in diesem Abstand vor Beginn bis nach Ende eines Workouts ein Scotty-Training, ist es dasselbe Training.
    public static let dopplungsFenster: TimeInterval = 15 * 60
    /// So viele Tage Puls (Fünf-Minuten-Mittel) liest Scotty für Nachtpuls und „Puls zuletzt“ – wie die Nachtkurven des Bandes.
    public static let pulsTage = BandRechnung.nachtPulsNaechte
    /// Größter Abstand zweier Pulsproben, zwischen denen Scotty die Kurve durchzieht. Im Workout misst die Apple Watch
    /// alle paar Sekunden, Zepp meist einmal je Minute; Lücken darüber (Watch im Alltag: alle paar Minuten) bleiben
    /// Lücken, statt eine Kurve vorzutäuschen.
    /// „Gehen“ unter dieser Dauer zählt nicht als Training (die Watch erkennt Spaziergänge von selbst).
    public static let kurzesGehen: TimeInterval = 20 * 60
    public static let kurvenLuecke: TimeInterval = 150

    // MARK: Workouts

    /// Stammt das Workout von Scotty selbst (iPhone oder Watch-App)?
    public static func istVonScotty(_ w: UhrTraining) -> Bool { w.quelleKennung.hasPrefix(scottyKennung) }

    /// Die Workouts, die als eigenes Training zählen. Verbindliche Regel gegen Dopplung (die Watch-App aus Spur B
    /// verlässt sich darauf):
    /// 1. Workouts mit Quelle `de.jopfattheicher.scotty…` überspringen – das Training steht schon als Eintrag da.
    /// 2. Workouts überspringen, in deren Zeitraum (±15 min) schon ein Scotty-Eintrag der Art Training liegt.
    /// `trainingsZeiten`: Aufnahmezeiten aller Scotty-Einträge der Art Training.
    public static func fremde(_ workouts: [UhrTraining], trainingsZeiten: [Date]) -> [UhrTraining] {
        workouts.filter { w in
            guard !istVonScotty(w) else { return false }
            // Automatisch erkannte Spaziergänge (kurz „Gehen“) sind kein Training.
            if w.art == "Gehen", w.bis.timeIntervalSince(w.von) < kurzesGehen { return false }
            let von = w.von.addingTimeInterval(-dopplungsFenster), bis = w.bis.addingTimeInterval(dopplungsFenster)
            return !trainingsZeiten.contains { $0 >= von && $0 <= bis }
        }
        .sorted { $0.von < $1.von }
    }

    /// Kalorien fremder Workouts je Kalendertag (Tag des Beginns).
    public static func kcalJeTag(_ workouts: [UhrTraining], kalender: Calendar) -> [String: Double] {
        var aus: [String: Double] = [:]
        for w in workouts where !istVonScotty(w) {
            guard let k = w.kcal, k > 0 else { continue }
            aus[VertragsZeit.tagText(w.von, zone: kalender.timeZone), default: 0] += k
        }
        return aus
    }

    /// Hängt fremde Workouts an `stand.json → training.einheiten` an: als Übung ohne Sätze (Name = Art, `uhrzeit`,
    /// `dauer_min`, `quelle`). Gibt es an dem Tag schon eine Scotty-Einheit, kommt das Workout dazu; sonst entsteht
    /// eine eigene Einheit mit der Art als Titel. Älteste zuerst, nur Tage ab `ab`.
    /// - Parameters:
    ///   - tag: Tag eines Zeitpunkts (in der Zentrale der Bio-Tag), `uhrzeit`: „HH:MM“.
    public static func einheiten(_ einheiten: [Einheit], mit workouts: [UhrTraining], ab: String,
                                 tag: (Date) -> String, uhrzeit: (Date) -> String) -> [Einheit] {
        guard !workouts.isEmpty else { return einheiten }
        var aus = einheiten
        for w in workouts.sorted(by: { $0.von < $1.von }) {
            let d = tag(w.von)
            guard d >= ab else { continue }
            let u = EinheitsUebung(uebung: w.art, saetze: [], uhrzeit: uhrzeit(w.von), dauerMin: w.dauerMin, quelle: w.quelle,
                                   dauerSek: w.dauerSek)
            if let i = aus.firstIndex(where: { $0.datum == d }) {
                // Gleiche Art zweimal am Tag (zwei Läufe): eigener Name, damit die Blöcke getrennt bleiben.
                var neu = u
                let gleiche = aus[i].uebungen.filter { $0.uebung == w.art || $0.uebung.hasPrefix(w.art + " (") }.count
                if gleiche > 0 { neu.uebung = "\(w.art) (\(gleiche + 1))" }
                aus[i].uebungen.append(neu)
            } else {
                aus.append(Einheit(datum: d, titel: w.art, uebungen: [u]))
            }
        }
        return aus.sorted { $0.datum < $1.datum }
    }

    // MARK: Puls

    /// Woher der Puls kommt: Hat das Band für den Zeitraum Werte, gilt das Band (genauer, Sekundenwerte). Sonst Apple
    /// Health, wenn verbunden – auch bei gekoppeltem Band (Band nicht getragen, Einheit schon vom Band gelöscht).
    public static func herkunft(bandHatWerte: Bool, healthVerbunden: Bool) -> PulsHerkunft? {
        if bandHatWerte { return .band }
        return healthVerbunden ? .health : nil
    }

    /// Macht aus einzelnen Pulsproben eine Kurve mit einem Wert je Sekunde (0 = keine Messung), wie die
    /// Sekundenkurve des Bandes (`BandSekunden`). Zwischen zwei Proben mit höchstens `kurvenLuecke` Abstand wird
    /// gerade verbunden; einzelne Proben stehen nur in ihrer Sekunde. `nil`, wenn nichts im Zeitraum liegt.
    public static func kurve(_ proben: [Messwert], von: Date, bis: Date) -> BandSekunden? {
        let n = Int(bis.timeIntervalSince(von))
        guard n > 0, n <= 12 * 3600 else { return nil }
        let p = proben.filter { $0.wert > 0 }.sorted { $0.zeit < $1.zeit }
        var werte = Array(repeating: 0, count: n)
        for (a, b) in zip(p, p.dropFirst()) {
            let abstand = b.zeit.timeIntervalSince(a.zeit)
            guard abstand > 0, abstand <= kurvenLuecke else { continue }
            let i0 = max(0, Int(a.zeit.timeIntervalSince(von).rounded(.up)))
            let i1 = min(n - 1, Int(b.zeit.timeIntervalSince(von).rounded(.down)))
            guard i0 <= i1 else { continue }
            for i in i0...i1 {
                let anteil = (von.addingTimeInterval(Double(i)).timeIntervalSince(a.zeit)) / abstand
                werte[i] = Int((a.wert + (b.wert - a.wert) * anteil).rounded())
            }
        }
        for x in p {
            let i = Int(x.zeit.timeIntervalSince(von).rounded(.down))
            if i >= 0, i < n, werte[i] == 0 { werte[i] = Int(x.wert.rounded()) }
        }
        guard werte.contains(where: { $0 > 0 }) else { return nil }
        return BandSekunden(von: von, sekundenJeWert: 1, werte: werte)
    }

    /// Pulsverlauf aus Health für einen Zeitraum, in derselben Form wie `Band.pulsVerlauf` (Sekundenwerte).
    /// `nil`, wenn weniger als 30 Sekunden gemessen sind.
    public static func verlauf(_ proben: [Messwert], von: Date, bis: Date) -> [Int]? {
        guard let k = kurve(proben, von: von, bis: bis), k.werte.filter({ $0 > 0 }).count >= 30 else { return nil }
        return k.werte
    }

    /// Puls je Runde eines Trainings aus Health-Proben (gleiche Rechnung wie beim Band).
    public static func pulsRunden(_ training: TrainingsAngabe, beginn: Date, proben: [Messwert]) -> [PulsRunde?] {
        let zeiten = BandRechnung.rundenZeiten(training)
        guard let fenster = rundenFenster(zeiten),
              let k = kurve(proben, von: fenster.von, bis: fenster.bis) else { return [] }
        let runden = BandRechnung.pulsRunden(zeiten: zeiten, kurven: [k], beginn: beginn)
        return runden.contains { $0 != nil } ? runden : []
    }

    /// Zeitraum, für den die Runden Puls brauchen: von kurz vor der ersten bis kurz nach der letzten Runde.
    public static func rundenFenster(_ zeiten: [Date?]) -> (von: Date, bis: Date)? {
        let z = zeiten.compactMap { $0 }
        guard let a = z.min(), let b = z.max() else { return nil }
        return (a.addingTimeInterval(-Double(BandRechnung.ersteRundeSekunden) - 60),
                b.addingTimeInterval(Double(BandRechnung.spitzeNachlaufSekunden) + 60))
    }

    // MARK: Schlaf

    /// Nächte aus Health in der Form des Bandes (`BandTag`, Tag = Aufwachtag): Dauer und Zeiten wie
    /// `GesundheitsRechnung.schlafNachTag`, Phasen (Tief, REM, Leicht, Wach) aus den Proben im Hauptschlaf,
    /// HRV aus dem Tagesmittel in Health, Nachtpuls als Mittel der Fünf-Minuten-Werte im Hauptschlaf.
    /// Eine Erholungsstufe gibt es ohne Band nicht.
    public static func naechte(_ roh: GesundheitsRohdaten, kalender: Calendar) -> [BandTag] {
        GesundheitsRechnung.schlafNachTag(roh.schlaf, kalender: kalender).map { datum, s in
            var t = BandTag(datum: datum)
            t.schlafMin = s.minuten
            t.schlafVon = s.von
            t.schlafBis = s.bis
            let phasen = phasenMinuten(roh.schlaf, von: s.von, bis: s.bis)
            if !phasen.isEmpty {
                t.tiefMin = phasen[.tief] ?? 0
                t.remMin = phasen[.rem] ?? 0
                t.leichtMin = phasen[.leicht] ?? 0
                t.wachMin = phasen[.wach] ?? 0
            }
            t.hrvMs = roh.hrvMs[datum].map { Int($0.rounded()) }
            let puls = roh.puls5Min.filter { $0.zeit >= s.von && $0.zeit <= s.bis && $0.wert > 0 }
            if puls.count >= 3 { t.pulsNacht = Int((puls.map(\.wert).reduce(0, +) / Double(puls.count)).rounded()) }
            return t
        }
        .sorted { $0.datum < $1.datum }
    }

    /// Minuten je Phase zwischen `von` und `bis`. Leer, wenn keine Probe eine Phase trägt (Quelle ohne Phasen).
    /// Überlappende Proben derselben Phase (zwei Quellen) zählen einmal.
    static func phasenMinuten(_ proben: [SchlafProbe], von: Date, bis: Date) -> [Schlafphase: Int] {
        var stuecke: [Schlafphase: [(Date, Date)]] = [:]
        for p in proben {
            guard let phase = p.phase, phase != .unbekannt else { continue }
            let a = max(p.von, von), b = min(p.bis, bis)
            guard b > a else { continue }
            stuecke[phase, default: []].append((a, b))
        }
        guard stuecke.keys.contains(where: { $0 != .wach }) else { return [:] }
        return stuecke.mapValues { liste in
            Int((GesundheitsRechnung.vereinigt(liste).reduce(0) { $0 + $1.1.timeIntervalSince($1.0) } / 60).rounded())
        }
    }

    /// Nachtpuls-Kurven aus Health (Fünf-Minuten-Werte im Hauptschlaf), Schlüssel = Aufwachtag.
    public static func nachtPuls(_ roh: GesundheitsRohdaten, naechte: [BandTag]) -> [String: [NachtPulsPunkt]] {
        var aus: [String: [NachtPulsPunkt]] = [:]
        for n in naechte {
            guard let von = n.schlafVon, let bis = n.schlafBis else { continue }
            let punkte = roh.puls5Min.filter { $0.zeit >= von && $0.zeit <= bis && $0.wert > 0 }
                .map { NachtPulsPunkt(zeit: $0.zeit, puls: Int($0.wert.rounded())) }
            if punkte.count > 2 { aus[n.datum] = punkte }
        }
        return aus
    }

    /// Welche Nächte Schlafseite und Erholung zeigen: Mit gekoppeltem Band die des Bandes, sonst die aus Health.
    public static func schlafTage(band: [BandTag], bandGekoppelt: Bool, health: [BandTag]) -> [BandTag] {
        bandGekoppelt ? band : health
    }

    // MARK: Anzeige in der Geräte-Liste

    /// Was zuletzt aus Health ankam, für die Zeile „Andere Uhr über Apple Health“:
    /// „Puls zuletzt 21:40 · Schlaf letzte Nacht · 2 Workouts diese Woche“. `nil`, wenn noch nichts ankam.
    public static func status(pulsZuletzt: Date?, naechte: [BandTag], workouts: [UhrTraining], jetzt: Date,
                              kalender: Calendar) -> String? {
        var teile: [String] = []
        if let p = pulsZuletzt {
            let z = kalender.dateComponents([.hour, .minute], from: p)
            let uhr = String(format: "%02d:%02d", z.hour ?? 0, z.minute ?? 0)
            if kalender.isDate(p, inSameDayAs: jetzt) {
                teile.append("Puls zuletzt \(uhr)")
            } else if let gestern = kalender.date(byAdding: .day, value: -1, to: jetzt), kalender.isDate(p, inSameDayAs: gestern) {
                teile.append("Puls zuletzt gestern \(uhr)")
            } else {
                let tage = kalender.dateComponents([.day], from: kalender.startOfDay(for: p), to: kalender.startOfDay(for: jetzt)).day ?? 0
                teile.append("Puls zuletzt vor \(tage) Tagen")
            }
        }
        let heute = VertragsZeit.tagText(jetzt, zone: kalender.timeZone)
        if let n = naechte.last(where: { ($0.schlafMin ?? 0) > 0 }) {
            if n.datum == heute {
                teile.append("Schlaf letzte Nacht")
            } else if let d = VertragsZeit.tag(n.datum, zone: kalender.timeZone) {
                let tage = kalender.dateComponents([.day], from: d, to: kalender.startOfDay(for: jetzt)).day ?? 0
                teile.append(tage == 1 ? "Schlaf vorletzte Nacht" : "Schlaf zuletzt vor \(tage) Nächten")
            }
        }
        var k = kalender
        k.firstWeekday = 2
        let woche = workouts.filter { !istVonScotty($0) && k.isDate($0.von, equalTo: jetzt, toGranularity: .weekOfYear) }.count
        if woche > 0 { teile.append(woche == 1 ? "1 Workout diese Woche" : "\(woche) Workouts diese Woche") }
        return teile.isEmpty ? nil : teile.joined(separator: " · ")
    }
}
