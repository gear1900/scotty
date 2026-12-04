import Foundation

/// Werte der Trainings-Karte auf dem Sperrbildschirm und in der Dynamic Island. Die App übersetzt sie in den Zustand
/// ihrer Live-Aktivität (`TrainingsKarteAttribute` in `GeteiltWidgets`); der Kern kennt ActivityKit nicht (B9).
public struct TrainingsKarte: Hashable, Sendable {
    public var uebung: String
    /// Nächster offener Satz (1-basiert); `nil` = alle geschafft.
    public var satz: Int?
    public var saetze: Int
    public var gewichtKg: Double?
    public var wiederholungen: Int?
    public var mitGewicht: Bool
    public var unterstuetzt: Bool
    /// Im Supersatz die andere Übung.
    public var andere: String?
    public var verbund: String?
    /// Seit dem letzten geschafften Satz (für die Pausenuhr).
    public var pauseSeit: Date?
    /// Übung ohne Sätze (Laufband, Dehnen): kein „Satz fertig“.
    public var ausdauer: Bool? = nil
    /// Übung über „Nächste Übung“ abgeschlossen, die nächste hat noch nicht begonnen.
    public var zwischen: Bool? = nil

    public var istZwischen: Bool { zwischen == true }
}

/// Abläufe hinter den Knöpfen auf Sperrbildschirm und Widgets, und die Werte, die dort stehen.
extension ScottyKern {
    static let kreatinText = "Kreatin 5 g"

    /// Führt einen Knopf aus. Ohne offene Übung tun die Trainingsknöpfe nichts.
    func widgetAktion(_ a: WidgetAktion, jetzt: Date = Zeitgeber.jetzt) throws {
        switch a {
        case .wasser:
            // Doppeltipp auf dem Sperrbildschirm zählt nur einmal.
            let schon = speicher.eintraege.contains {
                $0.istNurText && $0.notiz == "Wasser 0,5 l" && abs(jetzt.timeIntervalSince($0.aufgenommen)) < 2
            }
            if !schon { try wasserEintragen(jetzt: jetzt) }
        case .kreatin:
            if !kreatinHeute(jetzt: jetzt) { try neuerText(Self.kreatinText, art: .supplement, zeitpunkt: jetzt) }
        case .satzGeschafft:
            guard var o = training.offeneUebung(jetzt: jetzt), o.satzVonKarte(jetzt: jetzt) != nil else { return }
            try training.aktualisiereUebung(o)
        case .naechsteUebung:
            guard training.offeneUebung(jetzt: jetzt) != nil else { return }
            training.uebungAbschliessen(jetzt: jetzt)
        }
    }

    /// Kreatin heute schon da: laut Auswertung des Macs oder als eigener, noch nicht ausgewerteter Eintrag.
    func kreatinHeute(jetzt: Date = Zeitgeber.jetzt) -> Bool {
        if let s = standLeser.stand, s.heuteIstAktuell(jetzt: jetzt),
           s.heute?.supplements.contains(where: { $0.genommen && $0.name.localizedCaseInsensitiveContains("kreatin") }) == true {
            return true
        }
        return speicher.eintraege.contains {
            $0.istNurText && $0.notiz == Self.kreatinText && Calendar.current.isDate($0.aufgenommen, inSameDayAs: jetzt)
        }
    }

    /// Karte für die offene Übung. Gewicht und Wiederholungen sind genau die, die „Satz fertig“ einträgt.
    func trainingsKarte(_ o: OffeneUebung, pauseSeit: Date?) -> TrainingsKarte {
        let w = o.kartenWerte
        return .init(uebung: o.uebung ?? "Übung offen", satz: w == nil ? nil : o.aktuellerSatz.map { $0 + 1 },
                     saetze: o.saetze.count, gewichtKg: w?.gewichtKg, wiederholungen: w?.wiederholungen,
                     mitGewicht: o.geraet != .koerper, unterstuetzt: o.geraet == .maschineUnterstuetzt,
                     andere: o.andere?.uebung, verbund: o.verbund?.titel, pauseSeit: pauseSeit,
                     ausdauer: o.istAusdauer ? true : nil)
    }

    /// So lange bleibt die Karte nach „Nächste Übung“ stehen und wartet auf die nächste Übung (wie eine offene Übung).
    static let zwischenDauer: TimeInterval = OffeneUebung.ablauf

    /// Karte zwischen zwei Übungen (nach „Nächste Übung“ auf dem Sperrbildschirm), solange sie gilt; sonst `nil`.
    static func zwischenKarte(seit: Date, pauseSeit: Date?, jetzt: Date = Zeitgeber.jetzt) -> TrainingsKarte? {
        guard jetzt >= seit, jetzt.timeIntervalSince(seit) <= zwischenDauer else { return nil }
        return .init(uebung: "Nächste Übung", satz: nil, saetze: 0, gewichtKg: nil, wiederholungen: nil, mitGewicht: false,
                     unterstuetzt: false, andere: nil, verbund: nil, pauseSeit: pauseSeit ?? seit, zwischen: true)
    }

    /// Werte für die Widgets.
    func widgetStand(jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> WidgetStand {
        let s = standLeser.stand
        let heute = s?.heuteIstAktuell(jetzt: jetzt, kalender: kalender) == true ? s?.heute : nil
        // Wasser, das der Mac noch nicht ausgewertet hat, zählt schon mit.
        let offenesWasser = speicher.eintraege.filter {
            $0.istNurText && $0.notiz == "Wasser 0,5 l" && kalender.isDate($0.aufgenommen, inSameDayAs: jetzt)
                && s?.verarbeitung(fuer: $0.id) == nil
        }.count
        let nacht = band.tage.last { $0.schlafMin != nil }
        let punkte: [WidgetStand.GewichtPunkt] = (s?.gewicht ?? []).compactMap { m in
            guard let kg = m.kg, let t = m.tag else { return nil }
            return WidgetStand.GewichtPunkt(datum: t, kg: kg)
        }.sorted { $0.datum < $1.datum }.suffix(60).map { $0 }
        let seit = kalender.date(byAdding: .day, value: -7, to: jetzt) ?? jetzt
        let woche = punkte.filter { $0.datum > seit }.map(\.kg)
        let morgen = kalender.date(byAdding: .day, value: 1, to: kalender.startOfDay(for: jetzt)) ?? jetzt
        let ziele = tagesZiele
        return WidgetStand(gueltigBis: morgen.addingTimeInterval(4 * 3600), kcal: heute?.kcal, kcalZiel: ziele.kcal,
                           eiweiss: heute?.eiweissG, eiweissZiel: ziele.eiweissG,
                           trinkenMl: (heute?.trinkenMl ?? 0) + Double(offenesWasser) * 500, trinkenZiel: ziele.trinkenMl,
                           kreatin: kreatinHeute(jetzt: jetzt), schlafMin: nacht?.schlafMin, schlafBedarfMin: einstellungen.schlafbedarfMinuten,
                           erholung: nacht?.erholung, hrv: nacht?.hrvMs, pulsNacht: nacht?.pulsNacht, gewicht: punkte,
                           gewichtSchnitt: woche.isEmpty ? nil : woche.reduce(0, +) / Double(woche.count),
                           naechstesTraining: Self.naechstesTraining(tage: einstellungen.trainingstage,
                                                                     beginnMinuten: einstellungen.trainingsbeginnMinuten,
                                                                     jetzt: jetzt, kalender: kalender),
                           kcalDrueber: Self.kcalDrueber(heute: heute, ziele: ziele))
    }

    /// Über dem Kalorien-Limit? Dieselbe Regel wie der Essen-Ring der App (`ZielRechnung.kcalLage`): nur beim Ziel
    /// „höchstens“ oder „ungefähr“ und erst darüber; beim Aufbauen ist mehr kein Hinweis (F17).
    static func kcalDrueber(heute: Heute?, ziele: TagesZiele) -> Bool {
        guard let heute else { return false }
        return ZielRechnung.kcalLage(wert: heute.kcal, ziele: ziele) == .drueber
    }

    static func naechstesTraining(tage: Set<Int>, beginnMinuten: Int, jetzt: Date, kalender: Calendar = .current) -> Date? {
        let start = kalender.startOfDay(for: jetzt)
        for d in 0...7 {
            guard let tag = kalender.date(byAdding: .day, value: d, to: start),
                  tage.contains(kalender.component(.weekday, from: tag)),
                  let t = kalender.date(bySettingHour: beginnMinuten / 60, minute: beginnMinuten % 60, second: 0, of: tag),
                  t > jetzt else { continue }
            return t
        }
        return nil
    }
}
