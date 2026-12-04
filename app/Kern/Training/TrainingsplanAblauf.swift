import Foundation

// Trainingsplan im Kern: erstellen (Claude oder Grundplan), Tagesvorschlag holen, anpassen, übernehmen, Woche festlegen.
// Übernommene Vorschläge gehen als `plan_heute` in den Tagesstand (`tagesplaeneFuerStand`).
extension ScottyKern {
    /// Claude kann hier planen (echtes Gerät, echte App) und der Nutzer hat zugestimmt.
    public var claudePlantAktiv: Bool { claudePlaner != nil && einstellungen.claudePlanZugestimmt }
    /// Hinweis bei den Plan-Fragen, wenn Claude nicht planen kann (Simulator oder Build ohne Kennung); sonst `nil`.
    public var claudePlanHinweis: String? {
        guard claudePlaner == nil else { return nil }
        return ClaudeKontrolle.zugang.hinweisPlan ?? ClaudeZugang.nurAmGeraet.hinweisPlan
    }

    /// Namen aller Übungen, die die App kennt (für Claude und zum Hinzufügen beim Anpassen).
    public var uebungsKatalog: [String] {
        var namen = GeraetePlan.start.katalog.keys.sorted()
        for u in standLeser.stand?.training.uebungen ?? [] where !namen.contains(u.uebung) { namen.append(u.uebung) }
        return namen
    }

    private func planSichern() { TrainingsplanSpeicher.speichern(trainingsplan, nach: ort.trainingsplanDatei) }

    // MARK: Plan

    /// Erstellt den Plan. Mit Claude, wenn möglich und `mitClaude`; scheitert Claude, gilt der Grundplan und
    /// `planFehler` sagt warum. Übernimmt die Tage der Woche aus einem vorhandenen Plan nicht (neu = neu).
    public func planErstellen(_ wunsch: TrainingsWunsch, mitClaude: Bool, jetzt: Date = Zeitgeber.jetzt) async {
        planFehler = nil
        planArbeitet = true
        defer { planArbeitet = false }
        let profil = einstellungen.profil
        var neu: Trainingsplan?
        if mitClaude, claudePlantAktiv, let dienst = claudePlaner, claudeFreiHeute(jetzt: jetzt) > 0 {
            let katalog = uebungsKatalog
            let frage = ClaudePlaner.planFrage(wunsch, profil: profil, katalog: katalog,
                                               verlauf: ClaudePlaner.verlauf(standLeser.stand?.training.einheiten ?? []))
            claudeZaehlen(1, jetzt: jetzt)
            do {
                let roh = try await dienst.planen(frage: frage)
                neu = ClaudePlaner.plan(roh, wunsch: wunsch, katalog: katalog, jetzt: jetzt)
                if neu == nil { planFehler = "Claude hat keinen brauchbaren Plan geschickt. Das ist der Grundplan." }
            } catch {
                planFehler = "Claude war nicht erreichbar. Das ist der Grundplan, du kannst es später neu versuchen."
            }
        }
        trainingsplan = neu ?? TrainingsplanRegeln.grundplan(wunsch, profil: profil, jetzt: jetzt)
        planSichern()
    }

    public func planLoeschen() {
        trainingsplan = nil
        planFehler = nil
        planSichern()
        consumerAnstossen()
    }

    // MARK: Tage

    public func istTrainingstag(_ d: Date) -> Bool {
        TrainingsplanRegeln.istTrainingstag(d, plan: trainingsplan, fest: einstellungen.trainingstage)
    }

    /// Tag, für den gerade ein Vorschlag gilt (heute oder der nächste Trainingstag ab seiner Vorschlagszeit).
    public func vorschlagsTag(jetzt: Date = Zeitgeber.jetzt) -> Date? {
        guard trainingsplan != nil else { return nil }
        return TrainingsplanRegeln.vorschlagsTag(jetzt: jetzt, istTrainingstag: istTrainingstag,
                                                 beginnMinuten: einstellungen.trainingsbeginnMinuten)
    }

    /// Ohne feste Tage: Ist die Woche, nach der gerade gefragt wird, noch offen?
    public func wocheOffen(jetzt: Date = Zeitgeber.jetzt) -> Bool {
        guard let p = trainingsplan, !p.wunsch.festeTage else { return false }
        return p.wochen[TrainingsplanRegeln.wochenSchluessel(TrainingsplanRegeln.frageWoche(jetzt: jetzt))] == nil
    }

    /// Legt die Trainingstage einer Woche fest (ohne feste Tage). Die Tage gelten auch als Vorgabe für Wochen, die noch
    /// nicht beantwortet sind (stehen dann in `Einstellungen.trainingstage`, wie bei festen Tagen).
    public func wocheFestlegen(_ tage: Set<Int>, woche: Date) {
        guard var p = trainingsplan else { return }
        p.wochen[TrainingsplanRegeln.wochenSchluessel(woche)] = tage.sorted()
        // Alte Wochen wegräumen (älter als acht Wochen).
        let grenze = TrainingsplanRegeln.wochenSchluessel(woche.addingTimeInterval(-56 * 86_400))
        p.wochen = p.wochen.filter { $0.key >= grenze }
        trainingsplan = p
        if !tage.isEmpty { einstellungen.trainingstage = tage }
        planSichern()
        consumerAnstossen()
    }

    // MARK: Tagesvorschlag

    /// Sätze der letzten Einheit einer Übung (aus dem Tagesstand).
    func letzteSaetze(_ uebung: String) -> [Satz]? {
        let n = Textform.suche(uebung)
        return standLeser.stand?.training.uebungen.first { Textform.suche($0.uebung) == n }?.letzte?.saetze
    }

    /// Gespeicherter Vorschlag für den Tag, sonst einer nach festen Regeln (nicht gespeichert).
    public func vorschlag(fuer tag: Date) -> TagesVorschlag? {
        guard let p = trainingsplan else { return nil }
        let datum = VertragsZeit.tagText(tag)
        return p.vorschlaege[datum] ?? TrainingsplanRegeln.lokalerVorschlag(p, datum: datum, letzte: letzteSaetze)
    }

    /// Holt den Vorschlag für den Tag: erst nach festen Regeln, dann (wenn möglich) von Claude angepasst. `wunsch`
    /// („heute nur 30 Minuten“, „Schulter tut weh“) erzwingt eine neue Anfrage; ohne Wunsch bleibt ein gespeicherter
    /// Vorschlag stehen. Ein übernommener Vorschlag wird nur mit Wunsch ersetzt (und ist danach nicht mehr übernommen).
    public func vorschlagHolen(fuer tag: Date, wunsch: String? = nil, jetzt: Date = Zeitgeber.jetzt) async {
        guard let p = trainingsplan else { return }
        let datum = VertragsZeit.tagText(tag)
        let mitWunsch = !(wunsch?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        if let alt = p.vorschlaege[datum], !mitWunsch, alt.quelle == .claude || alt.angenommen || !claudePlantAktiv {
            return
        }
        let einheit = p.vorschlaege[datum]?.einheit
        guard let lokal = TrainingsplanRegeln.lokalerVorschlag(p, datum: datum, einheit: einheit, letzte: letzteSaetze)
        else { return }
        var ergebnis = lokal
        if claudePlantAktiv, let dienst = claudePlaner, claudeFreiHeute(jetzt: jetzt) > 0 {
            planFehler = nil
            planArbeitet = true
            claudeZaehlen(1, jetzt: jetzt)
            let tagText = Calendar.current.istHeute(tag, jetzt: jetzt) ? "heute"
                : tag.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_DE")))
            let frage = ClaudePlaner.tagFrage(p, lokal: lokal, tag: tagText,
                                              verlauf: ClaudePlaner.verlauf(standLeser.stand?.training.einheiten ?? []),
                                              wunsch: wunsch, profil: einstellungen.profil)
            do {
                let roh = try await dienst.tag(frage: frage)
                if let v = ClaudePlaner.tag(roh, lokal: lokal, emsPlan: p.nurEMS, katalog: uebungsKatalog) { ergebnis = v }
            } catch {
                planFehler = "Claude war nicht erreichbar, das ist der Vorschlag aus deinem Plan."
            }
            planArbeitet = false
        }
        // Inzwischen geändert (anderer Plan)? Dann nicht überschreiben.
        guard var aktuell = trainingsplan, aktuell.erstellt == p.erstellt else { return }
        aktuell.vorschlaege[datum] = ergebnis
        trainingsplan = aktuell
        planSichern()
    }

    /// Speichert einen angepassten Vorschlag (ohne ihn zu übernehmen).
    public func vorschlagSpeichern(_ v: TagesVorschlag) {
        guard var p = trainingsplan else { return }
        p.vorschlaege[v.datum] = v
        trainingsplan = p
        planSichern()
        if v.angenommen { consumerAnstossen() }
    }

    /// Übernimmt den Vorschlag: Er wird zum Plan des Tages („Heute geplant“), die nächste Einheit rückt nach.
    public func vorschlagUebernehmen(_ v: TagesVorschlag, jetzt: Date = Zeitgeber.jetzt) {
        var v = v
        v.angenommen = true
        guard var p = trainingsplan else { return }
        p.vorschlaege[v.datum] = v
        // Alte Vorschläge wegräumen (älter als 60 Tage).
        let grenze = VertragsZeit.tagText(jetzt.addingTimeInterval(-60 * 86_400))
        p.vorschlaege = p.vorschlaege.filter { $0.key >= grenze }
        trainingsplan = p
        planSichern()
        consumerAnstossen()
    }

    /// Übernommene Vorschläge als Tagespläne für den Stand (Datum → Plan).
    func tagesplaeneFuerStand() -> [String: TagesPlan] {
        var r: [String: TagesPlan] = [:]
        for (d, v) in trainingsplan?.vorschlaege ?? [:] where v.angenommen && !v.uebungen.isEmpty { r[d] = v.alsTagesPlan }
        return r
    }
}
