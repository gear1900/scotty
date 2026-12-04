import Foundation

// Trainingsplan (Produktentscheid 29.11.): In der Einrichtung fragt Scotty, ob es einen Plan erstellen soll. Aus Zielen und
// den Antworten (wo, Erfahrung, wie hart, wie lange, wie oft) plant Claude den Split. An Trainingstagen gibt es einen
// Tagesvorschlag (am Vorabend, wer morgens trainiert), mit einem kurzen Grund je Übung; man übernimmt ihn oder passt ihn
// an. Wer keine festen Tage hat, wird sonntags abends gefragt, wann er in der Woche trainiert.
// Ohne Claude (Simulator, keine Einwilligung, kein Netz) entsteht ein Grundplan nach festen Regeln.

/// Die Antworten aus der Einrichtung.
public struct TrainingsWunsch: Codable, Hashable, Sendable {
    public enum Art: String, Codable, CaseIterable, Sendable {
        case studio, zuhause, ems
        public var titel: String {
            switch self {
            case .studio: "Im Fitnessstudio"
            case .zuhause: "Zuhause"
            case .ems: "EMS-Training"
            }
        }
        public var text: String {
            switch self {
            case .studio: "Geräte, Hanteln, Kabelzug"
            case .zuhause: "Mit dem eigenen Körpergewicht"
            case .ems: "Mit Trainer und Anzug, meist 20 Minuten"
            }
        }
    }

    public enum Erfahrung: String, Codable, CaseIterable, Sendable {
        case neu, etwas, erfahren
        public var titel: String {
            switch self {
            case .neu: "Neu dabei"
            case .etwas: "Etwas Erfahrung"
            case .erfahren: "Schon lange dabei"
            }
        }
    }

    public enum Intensitaet: String, Codable, CaseIterable, Sendable {
        case locker, mittel, hart
        public var titel: String {
            switch self {
            case .locker: "Locker"
            case .mittel: "Fordernd"
            case .hart: "Richtig hart"
            }
        }
        public var text: String {
            switch self {
            case .locker: "Noch Luft nach oben, Spaß zuerst"
            case .mittel: "Die letzten Wiederholungen sind schwer"
            case .hart: "Bis kurz vor Schluss, mehr Sätze"
            }
        }
    }

    public var art: Art
    public var erfahrung: Erfahrung
    public var intensitaet: Intensitaet
    /// Dauer einer Einheit in Minuten.
    public var minuten: Int
    /// Wie oft pro Woche.
    public var proWoche: Int
    /// `true`: feste Wochentage (`Einstellungen.trainingstage`); `false`: sonntags fragt Scotty nach der Woche.
    public var festeTage: Bool
    /// Freitext: Einschränkungen und Wünsche („Knie schonen“, „Fokus Klimmzug“).
    public var hinweis: String

    public init(art: Art = .studio, erfahrung: Erfahrung = .etwas, intensitaet: Intensitaet = .mittel,
                minuten: Int = 60, proWoche: Int = 3, festeTage: Bool = true, hinweis: String = "") {
        self.art = art; self.erfahrung = erfahrung; self.intensitaet = intensitaet; self.minuten = minuten
        self.proWoche = proWoche; self.festeTage = festeTage; self.hinweis = hinweis
    }
}

/// Eine Übung in einer Einheit des Plans.
public struct PlanVorgabe: Codable, Hashable, Sendable, Identifiable {
    public var uebung: String
    public var saetze: Int
    public var wiederholungen: Int
    /// Ein kurzer Satz, warum die Übung im Plan ist.
    public var grund: String
    public var id: String { uebung }

    public init(uebung: String, saetze: Int, wiederholungen: Int, grund: String = "") {
        self.uebung = uebung; self.saetze = saetze; self.wiederholungen = wiederholungen; self.grund = grund
    }
}

/// Eine Einheit des Splits („Oberkörper“, „Beine“, „EMS-Training“).
public struct PlanEinheit: Codable, Hashable, Sendable, Identifiable {
    public var titel: String
    /// Worum es geht, ein Satz.
    public var fokus: String
    public var uebungen: [PlanVorgabe]
    public var id: String { titel }

    public init(titel: String, fokus: String = "", uebungen: [PlanVorgabe] = []) {
        self.titel = titel; self.fokus = fokus; self.uebungen = uebungen
    }
}

/// Eine Übung im Tagesvorschlag, mit Gewicht.
public struct VorschlagUebung: Codable, Hashable, Sendable, Identifiable {
    public var uebung: String
    public var saetze: Int
    public var wiederholungen: Int
    public var gewichtKg: Double?
    public var grund: String
    public var id: String { uebung }

    public init(uebung: String, saetze: Int, wiederholungen: Int, gewichtKg: Double? = nil, grund: String = "") {
        self.uebung = uebung; self.saetze = saetze; self.wiederholungen = wiederholungen; self.gewichtKg = gewichtKg
        self.grund = grund
    }
}

/// Woher ein Plan oder Vorschlag kommt.
public enum PlanQuelle: String, Codable, Sendable {
    case claude, grundplan, eigen
}

/// Vorschlag für einen Trainingstag.
public struct TagesVorschlag: Codable, Hashable, Sendable, Identifiable {
    /// `JJJJ-MM-TT`.
    public var datum: String
    /// Welche Einheit des Plans (Index in `Trainingsplan.einheiten`).
    public var einheit: Int
    public var titel: String
    /// Warum heute so, ein bis zwei Sätze.
    public var hinweis: String
    public var uebungen: [VorschlagUebung]
    public var quelle: PlanQuelle
    public var angenommen: Bool
    public var id: String { datum }

    public init(datum: String, einheit: Int, titel: String, hinweis: String = "", uebungen: [VorschlagUebung] = [],
                quelle: PlanQuelle = .grundplan, angenommen: Bool = false) {
        self.datum = datum; self.einheit = einheit; self.titel = titel; self.hinweis = hinweis
        self.uebungen = uebungen; self.quelle = quelle; self.angenommen = angenommen
    }

    /// Als Tagesplan für `stand.json → training.plan_heute` (dann zählt „Heute geplant“ die erledigten Übungen).
    public var alsTagesPlan: TagesPlan {
        TagesPlan(titel: titel, hinweis: hinweis.isEmpty ? nil : hinweis,
                  uebungen: uebungen.map { PlanUebung(uebung: $0.uebung, saetze: $0.saetze,
                                                      wiederholungen: $0.wiederholungen, gewichtKg: $0.gewichtKg) })
    }
}

/// Der Plan mit allem, was dazugehört (`Trainingsplan/plan.json` im App-Ordner).
public struct Trainingsplan: Codable, Hashable, Sendable {
    public var erstellt: Date
    public var quelle: PlanQuelle
    public var wunsch: TrainingsWunsch
    /// Name des Splits („Ober-/Unterkörper“).
    public var name: String
    /// Warum dieser Split, zwei bis drei Sätze.
    public var erklaerung: String
    public var einheiten: [PlanEinheit]
    /// Tagesvorschläge je Datum (auch die übernommenen).
    public var vorschlaege: [String: TagesVorschlag]
    /// Ohne feste Tage: gewählte Wochentage je Woche (`TrainingsplanRegeln.wochenSchluessel`; 1 = Sonntag … 7 = Samstag).
    public var wochen: [String: [Int]]

    public init(erstellt: Date = Zeitgeber.jetzt, quelle: PlanQuelle, wunsch: TrainingsWunsch, name: String, erklaerung: String,
                einheiten: [PlanEinheit], vorschlaege: [String: TagesVorschlag] = [:], wochen: [String: [Int]] = [:]) {
        self.erstellt = erstellt; self.quelle = quelle; self.wunsch = wunsch; self.name = name
        self.erklaerung = erklaerung; self.einheiten = einheiten; self.vorschlaege = vorschlaege; self.wochen = wochen
    }

    /// Nur EMS: Scotty plant keine Übungen, sondern Termine und Tipps drumherum.
    public var nurEMS: Bool { wunsch.art == .ems }
}

// MARK: - Regeln

public enum TrainingsplanRegeln {
    /// Sätze je Übung nach Intensität.
    static func saetze(_ i: TrainingsWunsch.Intensitaet) -> Int {
        switch i { case .locker: 2; case .mittel: 3; case .hart: 4 }
    }

    /// Wiederholungen nach Hauptziel.
    static func wiederholungen(_ z: Profil.Hauptziel?) -> Int {
        switch z { case .abnehmen: 12; case .aufbauen: 8; default: 10 }
    }

    /// Übungen je Einheit aus der Dauer (rund 10 Minuten je Übung inklusive Pausen), 3 bis 7.
    static func anzahlUebungen(minuten: Int) -> Int { min(7, max(3, minuten / 10)) }

    /// Grundplan ohne Claude: Ganzkörper bis 3×, Ober/Unter bei 4×, Drücken/Ziehen/Beine ab 5×. Zuhause nur Übungen mit
    /// dem eigenen Körper, EMS ohne Übungen.
    public static func grundplan(_ w: TrainingsWunsch, profil: Profil, jetzt: Date = Zeitgeber.jetzt) -> Trainingsplan {
        if w.art == .ems {
            return Trainingsplan(
                erstellt: jetzt, quelle: .grundplan, wunsch: w, name: "EMS \(w.proWoche)× pro Woche",
                erklaerung: "Beim EMS führt dich dein Trainer durch die Übungen. Scotty erinnert dich an die Termine, achtet auf mindestens einen Tag Pause dazwischen und gibt dir Tipps für Essen und Erholung.",
                einheiten: [PlanEinheit(titel: "EMS-Training", fokus: "Ganzkörper mit Strom, rund 20 Minuten")])
        }
        let s = saetze(w.intensitaet)
        let wdh = wiederholungen(profil.hauptziel)
        let n = anzahlUebungen(minuten: w.minuten)
        func v(_ name: String, _ grund: String, wdh eigene: Int? = nil) -> PlanVorgabe {
            PlanVorgabe(uebung: name, saetze: s, wiederholungen: eigene ?? wdh, grund: grund)
        }
        // Zielübung (z. B. Klimmzug, Muscle-up) kommt an den Anfang einer Einheit mit Rücken.
        let ziel = profil.nebenziele.contains(.uebung) ? profil.zieluebung?.trimmingCharacters(in: .whitespaces) : nil
        let zielVorgabe: PlanVorgabe? = ziel.flatMap { z in
            z.isEmpty ? nil : v(z, "Deine Zielübung. Steht am Anfang, solange du frisch bist.", wdh: 5)
        }

        var einheiten: [PlanEinheit]
        let name: String
        let erklaerung: String
        if w.art == .zuhause {
            name = "Ganzkörper A/B zuhause"
            erklaerung = "Zwei Ganzkörper-Einheiten im Wechsel. Ohne Geräte trainierst du jeden Muskel öfter in der Woche, das bringt mit dem eigenen Körpergewicht am meisten."
            einheiten = [
                PlanEinheit(titel: "Ganzkörper A", fokus: "Beine, Brust, Bauch", uebungen: [
                    v("Kniebeugen", "Größte Muskelgruppe zuerst, verbraucht am meisten Energie."),
                    v("Liegestütze", "Brust, Schultern und Trizeps in einer Übung."),
                    v("Ausfallschritte gehend", "Jedes Bein einzeln, gut fürs Gleichgewicht."),
                    v("Hip Thrust", "Kräftigt den Po und entlastet den unteren Rücken."),
                    v("Plank", "Stabiler Rumpf schützt bei allen anderen Übungen. Je Satz 30 bis 45 Sekunden halten.", wdh: 1),
                    v("Crunches", "Gerader Bauchmuskel, zum Schluss."),
                    v("Dehnen", "Zum Runterkommen und für die Beweglichkeit, rund 5 Minuten.", wdh: 1),
                ]),
                PlanEinheit(titel: "Ganzkörper B", fokus: "Beine einzeln, Rücken, Bauch", uebungen: [
                    v("Bulgarian Split Squats", "Ein Bein nach dem anderen, fordert mehr als Kniebeugen."),
                    v("Liegestütze", "Wieder Drücken, diesmal mit einer Wiederholung mehr als letztes Mal."),
                    v("Rückenstrecker", "Gegengewicht zum vielen Sitzen."),
                    v("Hip Thrust", "Po und hintere Kette."),
                    v("Beinheben hängend", "Unterer Bauch, wenn eine Stange da ist; sonst liegend."),
                    v("Plank", "Rumpf halten, je Satz 30 bis 45 Sekunden.", wdh: 1),
                    v("Dehnen", "Zum Runterkommen, rund 5 Minuten.", wdh: 1),
                ]),
            ]
        } else if w.proWoche >= 5 {
            name = "Drücken / Ziehen / Beine"
            erklaerung = "Bei fünf oder mehr Tagen bekommt jede Muskelgruppe einen eigenen Tag und hat dazwischen zwei Tage Ruhe. So geht viel Umfang, ohne dass du dich kaputt trainierst."
            einheiten = [
                PlanEinheit(titel: "Drücken", fokus: "Brust, Schultern, Trizeps", uebungen: [
                    v("Bankdrücken", "Grundübung für die Brust, hier wächst die Kraft am schnellsten."),
                    v("Schrägbankdrücken Kurzhantel", "Obere Brust, jede Seite arbeitet für sich."),
                    v("Schulterdrücken", "Vordere Schulter, Kraft über dem Kopf."),
                    v("Seitheben", "Seitliche Schulter für breitere Schultern.", wdh: 12),
                    v("Trizepsdrücken am Kabel", "Trizeps zum Schluss, wenn die Brust schon müde ist.", wdh: 12),
                    v("Butterfly", "Brust ohne Trizeps, saubere Dehnung.", wdh: 12),
                    v("Kabel-Crunches", "Bauch mit Gewicht.", wdh: 12),
                ]),
                PlanEinheit(titel: "Ziehen", fokus: "Rücken, Bizeps", uebungen: [
                    v("Klimmzüge", "Der beste Rückenaufbau mit dem eigenen Körper.", wdh: 6),
                    v("Rudern am Kabel", "Mitte des Rückens, gute Haltung."),
                    v("Latziehen", "Breiter Rücken, auch wenn Klimmzüge noch schwer sind."),
                    v("Face Pulls", "Hintere Schulter, schützt die Schultergelenke.", wdh: 15),
                    v("Kurzhantel-Curls", "Bizeps."),
                    v("Hammer-Curls", "Unterarm und Bizeps.", wdh: 12),
                    v("Beinheben hängend", "Unterer Bauch und Griffkraft."),
                ]),
                PlanEinheit(titel: "Beine", fokus: "Oberschenkel, Po, Waden", uebungen: [
                    v("Kniebeugen", "Grundübung für die ganzen Beine."),
                    v("Rumänisches Kreuzheben", "Hintere Oberschenkel und Po."),
                    v("Beinpresse", "Viel Gewicht, wenig Technik."),
                    v("Beinbeuger", "Hintere Oberschenkel einzeln."),
                    v("Beinstrecker", "Vordere Oberschenkel einzeln.", wdh: 12),
                    v("Wadenheben", "Waden wachsen nur mit vielen Wiederholungen.", wdh: 15),
                    v("Plank", "Rumpf halten, je Satz 30 bis 45 Sekunden.", wdh: 1),
                ]),
            ]
        } else if w.proWoche == 4 {
            name = "Ober-/Unterkörper"
            erklaerung = "Bei vier Tagen kommt jede Muskelgruppe zweimal pro Woche dran, das ist für Muskelaufbau ideal. Oberkörper und Unterkörper wechseln sich ab."
            einheiten = [
                PlanEinheit(titel: "Oberkörper", fokus: "Brust, Rücken, Schultern, Arme", uebungen: [
                    v("Bankdrücken", "Grundübung Drücken."),
                    v("Rudern am Kabel", "Grundübung Ziehen, hält die Schultern im Gleichgewicht."),
                    v("Schulterdrücken Kurzhantel", "Schultern."),
                    v("Latziehen", "Breiter Rücken."),
                    v("Seitheben", "Seitliche Schulter.", wdh: 12),
                    v("Trizepsdrücken am Kabel", "Trizeps.", wdh: 12),
                    v("Kurzhantel-Curls", "Bizeps.", wdh: 12),
                ]),
                PlanEinheit(titel: "Unterkörper", fokus: "Beine, Po, Bauch", uebungen: [
                    v("Kniebeugen", "Grundübung für die Beine."),
                    v("Rumänisches Kreuzheben", "Hintere Kette."),
                    v("Beinpresse", "Mehr Umfang für die Oberschenkel."),
                    v("Beinbeuger", "Hintere Oberschenkel."),
                    v("Wadenheben", "Waden.", wdh: 15),
                    v("Kabel-Crunches", "Bauch mit Gewicht.", wdh: 12),
                    v("Plank", "Rumpf halten, je Satz 30 bis 45 Sekunden.", wdh: 1),
                ]),
            ]
        } else {
            name = "Ganzkörper A/B"
            erklaerung = "Bei \(w.proWoche == 1 ? "einem Tag" : "\(w.proWoche) Tagen") pro Woche trainierst du jedes Mal den ganzen Körper, so kommt jeder Muskel oft genug dran. Zwei Einheiten wechseln sich ab, damit es nicht eintönig wird."
            einheiten = [
                PlanEinheit(titel: "Ganzkörper A", fokus: "Beine, Brust, Rücken", uebungen: [
                    v("Kniebeugen", "Größte Muskeln zuerst."),
                    v("Bankdrücken", "Grundübung für die Brust."),
                    v("Rudern am Kabel", "Rücken als Gegenspieler zur Brust."),
                    v("Schulterdrücken Kurzhantel", "Schultern."),
                    v("Beinbeuger", "Hintere Oberschenkel."),
                    v("Plank", "Rumpf halten, je Satz 30 bis 45 Sekunden.", wdh: 1),
                    v("Kurzhantel-Curls", "Bizeps.", wdh: 12),
                ]),
                PlanEinheit(titel: "Ganzkörper B", fokus: "Hintere Kette, Schultern, Bauch", uebungen: [
                    v("Rumänisches Kreuzheben", "Po und hintere Oberschenkel."),
                    v("Latziehen", "Breiter Rücken."),
                    v("Schrägbankdrücken Kurzhantel", "Obere Brust."),
                    v("Beinpresse", "Beine mit wenig Technik."),
                    v("Seitheben", "Seitliche Schulter.", wdh: 12),
                    v("Kabel-Crunches", "Bauch.", wdh: 12),
                    v("Trizepsdrücken am Kabel", "Trizeps.", wdh: 12),
                ]),
            ]
        }
        // Zielübung vorn in die erste Einheit mit Rücken bzw. in die erste.
        if let zielVorgabe {
            let i = einheiten.firstIndex { e in e.uebungen.contains { ["Rudern am Kabel", "Latziehen", "Klimmzüge", "Rückenstrecker"].contains($0.uebung) } } ?? 0
            einheiten[i].uebungen.removeAll { Textform.suche($0.uebung) == Textform.suche(zielVorgabe.uebung) }
            einheiten[i].uebungen.insert(zielVorgabe, at: 0)
        }
        for i in einheiten.indices { einheiten[i].uebungen = Array(einheiten[i].uebungen.prefix(n)) }
        return Trainingsplan(erstellt: jetzt, quelle: .grundplan, wunsch: w, name: name, erklaerung: erklaerung,
                             einheiten: einheiten)
    }

    // MARK: Reihenfolge

    /// Welche Einheit am `datum` dran ist: die nach der zuletzt vorgeschlagenen (übernommene gehen vor) vor diesem Tag.
    public static func naechsteEinheit(_ plan: Trainingsplan, datum: String) -> Int {
        guard !plan.einheiten.isEmpty else { return 0 }
        let frueher = plan.vorschlaege.values.filter { $0.datum < datum }
        let letzte = frueher.filter(\.angenommen).max { $0.datum < $1.datum } ?? frueher.max { $0.datum < $1.datum }
        guard let letzte else { return 0 }
        return (letzte.einheit + 1) % plan.einheiten.count
    }

    // MARK: Tagesvorschlag ohne Claude

    /// Vorschlag aus der Einheit, Gewichte nach der letzten Einheit jeder Übung (gleiche Regel wie der Wochenplan:
    /// alle Sätze geschafft → 2,5 kg mehr).
    public static func lokalerVorschlag(_ plan: Trainingsplan, datum: String, einheit: Int? = nil,
                                        letzte: (String) -> [Satz]?) -> TagesVorschlag? {
        guard !plan.einheiten.isEmpty else { return nil }
        let i = (einheit ?? naechsteEinheit(plan, datum: datum)) % plan.einheiten.count
        let e = plan.einheiten[i]
        if plan.nurEMS {
            return TagesVorschlag(datum: datum, einheit: i, titel: e.titel,
                                  hinweis: "Trink vorher genug Wasser (EMS braucht leitfähige Haut) und iss danach etwas mit Eiweiß. Am Tag danach lieber nur locker bewegen.",
                                  quelle: plan.quelle)
        }
        var steigern: [String] = []
        let uebungen = e.uebungen.map { u -> VorschlagUebung in
            let r = TrainingsRechnung.gewichtsVorschlag(zielSaetze: u.saetze, zielWdh: u.wiederholungen, planGewicht: nil,
                                                      letzte: letzte(u.uebung), schritt: 2.5)
            if r.hinweis != nil { steigern.append(u.uebung) }
            return VorschlagUebung(uebung: u.uebung, saetze: u.saetze, wiederholungen: r.wiederholungen ?? u.wiederholungen,
                                   gewichtKg: GeraeteZentrale.runde1(r.gewichtKg),
                                   grund: r.hinweis.map { "Letztes Mal alle Sätze geschafft, darum \($0). " + u.grund } ?? u.grund)
        }
        var hinweis = e.fokus
        if !steigern.isEmpty {
            hinweis += (hinweis.isEmpty ? "" : ". ") + "Mehr Gewicht bei " + steigern.joined(separator: ", ") + "."
        }
        return TagesVorschlag(datum: datum, einheit: i, titel: e.titel, hinweis: hinweis, uebungen: uebungen,
                              quelle: plan.quelle)
    }

    // MARK: Tage und Zeiten

    /// ISO-Woche als Schlüssel, z. B. `2026-W48`.
    public static func wochenSchluessel(_ d: Date) -> String {
        var k = Calendar(identifier: .iso8601)
        k.timeZone = .current
        let z = k.dateComponents([.yearForWeekOfYear, .weekOfYear], from: d)
        return String(format: "%04d-W%02d", z.yearForWeekOfYear ?? 0, z.weekOfYear ?? 0)
    }

    /// Ist `d` ein Trainingstag? Feste Tage aus den Einstellungen; ohne feste Tage die für die Woche gewählten, und
    /// solange die Woche nicht beantwortet ist, die zuletzt gewählten (stehen in `fest`).
    public static func istTrainingstag(_ d: Date, plan: Trainingsplan?, fest: Set<Int>, kalender: Calendar = .current) -> Bool {
        let wt = kalender.component(.weekday, from: d)
        if let plan, !plan.wunsch.festeTage, let woche = plan.wochen[wochenSchluessel(d)] { return woche.contains(wt) }
        return fest.contains(wt)
    }

    /// Ab wann der Vorschlag für einen Trainingstag kommt: Wer vor 12 Uhr trainiert, bekommt ihn am Vorabend um 19:30,
    /// sonst am Tag selbst um 8 Uhr.
    public static func vorschlagZeit(trainingstag d: Date, beginnMinuten: Int, kalender: Calendar = .current) -> Date {
        let tag = kalender.startOfDay(for: d)
        if beginnMinuten < 12 * 60 {
            let vortag = kalender.date(byAdding: .day, value: -1, to: tag) ?? tag
            return kalender.date(bySettingHour: 19, minute: 30, second: 0, of: vortag) ?? vortag
        }
        return kalender.date(bySettingHour: 8, minute: 0, second: 0, of: tag) ?? tag
    }

    /// Für welchen Tag gerade ein Vorschlag gezeigt wird: heute, wenn heute Trainingstag ist und das Training noch
    /// nicht vorbei (Beginn + 3 Stunden), sonst der nächste Trainingstag, sobald seine Vorschlagszeit erreicht ist.
    public static func vorschlagsTag(jetzt: Date, istTrainingstag: (Date) -> Bool, beginnMinuten: Int,
                                     kalender: Calendar = .current) -> Date? {
        let heute = kalender.startOfDay(for: jetzt)
        if istTrainingstag(heute) {
            let ende = heute.addingTimeInterval(Double(beginnMinuten + 180) * 60)
            if jetzt < ende { return heute }
        }
        for n in 1...7 {
            guard let d = kalender.date(byAdding: .day, value: n, to: heute) else { continue }
            if istTrainingstag(d) {
                return jetzt >= vorschlagZeit(trainingstag: d, beginnMinuten: beginnMinuten, kalender: kalender) ? d : nil
            }
        }
        return nil
    }

    /// Wann die Frage „Wann trainierst du diese Woche?“ kommt: sonntags um 18:30 (heute, wenn es noch nicht so weit ist).
    public static func wochenFrageZeit(nach jetzt: Date, kalender: Calendar = .current) -> Date? {
        var z = DateComponents()
        z.weekday = 1; z.hour = 18; z.minute = 30
        return kalender.nextDate(after: jetzt, matching: z, matchingPolicy: .nextTime)
    }

    /// Für welche Woche gerade gefragt wird: ab Sonntag 12 Uhr die kommende, sonst die laufende.
    public static func frageWoche(jetzt: Date, kalender: Calendar = .current) -> Date {
        let wt = kalender.component(.weekday, from: jetzt)
        let h = kalender.component(.hour, from: jetzt)
        if wt == 1, h >= 12 { return kalender.date(byAdding: .day, value: 1, to: kalender.startOfDay(for: jetzt)) ?? jetzt }
        return jetzt
    }

    /// Die Tage (Anfang des Tages) der Woche von `d`, Montag zuerst; vergangene Tage fallen weg.
    public static func tageDerWoche(_ d: Date, ab jetzt: Date, kalender: Calendar = .current) -> [Date] {
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = kalender.timeZone
        guard let start = iso.dateInterval(of: .weekOfYear, for: d)?.start else { return [] }
        let heute = kalender.startOfDay(for: jetzt)
        return (0..<7).compactMap { kalender.date(byAdding: .day, value: $0, to: start) }.filter { $0 >= heute }
    }
}

// MARK: - Speicher

/// Der Plan liegt in der Ablage (`Ablageort.trainingsplanDatei`), damit der Tresor ihn sichert und eine
/// Wiederherstellung ihn zurückbringt (F11). Bis 1.12.2026 lag er neben der Ablage; `laden` zieht ihn einmal um.
public enum TrainingsplanSpeicher {
    /// Alter Ort bis 1.12.2026: `<basis>/Trainingsplan/plan.json`, außerhalb der Ablage.
    public static func alteDatei(_ basis: URL) -> URL {
        basis.appendingPathComponent("Trainingsplan", isDirectory: true).appendingPathComponent("plan.json")
    }

    /// Liest den Plan aus `datei`. Liegt er nur noch am alten Ort (`alt`), wird er zuerst in die Ablage umgezogen.
    public static func laden(_ datei: URL, alt: URL? = nil) -> Trainingsplan? {
        let fm = FileManager.default
        if let alt, fm.fileExists(atPath: alt.path) {
            if !fm.fileExists(atPath: datei.path), let d = try? Data(contentsOf: alt) {
                try? Dateien.schreibeAtomar(d, nach: datei)
            }
            if fm.fileExists(atPath: datei.path) {
                try? fm.removeItem(at: alt)
                let ordner = alt.deletingLastPathComponent()
                if (try? fm.contentsOfDirectory(atPath: ordner.path))?.isEmpty == true { try? fm.removeItem(at: ordner) }
            }
        }
        guard let d = try? Data(contentsOf: datei) else { return nil }
        return try? JSONFormat.dekodierer(.datei).decode(Trainingsplan.self, from: d)
    }

    public static func speichern(_ plan: Trainingsplan?, nach datei: URL) {
        guard let plan else { try? FileManager.default.removeItem(at: datei); return }
        if let d = try? JSONFormat.kodierer(.datei).encode(plan) { try? Dateien.schreibeAtomar(d, nach: datei) }
    }
}
