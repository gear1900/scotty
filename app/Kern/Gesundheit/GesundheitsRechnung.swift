import Foundation

/// Rohwerte aus Apple Health, schon je Kalendertag zusammengefasst, wo HealthKit das selbst kann
/// (Summen, Tagesmittel). Schlaf und Körpermessungen kommen als einzelne Proben.
public struct GesundheitsRohdaten: Sendable, Equatable {
    /// `JJJJ-MM-TT` → Tagessumme.
    public var schritte: [String: Double] = [:]
    public var aktiveKcal: [String: Double] = [:]
    public var streckeMeter: [String: Double] = [:]
    /// `JJJJ-MM-TT` → Tagesmittel.
    public var ruhepuls: [String: Double] = [:]
    public var hrvMs: [String: Double] = [:]
    public var gewichtKg: [Messwert] = []
    /// Anteil 0…1 (so liefert HealthKit `bodyFatPercentage`).
    public var koerperfettAnteil: [Messwert] = []
    public var schlaf: [SchlafProbe] = []
    /// Puls als Mittel je fünf Minuten (wie die Tageskurve des Bandes), nur die letzten
    /// `UhrRechnung.pulsTage` Tage. Grundlage für Nachtpuls und „Puls zuletzt“.
    public var puls5Min: [Messwert] = []
    /// Workouts aus Health (alle Quellen, auch Scotty selbst; gefiltert wird erst in `UhrRechnung`).
    public var workouts: [UhrTraining] = []
    /// Zeitpunkt der jüngsten Pulsprobe in Health (für „Puls zuletzt 21:40“).
    public var pulsZuletzt: Date?

    public init() {}
}

public struct Messwert: Sendable, Equatable {
    public var zeit: Date
    public var wert: Double
    public init(zeit: Date, wert: Double) { self.zeit = zeit; self.wert = wert }
}

public struct SchlafProbe: Sendable, Equatable {
    public enum Art: Sendable, Equatable {
        /// Schlaf (Kern, Tief, REM oder ohne Angabe).
        case schlaf
        /// Nur „im Bett“ (ältere Quellen ohne Schlafphasen).
        case imBett
        /// Wach – zählt nicht.
        case wach
    }

    public var von: Date
    public var bis: Date
    public var art: Art
    /// Schlafphase, wenn die Quelle sie kennt (Apple Watch, manche Uhren über Health); `nil` bei „Schlaf ohne Angabe“.
    public var phase: Schlafphase?

    public init(von: Date, bis: Date, art: Art, phase: Schlafphase? = nil) {
        self.von = von; self.bis = bis; self.art = art; self.phase = phase
    }
}

/// Schlaf eines Tages (Tag = Aufwachtag).
public struct SchlafTag: Sendable, Equatable {
    /// Geschlafene Minuten aller Schlafabschnitte, die an diesem Tag enden (inkl. Nickerchen).
    public var minuten: Int
    /// Beginn und Ende des Hauptschlafs (längster Abschnitt).
    public var von: Date
    public var bis: Date
}

/// Reine Logik für Apple Health (getestet): Schlaf dem Aufwachtag zuordnen, Tage zusammenfassen,
/// Schreibtakt.
public enum GesundheitsRechnung {
    /// Lücke, ab der zwei Schlafstücke als getrennte Abschnitte gelten (kurzes Wachliegen bleibt eine Nacht).
    public static let abschnittsLuecke: TimeInterval = 90 * 60
    /// Mindestabstand zwischen zwei Schreibvorgängen von `gesundheit.json`.
    public static let schreibAbstand: TimeInterval = 15 * 60
    /// Zahl der Tage in `gesundheit.json`.
    public static let anzahlTage = 30

    /// Ordnet Schlaf dem Tag zu, an dem man aufwacht.
    ///
    /// 1. Überlappende Proben (iPhone und Uhr messen oft gleichzeitig) werden vereinigt, damit nichts doppelt zählt.
    /// 2. Stücke mit weniger als 90 min Abstand bilden einen Abschnitt (eine Nacht mit kurzem Wachliegen).
    /// 3. Ein Abschnitt gehört zum Kalendertag seines Endes. `minuten` = Summe aller Abschnitte dieses Tages,
    ///    `von`/`bis` = längster Abschnitt (Hauptschlaf).
    /// Gibt es für einen Tag keine Schlafproben, aber „im Bett“, gilt „im Bett“ (ältere Quellen).
    public static func schlafNachTag(_ proben: [SchlafProbe], kalender: Calendar = .current) -> [String: SchlafTag] {
        let schlaf = tageAus(proben.filter { $0.art == .schlaf }, kalender: kalender)
        let bett = tageAus(proben.filter { $0.art == .imBett }, kalender: kalender)
        return schlaf.merging(bett) { s, _ in s }
    }

    private static func tageAus(_ proben: [SchlafProbe], kalender: Calendar) -> [String: SchlafTag] {
        let stuecke = vereinigt(proben.filter { $0.bis > $0.von }.map { ($0.von, $0.bis) })
        // Abschnitte bilden
        var abschnitte: [[(Date, Date)]] = []
        for s in stuecke {
            if let letzter = abschnitte.last?.last, s.0.timeIntervalSince(letzter.1) < abschnittsLuecke {
                abschnitte[abschnitte.count - 1].append(s)
            } else {
                abschnitte.append([s])
            }
        }
        var ergebnis: [String: SchlafTag] = [:]
        var hauptDauer: [String: TimeInterval] = [:]
        for a in abschnitte {
            guard let von = a.first?.0, let bis = a.last?.1 else { continue }
            let dauer = a.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) }
            let datum = VertragsZeit.tagText(bis, zone: kalender.timeZone)
            var tag = ergebnis[datum] ?? SchlafTag(minuten: 0, von: von, bis: bis)
            tag.minuten += Int((dauer / 60).rounded())
            if dauer > hauptDauer[datum, default: -1] {
                hauptDauer[datum] = dauer
                tag.von = von
                tag.bis = bis
            }
            ergebnis[datum] = tag
        }
        return ergebnis
    }

    /// Vereinigt Zeitintervalle (sortiert, überlappende bzw. aneinanderstoßende zusammengelegt).
    static func vereinigt(_ intervalle: [(Date, Date)]) -> [(Date, Date)] {
        var aus: [(Date, Date)] = []
        for i in intervalle.sorted(by: { $0.0 < $1.0 }) {
            if let l = aus.last, i.0 <= l.1 {
                aus[aus.count - 1].1 = max(l.1, i.1)
            } else {
                aus.append(i)
            }
        }
        return aus
    }

    /// Die letzten `anzahl` Tage bis einschließlich heute (älteste zuerst) aus den Rohdaten.
    public static func tage(aus roh: GesundheitsRohdaten, jetzt: Date = Zeitgeber.jetzt, anzahl: Int = anzahlTage,
                            kalender: Calendar = .current) -> [GesundheitsTag] {
        let heute = kalender.startOfDay(for: jetzt)
        let schlaf = schlafNachTag(roh.schlaf, kalender: kalender)
        let gewicht = letzterJeTag(roh.gewichtKg, kalender: kalender)
        let fett = letzterJeTag(roh.koerperfettAnteil, kalender: kalender)
        let workoutKcal = UhrRechnung.kcalJeTag(roh.workouts, kalender: kalender)
        return (0..<anzahl).reversed().compactMap { minus -> GesundheitsTag? in
            guard let d = kalender.date(byAdding: .day, value: -minus, to: heute) else { return nil }
            let datum = VertragsZeit.tagText(d, zone: kalender.timeZone)
            let s = schlaf[datum]
            return GesundheitsTag(
                datum: datum,
                schritte: roh.schritte[datum].map { Int($0.rounded()) },
                aktiveKcal: aktiveKcal(roh.aktiveKcal[datum], workouts: workoutKcal[datum]),
                streckeKm: roh.streckeMeter[datum].map { gerundet($0 / 1000, stellen: 2) },
                schlafMin: s?.minuten,
                schlafVon: s?.von,
                schlafBis: s?.bis,
                ruhepuls: roh.ruhepuls[datum].map { Int($0.rounded()) },
                hrvMs: roh.hrvMs[datum].map { gerundet($0, stellen: 1) },
                gewichtKg: gewicht[datum].map { gerundet($0, stellen: 2) },
                koerperfettProzent: fett[datum].map { gerundet($0 * 100, stellen: 1) })
        }
    }

    /// Aktive Kalorien des Tages: Was Health als aktive Energie hat. Workouts einer anderen Uhr zählen nur, wenn sie
    /// zusammen mehr ergeben (Zepp schreibt oft nur das Workout, nicht die aktive Energie). Nie beides addiert: Die Apple
    /// Watch trägt die Energie ihrer Workouts schon in die aktive Energie ein.
    static func aktiveKcal(_ health: Double?, workouts: Double?) -> Int? {
        switch (health, workouts) {
        case let (h?, w?): Int(max(h, w).rounded())
        case let (h?, nil): Int(h.rounded())
        case let (nil, w?): Int(w.rounded())
        default: nil
        }
    }

    /// Letzter Messwert je Tag.
    static func letzterJeTag(_ werte: [Messwert], kalender: Calendar) -> [String: Double] {
        var aus: [String: (Date, Double)] = [:]
        for w in werte {
            let datum = VertragsZeit.tagText(w.zeit, zone: kalender.timeZone)
            if let alt = aus[datum], alt.0 > w.zeit { continue }
            aus[datum] = (w.zeit, w.wert)
        }
        return aus.mapValues(\.1)
    }

    static func gerundet(_ x: Double, stellen: Int) -> Double {
        let f = pow(10, Double(stellen))
        return (x * f).rounded() / f
    }

    /// Darf jetzt geschrieben werden? Höchstens alle 15 Minuten; `erzwingen` (z. B. direkt nach dem Verbinden)
    /// ignoriert den Takt.
    public static func sollSchreiben(zuletzt: Date?, jetzt: Date, erzwingen: Bool = false) -> Bool {
        if erzwingen { return true }
        guard let zuletzt else { return true }
        return jetzt.timeIntervalSince(zuletzt) >= schreibAbstand || jetzt < zuletzt
    }

    /// Schritte, eine Regel für Tagesstand und Ansichten (F2, B3): Apple Health (bzw. der Stand, der daraus rechnet)
    /// vor dem Band; das Band zählt nur, wenn Health nichts hat.
    public static func schritte(health: Double?, band: Int?) -> Double? { health ?? band.map(Double.init) }

    /// Schritte für „Heute“ und „Körper“: aus `heutigeWerte`, fehlt dort ein Wert, der des Bands.
    public static func heutigeSchritte(_ w: HeutigeBewegung, band: BandTag?) -> Double? {
        schritte(health: w.schritte, band: band?.schritte)
    }

    /// Werte für „Heute“: aus `stand.json`, wenn die Zentrale sie für heute liefert, sonst direkt aus Health. Das
    /// Schrittziel kommt aus den geltenden Zielen (`ziele`), wie auf „Heute“, „Körper“ und im Verlauf (F38).
    public static func heutigeWerte(stand: Stand?, gesundheit: [GesundheitsTag], ziele: TagesZiele,
                                    jetzt: Date = Zeitgeber.jetzt) -> HeutigeBewegung {
        let heuteText = VertragsZeit.tagText(jetzt)
        let ausHealth = gesundheit.first { $0.datum == heuteText }
        let h = (stand?.heuteIstAktuell(jetzt: jetzt) == true) ? stand?.heute : nil
        var w = HeutigeBewegung()
        w.schritte = h?.schritte ?? ausHealth?.schritte.map(Double.init)
        w.aktiveKcal = h?.aktiveKcal ?? ausHealth?.aktiveKcal.map(Double.init)
        w.schlafMin = h?.schlafMin ?? ausHealth?.schlafMin.map(Double.init)
        w.ruhepuls = h?.ruhepuls ?? ausHealth?.ruhepuls.map(Double.init)
        w.schlafVon = ausHealth?.schlafVon
        w.schlafBis = ausHealth?.schlafBis
        w.schritteZiel = ziele.schritteZiel
        w.ausStand = h?.schritte != nil || h?.schlafMin != nil || h?.ruhepuls != nil
        return w
    }

    /// Schritte je Tag für den Verlauf: `stand.tage[].schritte`, fehlende Tage aus Health ergänzt.
    public static func schritteJeTag(stand: Stand?, gesundheit: [GesundheitsTag]) -> [TagesWerte] {
        var nachTag: [String: Double] = [:]
        for g in gesundheit { if let s = g.schritte { nachTag[g.datum] = Double(s) } }
        for t in stand?.tage ?? [] { if let s = t.schritte { nachTag[t.datum] = s } }
        return nachTag.keys.sorted().map { TagesWerte(datum: $0, schritte: nachTag[$0]) }
    }
}

/// Werte der Karte „Bewegung & Schlaf“.
public struct HeutigeBewegung: Sendable, Equatable {
    public var schritte: Double?
    /// Aus den geltenden Tageszielen (`TagesZiele.schritteZiel`), nicht aus `stand.ziele` (F38).
    public var schritteZiel: Double = ZielRechnung.schritteStandard
    public var aktiveKcal: Double?
    public var schlafMin: Double?
    public var schlafVon: Date?
    public var schlafBis: Date?
    public var ruhepuls: Double?
    /// Mindestens ein Wert kommt aus `stand.json`.
    public var ausStand = false

    public init() {}

    public var istLeer: Bool { schritte == nil && schlafMin == nil && ruhepuls == nil }
}
