import Foundation

/// Grober Gerätetyp aus den Vision-Etiketten eines Fotos (rein, getestet). Unsicher → geringe `sicherheit`.
public struct Geraetetyp: Hashable, Sendable, Codable {
    public var typ: KatalogUebung.Geraet
    /// 0…1
    public var sicherheit: Double

    public init(typ: KatalogUebung.Geraet, sicherheit: Double) { self.typ = typ; self.sicherheit = sicherheit }

    /// Vision-Kennungen → Gerätetyp. Nur echte Kennungen aus dem Vision-Katalog; Gewichtsstapel und Seilzüge erkennt
    /// Vision nicht eigens („machine“), darum ist „kabel“ nie sicher.
    static let zuordnung: [String: (KatalogUebung.Geraet, Double)] = [
        "dumbbell": (.kurzhantel, 1), "kettlebell": (.kurzhantel, 0.6),
        "barbell": (.langhantel, 1), "weight_lifting": (.langhantel, 0.4),
        "rowing_machine": (.maschine, 0.8), "machine": (.maschine, 0.5), "treadmill": (.maschine, 0.5),
        "gymnastics": (.koerper, 0.6), "yoga": (.koerper, 0.6), "mat": (.koerper, 0.5),
    ]

    /// Wahrscheinlichster Typ aus allen Fotos einer Gruppe (Etiketten zusammen). `nil`, wenn nichts passt.
    public static func aus(_ etiketten: [[Etikett]]) -> Geraetetyp? {
        var punkte: [KatalogUebung.Geraet: Double] = [:]
        for liste in etiketten {
            for e in liste {
                guard let (typ, gewicht) = zuordnung[e.name] else { continue }
                punkte[typ, default: 0] = max(punkte[typ, default: 0], e.sicherheit * gewicht)
            }
        }
        guard let bester = punkte.max(by: { $0.value < $1.value }), bester.value >= 0.1 else { return nil }
        let zweiter = punkte.filter { $0.key != bester.key }.map(\.value).max() ?? 0
        // Sicherheit: Stärke des besten Signals, verringert um Konkurrenz.
        let s = min(1, max(0, bester.value - 0.5 * zweiter) * 1.6)
        return Geraetetyp(typ: bester.key, sicherheit: s)
    }

    /// Passt der Katalog-Gerätetyp? Langhantel/Kurzhantel ähneln sich, Maschine/Kabel auch (halbe Übereinstimmung).
    static func passung(_ foto: KatalogUebung.Geraet, _ katalog: KatalogUebung.Geraet?) -> Double {
        guard let katalog else { return 0 }
        if foto == katalog { return 1 }
        let maschinen: Set<KatalogUebung.Geraet> = [.maschine, .kabel, .maschineUnterstuetzt]
        let hanteln: Set<KatalogUebung.Geraet> = [.kurzhantel, .langhantel]
        if maschinen.contains(foto) && maschinen.contains(katalog) { return 0.3 }
        if hanteln.contains(foto) && hanteln.contains(katalog) { return -0.3 }
        return -1
    }
}

/// Signale für die Übungswahl zu einem Foto bzw. einer Foto-Gruppe.
public struct Uebungssignale: Sendable {
    /// Kleinster Merkmalsabstand je Übung (gemerkte Fotos früherer Einheiten).
    public var abstaende: [String: Float] = [:]
    public var geraetetyp: Geraetetyp?
    /// Heutiger Trainingstag im Katalogformat („mo“, „mi“, „fr“) oder `nil`.
    public var tag: String?
    /// Übungen, zu denen heute schon Sätze gespeichert sind.
    public var erledigt: Set<String> = []
    /// Wie oft und wann zuletzt (eigene Einträge).
    public var haeufigkeit: [String: Int] = [:]
    public var planHeute: [String] = []
    /// A9: Übung → Stärke 0…1 aus gelerntem Text (Schilder früherer Fotos dieser Übung).
    public var textGelernt: [String: Double] = [:]
    /// A9: Übung → Stärke 0…1 aus Text auf dem Foto, der zu einem Katalognamen/Synonym passt.
    public var textKatalog: [String: Double] = [:]
    /// A9: Übung → Wahrscheinlichkeit als nächste Übung (gelernte Reihenfolge).
    public var reihenfolge: [String: Double] = [:]
    /// Zuletzt abgeschlossene Übung heute und Name des Wochentags (für die Begründung).
    public var zuletzt: String?
    public var wochentagName: String?

    public init() {}
}

/// Rangfolge der Katalog-Übungen (rein, getestet).
public enum Uebungsrangfolge {
    public struct Treffer: Equatable, Sendable {
        public var uebung: KatalogUebung
        public var punkte: Double
        public var quelle: UebungsQuelle
        /// Warum vorgeschlagen (A9), z. B. „Schild erkannt“, „kommt freitags nach Latziehen“.
        public var grund: String? = nil
    }

    /// Ab diesem Abstand gilt ein gemerktes Foto als „dasselbe Gerät“ (wie `Uebungsvorschlaege.standardSchwelle`).
    public static let aehnlichSchwelle: Float = 0.45
    /// Vorauswahl nur, wenn die beste Übung mindestens so viele Punkte hat (Tag + noch nicht gemacht = 1,5).
    public static let vorauswahlMindestens = 1.5
    /// Größe des Abschnitts „Passt wahrscheinlich“.
    public static let wahrscheinlichAnzahl = 6

    static func schluessel(_ s: String) -> String { Uebungsname.schluessel(s) }

    /// Gewichte (A9): gelernter Text > Katalog-Text > Reihenfolge > Wochentag > Bildähnlichkeit (laut A8 schwach) >
    /// Häufigkeit. Gerätetyp und „heute schon gemacht“ wirken zusätzlich.
    public enum Gewicht {
        public static let textGelernt = 6.0
        public static let textKatalog = 4.0
        public static let reihenfolge = 2.5
        public static let tag = 1.0
        public static let aehnlichkeit = 0.8
        public static let geraetetyp = 1.0
        public static let haeufigkeitMax = 0.3
    }

    public static func punkte(_ k: KatalogUebung, _ s: Uebungssignale) -> (Double, UebungsQuelle) {
        let b = bewertung(k, s)
        return (b.punkte, b.quelle)
    }

    static func wert(_ d: [String: Double], _ n: String) -> Double {
        d.first { schluessel($0.key) == n }?.value ?? 0
    }

    /// Punkte, Quelle und Begründung (stärkster Beitrag).
    public static func bewertung(_ k: KatalogUebung, _ s: Uebungssignale) -> (punkte: Double, quelle: UebungsQuelle, grund: String?) {
        let n = schluessel(k.uebung)
        var p = 0.0
        var quelle: UebungsQuelle = .plan
        var beitraege: [(Double, String)] = []
        let gelernt = wert(s.textGelernt, n) * Gewicht.textGelernt
        if gelernt > 0 { p += gelernt; quelle = .aehnlichkeit; beitraege.append((gelernt, "Schild wiedererkannt")) }
        let katalog = wert(s.textKatalog, n) * Gewicht.textKatalog
        if katalog > 0 { p += katalog; quelle = .aehnlichkeit; beitraege.append((katalog, "Schild erkannt")) }
        let folge = wert(s.reihenfolge, n) * Gewicht.reihenfolge
        if folge > 0 {
            p += folge
            let tag = s.wochentagName.map { " \($0)" } ?? ""
            beitraege.append((folge, s.zuletzt.map { "kommt\(tag) nach \($0)" } ?? "kommt\(tag) meist zuerst"))
        }
        if let d = s.abstaende.first(where: { schluessel($0.key) == n })?.value, d < aehnlichSchwelle {
            let x = Gewicht.aehnlichkeit * Double(1 - d / aehnlichSchwelle) + 0.2
            p += x
            if quelle == .plan { quelle = .aehnlichkeit }
            beitraege.append((x, "Foto ähnelt einem früheren"))
        }
        if let g = s.geraetetyp {
            let x = Gewicht.geraetetyp * g.sicherheit * Geraetetyp.passung(g.typ, k.geraet)
            p += x
            if x > 0 { beitraege.append((x, "passt zum Gerät auf dem Foto")) }
        }
        if let tag = s.tag, k.tag == tag {
            p += Gewicht.tag
            beitraege.append((Gewicht.tag, "üblich\(s.wochentagName.map { " \($0)" } ?? " heute")"))
        }
        let erledigt = s.erledigt.contains { schluessel($0) == n }
        p += erledigt ? -2 : 0.5
        if let i = s.planHeute.firstIndex(where: { schluessel($0) == n }) {
            p += 0.3 - Double(i) * 0.01
            beitraege.append((0.3, "im Plan für heute"))
        }
        if let h = s.haeufigkeit.first(where: { schluessel($0.key) == n })?.value {
            p += min(Gewicht.haeufigkeitMax, Double(h) * 0.05)
        }
        return (p, quelle, beitraege.max { $0.0 < $1.0 }?.1)
    }

    /// Alle Katalog-Übungen, wahrscheinlichste zuerst (bei Gleichstand Katalog-Reihenfolge).
    public static func sortiere(_ katalog: [KatalogUebung], _ s: Uebungssignale) -> [Treffer] {
        katalog.enumerated()
            .map { i, k -> (Int, Treffer) in
                let b = bewertung(k, s)
                return (i, Treffer(uebung: k, punkte: b.punkte, quelle: b.quelle, grund: b.grund))
            }
            .sorted { $0.1.punkte != $1.1.punkte ? $0.1.punkte > $1.1.punkte : $0.0 < $1.0 }
            .map(\.1)
    }

    /// Vorausgewählte Übung oder `nil` („Übung offen“).
    public static func vorauswahl(_ katalog: [KatalogUebung], _ s: Uebungssignale) -> Treffer? {
        guard let t = sortiere(katalog, s).first, t.punkte >= vorauswahlMindestens else { return nil }
        return t
    }
}

/// Die offene Übung (rein, getestet): Sätze, die vorbelegt bzw. schon bestätigt sind. In `Eingang/` gehen nur
/// bestätigte Sätze; Vorbelegtes bleibt lokal (UserDefaults), bis der Nutzer „Satz geschafft“ tippt.
public struct OffeneUebung: Codable, Equatable, Sendable {
    public struct PlanSatz: Codable, Equatable, Sendable {
        public var gewichtKg: Double?
        public var wiederholungen: Int?
        public var bestaetigt: Bool
        /// Wann der Satz zum ersten Mal abgehakt wurde (bleibt beim späteren Korrigieren stehen).
        public var um: Date?

        public init(gewichtKg: Double?, wiederholungen: Int?, bestaetigt: Bool = false, um: Date? = nil) {
            self.gewichtKg = gewichtKg; self.wiederholungen = wiederholungen; self.bestaetigt = bestaetigt; self.um = um
        }
    }

    /// Nach so langer Zeit ohne Änderung gilt die Übung als beendet.
    public static let ablauf: TimeInterval = 20 * 60
    /// Nach „Kamera“ aus der Sätze-Ansicht gehört das nächste Foto (z. B. Gewichtsstapel) noch zu dieser Übung.
    public static let fortsetzenFenster: TimeInterval = 3 * 60

    public var traegerId: String
    public var uebung: String?
    public var uebungQuelle: UebungsQuelle
    /// Werte nur geschätzt (Katalog „schaetzung“ bzw. nichts bekannt).
    public var geschaetzt: Bool
    public var geraet: KatalogUebung.Geraet?
    public var schritt: Double
    public var saetze: [PlanSatz]
    public var geaendert: Date
    /// Bis wann ein neues Foto noch zu dieser Übung gehört (nach „Kamera“).
    public var fortsetzenBis: Date?
    /// Warum die Übung vorgeschlagen ist (A9), z. B. „Schild erkannt“.
    public var grund: String?
    /// Gewicht vom Hantel-Aufdruck gelesen (A9) – nur ein Vorschlag.
    public var gewichtVomFoto: Double?
    /// Vision hat das Foto selbst als Training erkannt (nicht nur der Modus). Ohne bestätigten Satz poppt die Übung
    /// beim nächsten Öffnen nur dann wieder auf.
    public var klarTraining: Bool?
    /// Vertrag 1.9: Supersatz oder Verbundsatz; `nil` = eine einzelne Übung.
    public var verbund: Verbundart?
    /// Dauer, Tempo, Steigung, wenn die Übung keine Sätze hat (Laufband, Dehnen …).
    public var ausdauer: Ausdauer?
    /// Ist die angezeigte Übung eine ohne Sätze?
    public var istAusdauer: Bool { Ausdauer.ist(uebung) }

    /// Dauer, Tempo oder Steigung ändern (`nil` löscht den Wert).
    public mutating func setzeAusdauer(_ a: Ausdauer, jetzt: Date) {
        ausdauer = a
        geaendert = jetzt
    }
    /// Die gerade nicht angezeigte Übung des Verbunds. Die Felder oben gehören immer zur angezeigten Übung,
    /// darum funktionieren alle Änderungen für beide Seiten gleich.
    public var andere: AndereSeite?
    /// Wird gerade die zweite Übung angezeigt?
    public var zeigtZweite: Bool?
    /// Der Nutzer hat Supersatz/Verbundsatz getippt: Das nächste Foto (bis `fortsetzenBis`) zeigt die zweite Übung.
    public var wartetAufZweite: Verbundart?
    /// Fotos der zweiten Übung. Sie liegen in derselben Gruppe, dürfen aber nie für die erste Übung gelernt werden.
    public var zweiteFotos: [String]?

    /// Art des Verbunds, solange die Kamera auf das Foto der zweiten Übung wartet.
    public func wartetAufZweitesFoto(jetzt: Date) -> Verbundart? {
        guard let art = wartetAufZweite, let bis = fortsetzenBis, jetzt <= bis else { return nil }
        return art
    }

    /// Foto der zweiten Übung ist weg: Ohne weiteres Foto und ohne geschafften Satz fällt die zweite Übung wieder weg.
    public mutating func zweitesFotoEntfernen(_ id: String, jetzt: Date) {
        guard var fotos = zweiteFotos, fotos.contains(id) else { return }
        fotos.removeAll { $0 == id }
        zweiteFotos = fotos.isEmpty ? nil : fotos
        if fotos.isEmpty { entferneZweite(jetzt: jetzt) }
    }

    /// Ein Satz per Sprache: Werte setzen und bestätigen. Gibt die Nummer des Satzes zurück.
    @discardableResult
    public mutating func satzPerSprache(gewichtKg: Double?, wiederholungen w: Int?, jetzt: Date) -> Int {
        if aktuellerSatz == nil { satzDazu(jetzt: jetzt) }
        let i = aktuellerSatz ?? max(0, saetze.count - 1)
        if let gewichtKg { setzeGewicht(min(max(0, gewichtKg), 500), abSatz: i, jetzt: jetzt) }
        if let w { saetze[i].wiederholungen = max(1, min(100, w)) }
        bestaetigeUndWeiter(satz: i, jetzt: jetzt)
        return i + 1
    }

    /// Zuletzt bestätigten Satz wieder öffnen, im Verbund auf der Seite, die zuletzt dran war.
    @discardableResult
    public mutating func letztenSatzOeffnen(jetzt: Date) -> Int? {
        if let a = andere, a.bestaetigt > 0, a.bestaetigt >= bestaetigteSaetze.count { tauscheSeiten() }
        guard let i = saetze.lastIndex(where: \.bestaetigt) else { return nil }
        oeffne(satz: i, jetzt: jetzt)
        return i + 1
    }

    /// Die nicht angezeigte Seite eines Verbunds.
    public struct AndereSeite: Codable, Equatable, Sendable {
        public var uebung: String?
        public var uebungQuelle: UebungsQuelle
        public var geschaetzt: Bool
        public var geraet: KatalogUebung.Geraet?
        public var schritt: Double
        public var saetze: [PlanSatz]
        public var grund: String?
        public var gewichtVomFoto: Double?

        public var bestaetigt: Int { saetze.filter(\.bestaetigt).count }
        public var hatOffenenSatz: Bool { saetze.contains { !$0.bestaetigt } }
    }

    public var aufZweiter: Bool { zeigtZweite == true }

    /// Soll die App die Übung beim Öffnen von selbst wieder zeigen?
    public var wiederZeigen: Bool {
        !bestaetigteSaetze.isEmpty || (andere?.bestaetigt ?? 0) > 0 || uebungQuelle == .nutzer || klarTraining == true
    }

    /// Dieselbe Übung, aber mit der ersten Übung als angezeigter Seite.
    public var aufHaupt: OffeneUebung {
        guard aufZweiter else { return self }
        var h = self
        h.tauscheSeiten()
        return h
    }

    private mutating func tauscheSeiten() {
        guard let a = andere else { return }
        andere = AndereSeite(uebung: uebung, uebungQuelle: uebungQuelle, geschaetzt: geschaetzt, geraet: geraet,
                             schritt: schritt, saetze: saetze, grund: grund, gewichtVomFoto: gewichtVomFoto)
        uebung = a.uebung; uebungQuelle = a.uebungQuelle; geschaetzt = a.geschaetzt; geraet = a.geraet
        schritt = a.schritt; saetze = a.saetze; grund = a.grund; gewichtVomFoto = a.gewichtVomFoto
        zeigtZweite = !aufZweiter
    }

    /// Zwischen den beiden Übungen des Verbunds wechseln.
    public mutating func wechsleSeite(jetzt: Date) {
        guard andere != nil else { return }
        tauscheSeiten()
        geaendert = jetzt
    }

    /// Zweite Übung anlegen. `vorlage` liefert Name, Gerät und Vorbelegung.
    public mutating func setzeZweite(_ art: Verbundart, vorlage v: OffeneUebung, anzeigen: Bool = true, jetzt: Date) {
        if aufZweiter { tauscheSeiten() }
        verbund = art
        andere = AndereSeite(uebung: v.uebung, uebungQuelle: v.uebungQuelle, geschaetzt: v.geschaetzt, geraet: v.geraet,
                             schritt: v.schritt, saetze: v.saetze, grund: nil, gewichtVomFoto: nil)
        if anzeigen { tauscheSeiten() }
        geaendert = jetzt
    }

    /// Zweite Übung wieder entfernen, solange sie keinen geschafften Satz hat.
    public mutating func entferneZweite(jetzt: Date) {
        if aufZweiter {
            guard bestaetigteSaetze.isEmpty else { return }
            tauscheSeiten()
        } else if (andere?.bestaetigt ?? 0) > 0 {
            return
        }
        andere = nil
        verbund = nil
        zeigtZweite = nil
        geaendert = jetzt
    }

    // MARK: Sperrbildschirm (Live-Aktivität)

    /// Lässt sich der aktuelle Satz vom Sperrbildschirm aus abhaken? Nicht bei Übungen ohne Sätze (Laufband, Dehnen).
    public var satzVonKarteMoeglich: Bool { aktuellerSatz != nil && !istAusdauer }

    /// Werte, mit denen „Satz fertig“ auf dem Sperrbildschirm den aktuellen Satz einträgt: Gewicht und Wiederholungen des
    /// letzten geschafften Satzes dieser Übung, sonst die Vorbelegung des Satzes. Ändern geht nur in der App.
    public var kartenWerte: (gewichtKg: Double?, wiederholungen: Int?)? {
        guard satzVonKarteMoeglich, let i = aktuellerSatz else { return nil }
        // Ohne Wiederholungen nimmt `bestaetige` 10; die Karte zeigt das schon vorher.
        if let letzter = saetze[..<i].last(where: \.bestaetigt) {
            return (letzter.gewichtKg, letzter.wiederholungen ?? saetze[i].wiederholungen ?? 10)
        }
        return (saetze[i].gewichtKg, saetze[i].wiederholungen ?? 10)
    }

    /// „Satz fertig“ auf dem Sperrbildschirm: trägt `kartenWerte` in den aktuellen Satz ein und bestätigt ihn (im Verbund
    /// kommt danach die andere Übung dran). Gibt die Nummer des Satzes zurück, `nil` ohne offenen Satz.
    @discardableResult
    public mutating func satzVonKarte(jetzt: Date) -> Int? {
        guard let w = kartenWerte, let i = aktuellerSatz else { return nil }
        if saetze[i].gewichtKg != w.gewichtKg { setzeGewicht(w.gewichtKg, abSatz: i, jetzt: jetzt) }
        if let wdh = w.wiederholungen { saetze[i].wiederholungen = wdh }
        bestaetigeUndWeiter(satz: i, jetzt: jetzt)
        return i + 1
    }

    /// „Satz geschafft“ im Verbund: danach kommt die andere Übung dran, solange sie noch einen offenen Satz hat.
    public mutating func bestaetigeUndWeiter(satz i: Int, jetzt: Date) {
        bestaetige(satz: i, jetzt: jetzt)
        if andere?.hatOffenenSatz == true { tauscheSeiten() }
    }

    public init(traegerId: String, uebung: String?, uebungQuelle: UebungsQuelle, geschaetzt: Bool,
                geraet: KatalogUebung.Geraet?, schritt: Double, saetze: [PlanSatz], geaendert: Date) {
        self.traegerId = traegerId; self.uebung = uebung; self.uebungQuelle = uebungQuelle; self.geschaetzt = geschaetzt
        self.geraet = geraet; self.schritt = schritt; self.saetze = saetze; self.geaendert = geaendert
    }

    public static let standardSaetze = 5

    /// Vorbelegung aus dem Katalog (bzw. vorhandenen Sätzen beim Ändern).
    public static func neu(traegerId: String, treffer: KatalogUebung?, quelle: UebungsQuelle?, vorhandene: TrainingsAngabe?,
                           ersatzGewicht: Double?, jetzt: Date) -> OffeneUebung {
        let v = treffer?.vorschlag
        let anzahl = max(1, v?.saetze ?? standardSaetze)
        let gewicht = treffer?.geraet == .koerper ? 0 : (v?.gewichtKg ?? ersatzGewicht)
        var saetze = Array(repeating: PlanSatz(gewichtKg: gewicht, wiederholungen: v?.wiederholungen), count: anzahl)
        if let vorhandene, !vorhandene.saetze.isEmpty {
            let bestaetigt = vorhandene.saetze.map { PlanSatz(gewichtKg: $0.gewichtKg, wiederholungen: $0.wiederholungen, bestaetigt: true, um: $0.um) }
            let letzter = vorhandene.saetze.last
            let rest = max(0, anzahl - bestaetigt.count)
            saetze = bestaetigt + Array(repeating: PlanSatz(gewichtKg: letzter?.gewichtKg, wiederholungen: letzter?.wiederholungen), count: rest)
        }
        let uebung = vorhandene?.uebung ?? treffer?.uebung
        let q: UebungsQuelle = vorhandene?.uebung != nil ? (vorhandene?.uebungQuelle ?? .nutzer) : (uebung == nil ? .offen : (quelle ?? .plan))
        return OffeneUebung(traegerId: traegerId, uebung: uebung, uebungQuelle: q,
                            geschaetzt: vorhandene?.saetze.isEmpty == false ? false : (v?.geschaetzt ?? true),
                            geraet: treffer?.geraet, schritt: (treffer?.schrittKg).flatMap { $0 > 0 ? $0 : nil } ?? 2.5,
                            saetze: saetze, geaendert: jetzt)
    }

    /// Erster noch nicht bestätigter Satz (der „aktuelle“).
    public var aktuellerSatz: Int? { saetze.firstIndex { !$0.bestaetigt } }

    public var bestaetigteSaetze: [Satz] {
        saetze.filter(\.bestaetigt).map { Satz(gewichtKg: $0.gewichtKg, wiederholungen: $0.wiederholungen ?? 0, um: $0.um) }
    }

    /// Was in den Eintrag geschrieben wird: nur bestätigte Sätze, die erste Übung immer als Hauptübung.
    public var angabe: TrainingsAngabe {
        let h = aufHaupt
        var zweite: ZweiteUebungAngabe?
        if let art = h.verbund, let z = h.andere, z.bestaetigt > 0 {
            let s = z.saetze.filter(\.bestaetigt).map { Satz(gewichtKg: $0.gewichtKg, wiederholungen: $0.wiederholungen ?? 0, um: $0.um) }
            zweite = ZweiteUebungAngabe(art: art, uebung: z.uebung, uebungQuelle: z.uebungQuelle, saetze: s)
        }
        // Laufband, Dehnen und Ähnliches: keine Sätze, dafür Dauer und was der Nutzer sonst angibt (auch wenn noch leer).
        if h.verbund == nil, Ausdauer.ist(h.uebung) {
            return TrainingsAngabe(uebung: h.uebung, uebungQuelle: h.uebungQuelle, saetze: [], ausdauer: h.ausdauer ?? Ausdauer())
        }
        return TrainingsAngabe(uebung: h.uebung, uebungQuelle: h.uebungQuelle, saetze: h.bestaetigteSaetze, zweite: zweite)
    }

    public func abgelaufen(jetzt: Date) -> Bool { jetzt.timeIntervalSince(geaendert) > Self.ablauf }

    // MARK: Änderungen

    public mutating func wiederholungen(satz i: Int, _ richtung: Int, jetzt: Date) {
        guard saetze.indices.contains(i) else { return }
        let alt = saetze[i].wiederholungen ?? saetze[..<i].compactMap(\.wiederholungen).last ?? 10
        let neu = saetze[i].wiederholungen == nil && richtung > 0 ? alt : alt + richtung
        saetze[i].wiederholungen = max(1, min(100, neu))
        geaendert = jetzt
    }

    /// Gewicht bei Satz `i` ändern: gilt für ihn und alle folgenden, noch nicht bestätigten Sätze.
    public mutating func setzeGewicht(_ g: Double?, abSatz i: Int, jetzt: Date) {
        guard saetze.indices.contains(i) else { return }
        saetze[i].gewichtKg = g
        for j in saetze.indices where j > i && !saetze[j].bestaetigt { saetze[j].gewichtKg = g }
        geaendert = jetzt
    }

    public mutating func gewicht(satz i: Int, _ richtung: Int, jetzt: Date) {
        guard saetze.indices.contains(i) else { return }
        let neu = SatzEingabe_naechstesGewicht(saetze[i].gewichtKg, richtung: richtung, schritt: schritt)
        setzeGewicht(neu, abSatz: i, jetzt: jetzt)
    }

    /// „Satz geschafft“: bestätigt den Satz mit den angezeigten Werten; die folgenden übernehmen die Wiederholungen,
    /// wenn sie noch keine haben.
    public mutating func bestaetige(satz i: Int, jetzt: Date) {
        guard saetze.indices.contains(i) else { return }
        if saetze[i].wiederholungen == nil {
            saetze[i].wiederholungen = saetze[..<i].compactMap(\.wiederholungen).last ?? 10
        }
        saetze[i].bestaetigt = true
        if saetze[i].um == nil { saetze[i].um = jetzt }
        if i + 1 < saetze.count, saetze[i + 1].wiederholungen == nil {
            saetze[i + 1].wiederholungen = saetze[i].wiederholungen
        }
        geaendert = jetzt
    }

    /// Bestätigten Satz wieder öffnen (zum Korrigieren).
    public mutating func oeffne(satz i: Int, jetzt: Date) {
        guard saetze.indices.contains(i) else { return }
        saetze[i].bestaetigt = false
        geaendert = jetzt
    }

    public mutating func satzDazu(jetzt: Date) {
        let l = saetze.last
        saetze.append(PlanSatz(gewichtKg: l?.gewichtKg, wiederholungen: l?.wiederholungen))
        geaendert = jetzt
    }

    public mutating func letztenWeg(jetzt: Date) {
        guard saetze.count > 1, saetze.last?.bestaetigt == false else { return }
        saetze.removeLast()
        geaendert = jetzt
    }

    /// Der Nutzer wählt eine Übung (oder „erkennt Claude“): Vorbelegung neu aus dem Katalog für noch offene Sätze.
    public mutating func waehle(_ k: KatalogUebung?, name: String?, jetzt: Date) {
        uebung = k?.uebung ?? name
        uebungQuelle = uebung == nil ? .offen : .nutzer
        geraet = k?.geraet
        schritt = (k?.schrittKg).flatMap { $0 > 0 ? $0 : nil } ?? schritt
        if let v = k?.vorschlag {
            geschaetzt = v.geschaetzt
            let g = k?.geraet == .koerper ? 0 : v.gewichtKg
            for j in saetze.indices where !saetze[j].bestaetigt {
                if g != nil || k?.geraet == .koerper { saetze[j].gewichtKg = g }
                if let w = v.wiederholungen { saetze[j].wiederholungen = w }
            }
            let ziel = max(v.saetze ?? saetze.count, saetze.filter(\.bestaetigt).count)
            while saetze.count < ziel {
                saetze.append(PlanSatz(gewichtKg: saetze.last?.gewichtKg ?? g, wiederholungen: saetze.last?.wiederholungen ?? v.wiederholungen))
            }
        }
        geaendert = jetzt
    }
}

/// Gewichtsraster (wie `SatzEingabe.naechstesGewicht`, im Kern nutzbar).
func SatzEingabe_naechstesGewicht(_ g: Double?, richtung: Int, schritt: Double) -> Double? {
    guard let g else { return richtung > 0 ? schritt : nil }
    guard richtung != 0, schritt > 0 else { return g }
    let raster = g / schritt
    let aufRaster = abs(raster - raster.rounded()) < 0.0001
    var neu = aufRaster ? (raster.rounded() + Double(richtung)) * schritt
                        : (richtung > 0 ? raster.rounded(.up) : raster.rounded(.down)) * schritt
    neu = (neu * 100).rounded() / 100
    return min(max(0, neu), 500)
}
