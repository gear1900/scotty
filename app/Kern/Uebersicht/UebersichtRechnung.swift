import Foundation

/// Reine Rechnungen der Übersicht (ohne Oberfläche, getestet in `UebersichtTests`). Liegt seit Stufe 4.2 im Kern (B10):
/// Die Seiten in `Scotty/Uebersicht` rechnen nicht selbst, sie rufen hier auf.
enum UebersichtRechnung {

    // MARK: Ziele

    /// Anteil am Ziel für Balken, begrenzt auf 0…1. Ohne Ziel oder Wert: 0.
    static func anteil(_ wert: Double?, ziel: Double?) -> Double {
        guard let wert, let ziel, ziel > 0 else { return 0 }
        return min(max(wert / ziel, 0), 1)
    }

    /// Klartext zum Ziel: „noch 830 kcal bis zum Ziel“ / „Ziel erreicht“ / „320 kcal über dem Ziel“.
    /// - Parameter toleranz: so viel darüber zählt noch als „Ziel erreicht“ (z. B. 2 g Eiweiß mehr).
    static func zielText(wert: Double?, ziel: Double?, einheit: String, stellen: Int = 0, toleranz: Double = 0) -> String {
        guard let ziel, ziel > 0 else { return "Kein Ziel festgelegt" }
        let w = wert ?? 0
        let rest = ziel - w
        let schwelle = stellen == 0 ? 0.5 : 0.05
        if rest >= schwelle { return "noch \(Zahlformat.zahl(rest, stellen: stellen)) \(einheit) bis zum Ziel" }
        if -rest <= max(toleranz, schwelle) { return "Ziel erreicht" }
        return "\(Zahlformat.zahl(-rest, stellen: stellen)) \(einheit) über dem Ziel"
    }

    /// Text zur Koffein-Obergrenze: „noch 240 mg bis zur Grenze“ / „Grenze erreicht“ / „60 mg über der Grenze“.
    static func koffeinText(wert: Double?, grenze: Double?) -> String {
        guard let grenze, grenze > 0 else { return "Keine Grenze festgelegt" }
        let rest = grenze - (wert ?? 0)
        if rest >= 0.5 { return "noch \(Zahlformat.zahl(rest)) mg bis zur Grenze" }
        if rest > -0.5 { return "Grenze erreicht" }
        return "\(Zahlformat.zahl(-rest)) mg über der Grenze"
    }

    /// Milliliter als Liter (`Zahlformat.liter`), fehlt der Wert, „0“: 800 → „0,8“, 2000 → „2“.
    static func liter(_ ml: Double?) -> String { Zahlformat.liter(ml ?? 0) }

    // MARK: Verlauf

    enum Zeitraum: String, CaseIterable, Identifiable, Hashable, Sendable {
        case zweiWochen, dreiMonate
        var id: String { rawValue }
        var titel: String { self == .zweiWochen ? "2 Wochen" : "3 Monate" }
        var tage: Int { self == .zweiWochen ? 14 : 90 }
    }

    /// Erster Tag (Tagesanfang), der im Zeitraum noch gezeigt wird; `jetzt` zählt als letzter Tag.
    static func beginn(_ zeitraum: Zeitraum, jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> Date {
        let heute = kalender.startOfDay(for: jetzt)
        return kalender.date(byAdding: .day, value: -(zeitraum.tage - 1), to: heute) ?? heute
    }

    struct Punkt: Hashable, Identifiable, Sendable {
        var tag: Date
        var wert: Double
        var id: Date { tag }
    }

    /// Tageswerte im Zeitraum (ohne `nil`-Werte), älteste zuerst.
    static func tageswerte(_ tage: [TagesWerte], wert: (TagesWerte) -> Double?, zeitraum: Zeitraum,
                           jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> [Punkt] {
        let ab = beginn(zeitraum, jetzt: jetzt, kalender: kalender)
        return tage.compactMap { t -> Punkt? in
            guard let tag = t.tag, tag >= ab, let w = wert(t) else { return nil }
            return Punkt(tag: tag, wert: w)
        }.sorted { $0.tag < $1.tag }
    }

    /// Gewichtsmessungen (älteste zuerst, ohne `nil`).
    static func gewichtsPunkte(_ messungen: [Gewichtsmessung]) -> [Punkt] {
        messungen.compactMap { m -> Punkt? in
            guard let tag = m.tag, let kg = m.kg else { return nil }
            return Punkt(tag: tag, wert: kg)
        }.sorted { $0.tag < $1.tag }
    }

    /// Gleitendes Mittel: für jede Messung der Schnitt aller Messungen der letzten `tage` Tage (inklusive).
    static func gleitendesMittel(_ punkte: [Punkt], tage: Int = 7, kalender: Calendar = .current) -> [Punkt] {
        let sortiert = punkte.sorted { $0.tag < $1.tag }
        return sortiert.map { p in
            let ab = kalender.date(byAdding: .day, value: -(tage - 1), to: kalender.startOfDay(for: p.tag)) ?? p.tag
            let fenster = sortiert.filter { $0.tag >= ab && $0.tag <= p.tag }
            let schnitt = fenster.map(\.wert).reduce(0, +) / Double(max(fenster.count, 1))
            return Punkt(tag: p.tag, wert: schnitt)
        }
    }

    /// Schnitt der Werte (ohne den laufenden Tag, falls `ohne` gesetzt ist).
    static func schnitt(_ punkte: [Punkt], ohne tag: Date? = nil, kalender: Calendar = .current) -> Double? {
        let w = punkte.filter { p in tag.map { !kalender.isDate(p.tag, inSameDayAs: $0) } ?? true }.map(\.wert)
        guard !w.isEmpty else { return nil }
        return w.reduce(0, +) / Double(w.count)
    }

    // MARK: Training

    /// Stand einer Plan-Übung heute: erledigt (mit den eingetragenen Sätzen) oder offen.
    struct PlanStatus: Hashable, Identifiable, Sendable {
        var uebung: PlanUebung
        var erledigt: TrainingsAngabe?
        var id: String { uebung.uebung }
    }

    /// Plan-Übungen mit „erledigt“, wenn es heute einen Eintrag mit Sätzen zu dieser Übung gibt (neuester zählt).
    static func planStatus(_ plan: TagesPlan, eintraege: [Eintrag], am tag: Date = Zeitgeber.jetzt,
                           kalender: Calendar = .current) -> [PlanStatus] {
        let heute = eintraege
            .filter { !$0.geloescht && kalender.isDate($0.aufgenommen, inSameDayAs: tag) }
            .sorted { $0.aufgenommen > $1.aufgenommen }
        return plan.uebungen.map { u in
            let treffer = heute.first { e in
                guard let t = e.training, !t.saetze.isEmpty else { return false }
                return Uebungsname.gleich(t.uebung, u.uebung)
            }
            return PlanStatus(uebung: u, erledigt: treffer?.training)
        }
    }

    /// Eine Übung, die heute wirklich gemacht wurde.
    struct GemachteUebung: Hashable, Identifiable, Sendable {
        var uebung: String
        var saetze: [Satz]
        /// Partner und Art, wenn die Übung Teil eines Supersatzes/Verbundsatzes ist.
        var partner: String?
        var verbund: Verbundart?
        var dauerMin: Int?
        var id: String { uebung }
    }

    /// Das echte Training des Tages. Der Plan ist nur ein Vorschlag: Sobald etwas gemacht ist, zählt das.
    struct TagesTraining: Hashable, Sendable {
        var titel: String
        var gemacht: [GemachteUebung]
        /// Noch nicht gemachte Vorschläge; nur solange das Training läuft.
        var offen: [PlanUebung]
        var laeuft: Bool
        var saetzeGesamt: Int { gemacht.reduce(0) { $0 + $1.saetze.count } }
        /// Dieselben Übungen in der Form der Auswertung, damit `Tagebuch.bloecke` die Paare zusammenfasst.
        var alsEinheit: Einheit {
            Einheit(datum: "", titel: titel, uebungen: gemacht.map {
                EinheitsUebung(uebung: $0.uebung, saetze: $0.saetze, verbund: $0.verbund, partner: $0.partner, dauerMin: $0.dauerMin)
            })
        }
        var kurztext: String {
            "\(gemacht.count) \(gemacht.count == 1 ? "Übung" : "Übungen") · \(saetzeGesamt) \(saetzeGesamt == 1 ? "Satz" : "Sätze")"
        }
    }

    /// Nach so langer Zeit ohne neuen Satz gilt das Training als beendet.
    static let trainingEndeNach: TimeInterval = 30 * 60

    /// Führt die Auswertung des Macs und die eigenen, noch nicht ausgewerteten Einträge zusammen (beide Übungen eines
    /// Supersatzes, echte Namen).
    static func tagesTraining(plan: TagesPlan?, eintraege: [Eintrag], einheiten: [Einheit], name: @escaping (String?) -> String?,
                              jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> TagesTraining {
        let einheit = einheiten.first { VertragsZeit.tag($0.datum).map { kalender.isDate($0, inSameDayAs: jetzt) } ?? false }
        var gemacht = (einheit?.uebungen ?? []).filter { !$0.saetze.isEmpty || $0.dauerMin != nil }
            .map { GemachteUebung(uebung: name($0.uebung) ?? $0.uebung, saetze: $0.saetze,
                                  partner: $0.partner.map { name($0) ?? $0 }, verbund: $0.verbund, dauerMin: $0.dauerMin) }
        let schluessel: (String) -> String = { Textform.kompakt(name($0) ?? $0) }
        func dazu(_ u: String?, _ saetze: [Satz], partner: String? = nil, verbund: Verbundart? = nil, dauer: Int? = nil) {
            guard let u, !saetze.isEmpty || dauer != nil, !gemacht.contains(where: { schluessel($0.uebung) == schluessel(u) }) else { return }
            gemacht.append(GemachteUebung(uebung: name(u) ?? u, saetze: saetze, partner: partner.map { name($0) ?? $0 },
                                          verbund: verbund, dauerMin: dauer))
        }
        let heute = eintraege
            .filter { !$0.geloescht && $0.training != nil && kalender.isDate($0.aufgenommen, inSameDayAs: jetzt) }
            .sorted { $0.aufgenommen < $1.aufgenommen }
        for e in heute {
            let z = e.training?.zweite
            dazu(e.training?.uebung, e.training?.saetze ?? [], partner: z?.uebung, verbund: z?.art,
                 dauer: e.training?.ausdauer.map { $0.dauerMin ?? 0 })
            dazu(z?.uebung, z?.saetze ?? [], partner: e.training?.uebung, verbund: z?.art)
        }
        let zuletzt = heute.map(\.geaendert).max()
        let laeuft = zuletzt.map { jetzt.timeIntervalSince($0) < trainingEndeNach } ?? false
        let offen = (laeuft || gemacht.isEmpty ? plan?.uebungen ?? [] : [])
            .filter { p in !gemacht.contains { schluessel($0.uebung) == schluessel(p.uebung) } }
        let titel = [einheit?.titel, plan?.titel].compactMap { $0 }.first { !$0.isEmpty } ?? "Training"
        return TagesTraining(titel: titel, gemacht: gemacht, offen: offen, laeuft: laeuft)
    }

    /// Ziel einer Plan-Übung im Klartext: „5 × 8 mit 52,5 kg“, „4 × 12 mit Körpergewicht“.
    static func planText(_ u: PlanUebung) -> String {
        var teile: [String] = []
        switch (u.saetze, u.wiederholungen) {
        case let (s?, w?): teile.append("\(s) × \(w)")
        case let (s?, nil): teile.append(s == 1 ? "1 Satz" : "\(s) Sätze")
        case let (nil, w?): teile.append("\(w) Wiederholungen")
        default: break
        }
        if let g = u.gewichtKg {
            teile.append(g == 0 ? "mit Körpergewicht" : "mit \(Zahlformat.gewicht(g)) kg")
        }
        return teile.isEmpty ? "ohne Vorgabe" : teile.joined(separator: " ")
    }

    /// Ob eine Übung ohne Zusatzgewicht läuft (alle Bestwerte 0 oder leer) → Diagramm zeigt Wiederholungen.
    static func istKoerpergewicht(_ u: UebungsStand) -> Bool {
        let g = u.verlauf.compactMap(\.bestesGewichtKg)
        return !g.isEmpty && g.allSatisfy { $0 == 0 }
    }

    /// Bester Punkt des Verlaufs (höchstes Gewicht, bei Gleichstand mehr Wiederholungen).
    static func bester(_ u: UebungsStand) -> VerlaufsPunkt? {
        u.verlauf.max { a, b in
            let ga = a.bestesGewichtKg ?? 0, gb = b.bestesGewichtKg ?? 0
            return ga == gb ? (a.besteWiederholungen ?? 0) < (b.besteWiederholungen ?? 0) : ga < gb
        }
    }

    /// Bestwert im Klartext: „52,5 kg × 8“ bzw. „12 Wiederholungen“ (Körpergewicht).
    static func bestText(_ p: VerlaufsPunkt?) -> String {
        guard let p else { return "Noch keine Werte" }
        let g = p.bestesGewichtKg ?? 0
        let w = p.besteWiederholungen
        if g == 0 { return w.map { "\($0) Wiederholungen" } ?? "Körpergewicht" }
        return w.map { "\(Zahlformat.gewicht(g)) kg × \($0)" } ?? "\(Zahlformat.gewicht(g)) kg"
    }

    /// Eigene Einträge mit Sätzen zu einer Übung, neueste zuerst.
    static func eigeneEinheiten(_ uebung: String, eintraege: [Eintrag]) -> [Eintrag] {
        eintraege.filter { e in
            guard !e.geloescht, let t = e.training, !t.saetze.isEmpty else { return false }
            return Uebungsname.gleich(t.uebung, uebung)
        }.sorted { $0.aufgenommen > $1.aufgenommen }
    }

    /// Eine Leistung einer Übung an einem Tag: ausgewertet (aus der Einheit) oder eigener Eintrag, der noch wartet.
    struct Leistung: Identifiable, Hashable, Sendable {
        /// Wohin die Zeile führt; die Seite macht daraus ihr Navigationsziel.
        enum Ziel: Hashable, Sendable {
            case eintrag(String)
            case einheit(String)
            /// Diese Übung in jenem Training: `block` ist `TrainingsBlock.id`.
            case block(einheit: String, block: String)
        }
        var id: String
        var zeit: Date
        var saetze: [Satz]
        /// Eigener Eintrag, den die Zentrale noch nicht ausgewertet hat (Uhr-Symbol).
        var wartet: Bool
        var ziel: Ziel?
    }

    /// Alle Leistungen einer Übung, neueste zuerst: wartende eigene Einträge, ausgewertete Einheiten und – falls die
    /// Einheit dazu nicht (mehr) in der Auswertung steht – die „letzte Einheit“ der Übung. Eine Einheit führt zu dieser
    /// Übung in jenem Training (Sätze, Puls, Vergleich), nicht zur ganzen Einheit.
    static func leistungen(_ uebung: String, eintraege: [Eintrag], wartet: (Eintrag) -> Bool, einheiten: [Einheit],
                           letzte: LetzteEinheit?, kalender: Calendar) -> [Leistung] {
        var liste: [Leistung] = []
        for e in eigeneEinheiten(uebung, eintraege: eintraege) where wartet(e) {
            liste.append(Leistung(id: "eintrag-\(e.id)", zeit: e.aufgenommen, saetze: e.training?.saetze ?? [],
                                  wartet: true, ziel: .eintrag(e.id)))
        }
        var tage: Set<String> = []
        for e in einheiten {
            guard let tag = e.tag,
                  let u = e.uebungen.first(where: { Uebungsname.gleich($0.uebung, uebung) }),
                  !u.saetze.isEmpty else { continue }
            tage.insert(e.datum)
            let block = Tagebuch.bloecke(e, kalender: kalender)
                .first { b in b.uebungen.contains { Uebungsname.gleich($0.uebung, uebung) } }
            liste.append(Leistung(id: "einheit-\(e.id)", zeit: tag, saetze: u.saetze, wartet: false,
                                  ziel: block.map { .block(einheit: e.id, block: $0.id) } ?? .einheit(e.id)))
        }
        if let letzte, !letzte.saetze.isEmpty, !tage.contains(letzte.datum), let tag = VertragsZeit.tag(letzte.datum) {
            liste.append(Leistung(id: "letzte-\(letzte.datum)", zeit: tag, saetze: letzte.saetze, wartet: false, ziel: nil))
        }
        return liste.sorted { $0.zeit > $1.zeit }
    }

    /// Nächster Trainingstag ab `jetzt` (heute zählt, solange die Trainingszeit noch nicht vorbei ist).
    static func naechstesTraining(tage: Set<Int>, beginnMinuten: Int, jetzt: Date = Zeitgeber.jetzt,
                                  kalender: Calendar = .current) -> Date? {
        guard !tage.isEmpty else { return nil }
        let heute = kalender.startOfDay(for: jetzt)
        for plus in 0..<8 {
            guard let tag = kalender.date(byAdding: .day, value: plus, to: heute),
                  tage.contains(kalender.component(.weekday, from: tag)),
                  let zeit = kalender.date(byAdding: .minute, value: beginnMinuten, to: tag) else { continue }
            if zeit > jetzt { return zeit }
        }
        return nil
    }

    // MARK: Einträge

    struct TagesGruppe: Identifiable, Hashable, Sendable {
        var tag: Date
        var eintraege: [Eintrag]
        var id: Date { tag }
    }

    /// Sichtbare Einträge nach Tagen gruppiert (neuester Tag zuerst, darin neueste zuerst).
    static func nachTagen(_ eintraege: [Eintrag], kalender: Calendar = .current,
                          tagVon: ((Date) -> Date)? = nil) -> [TagesGruppe] {
        let sichtbar = eintraege.filter { !$0.geloescht }
        let zuordnung = tagVon ?? { kalender.startOfDay(for: $0) }
        let gruppen = Dictionary(grouping: sichtbar) { zuordnung($0.aufgenommen) }
        return gruppen.map { TagesGruppe(tag: $0.key, eintraege: $0.value.sorted { $0.aufgenommen > $1.aufgenommen }) }
            .sorted { $0.tag > $1.tag }
    }

    /// Tagesüberschrift: „Heute“, „Gestern“, sonst „Montag, 16. November“.
    static func tagTitel(_ tag: Date, jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> String {
        tagTitel(tag, heute: kalender.startOfDay(for: jetzt), kalender: kalender)
    }

    /// Wie oben, mit dem laufenden Tag nach der Tagesregel (Bio-Tag oder Mitternacht).
    static func tagTitel(_ tag: Date, heute: Date, kalender: Calendar = .current) -> String {
        let jetzt = heute
        if kalender.isDate(tag, inSameDayAs: jetzt) { return "Heute" }
        if let g = kalender.date(byAdding: .day, value: -1, to: jetzt), kalender.isDate(tag, inSameDayAs: g) { return "Gestern" }
        var stil = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_DE"))
        if kalender.component(.year, from: tag) != kalender.component(.year, from: jetzt) { stil = stil.year() }
        return tag.formatted(stil)
    }

    /// „1 Foto wartet auf Auswertung“ / „3 Fotos warten auf Auswertung“ / „Alle Fotos sind ausgewertet“.
    static func wartendText(_ n: Int) -> String {
        switch n {
        case 0: "Alle Fotos sind ausgewertet"
        case 1: "1 Foto wartet auf Auswertung"
        default: "\(n) Fotos warten auf Auswertung"
        }
    }

    /// „noch 1.760 Schritte bis zum Ziel“ / „Ziel erreicht“ / „Noch keine Schritte gezählt“.
    static func schritteText(_ wert: Double?, ziel: Double) -> String {
        guard let wert else { return "Noch keine Schritte gezählt" }
        let rest = ziel - wert
        return rest > 0 ? "noch \(Zahlformat.zahl(rest)) Schritte bis zum Ziel" : "Ziel erreicht"
    }

    /// Schlafdauer: 412 → „6 h 52 min“, 480 → „8 h“, 45 → „45 min“.
    static func dauerText(minuten: Double) -> String {
        let m = Int(minuten.rounded())
        let h = m / 60, r = m % 60
        if h == 0 { return "\(r) min" }
        return r == 0 ? "\(h) h" : "\(h) h \(r) min"
    }

    /// Anzahl im Tageskopf: „3 Fotos“, mit Text-Einträgen „3 Einträge“.
    static func anzahlText(_ eintraege: [Eintrag]) -> String {
        let n = eintraege.count
        if eintraege.contains(where: \.istNurText) { return "\(n) \(n == 1 ? "Eintrag" : "Einträge")" }
        return "\(n) \(n == 1 ? "Foto" : "Fotos")"
    }

    /// Kurzinfo eines Eintrags für die Liste: Sätze bei Training, sonst Notiz.
    static func kurzinfo(_ e: Eintrag, titel: (TrainingsAngabe) -> String = \.uebungText) -> String? {
        if let t = e.training, !t.saetze.isEmpty || t.zweite != nil {
            return "\(titel(t)) · " + Formate.saetze(t.saetze.isEmpty ? (t.zweite?.saetze ?? []) : t.saetze)
        }
        let n = e.notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? nil : n
    }
}
