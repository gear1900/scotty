import Foundation

// Spur E: Trainingsteil des Tagesstands (`stand.py → trainings_daten, plan_heute, katalog, einheiten`).
// Quelle sind die Einträge selbst (`Eintrag.training`), nicht `training.csv`.

/// Trainings je Tag aus den Einträgen und alles, was `stand.json → training` daraus macht.
struct TrainingsRechnung {
    let tage: TagRechner
    let katalog: KatalogIndex
    /// Tag -> Übungen in der Reihenfolge des Trainings.
    private(set) var proTag: [String: [EinheitsUebung]] = [:]
    /// Übung -> Muskelgruppe (nur Katalogübungen).
    private(set) var gruppen: [String: String] = [:]
    private(set) var trainingstage: Set<String> = []
    /// Eintrag-id -> Ergebnis-Satz für Einträge mit Sätzen bzw. weitere Fotos derselben Übung.
    private(set) var verarbeitet: [String: String] = [:]

    /// Muskeln, die die App kennt (Vertrag 1.21, wie `stand.py → MUSKELN`).
    static let muskeln: Set<String> = ["brust", "schulter_vorn", "schulter_seite", "schulter_hinten", "schultern", "bizeps",
                                       "armbeuger", "trizeps", "unterarme", "bauch", "oberer_ruecken", "lat",
                                       "unterer_ruecken", "gesaess", "quadrizeps", "adduktoren", "beinbeuger", "waden"]

    /// `eintraege`: nicht gelöscht, älteste zuerst, je mit Bio-Tag und Wertung.
    init(eintraege: [(Eintrag, String, GeraeteZentrale.Wertung?)], katalog: KatalogIndex, tage: TagRechner) {
        self.tage = tage
        self.katalog = katalog
        var traegerName: [String: String] = [:]
        for (e, tag, w) in eintraege {
            if let t = e.training {
                guard let u = t.uebung else { continue } // Übung offen: wartet
                let erste = normal(u)
                let saetze1 = Self.saetze(t.saetze)
                let zweite = t.zweite.flatMap { z in z.uebung.map { (z, normal($0), Self.saetze(z.saetze)) } }
                guard t.ausdauer != nil || !saetze1.isEmpty || zweite.map({ !$0.2.isEmpty }) == true else { continue }
                let uhr = tage.uhrzeit(e.aufgenommen)
                var a = EinheitsUebung(uebung: erste, saetze: t.ausdauer == nil ? saetze1 : [], uhrzeit: uhr,
                                       dauerMin: t.ausdauer?.dauerMin)
                var ergebnis = erste + " · " + (t.ausdauer.map(\.text) ?? Self.satzText(saetze1))
                if case let (z, name, s)? = zweite {
                    a.verbund = z.art; a.partner = name
                    ergebnis += " · \(z.art.titel) mit \(name) \(Self.satzText(s))"
                    hinzu(tag, a)
                    hinzu(tag, EinheitsUebung(uebung: name, saetze: s, uhrzeit: uhr, verbund: z.art, partner: erste))
                } else {
                    hinzu(tag, a)
                }
                trainingstage.insert(tag)
                verarbeitet[e.id] = ergebnis
                if let g = e.gruppe, traegerName[g] == nil { traegerName[g] = erste }
            } else if let w, w.art == .training, e.gruppe == nil,
                      w.trainingDauerMin != nil || !w.beschreibung.trimmingCharacters(in: .whitespaces).isEmpty {
                // Text-Training ohne Sätze („Laufband 10 min“): zählt als Trainingstag, Ergebnis aus der Wertung.
                let name = textName(notiz: e.notiz, beschreibung: w.beschreibung)
                guard !name.isEmpty else { continue }
                hinzu(tag, EinheitsUebung(uebung: name, saetze: [], uhrzeit: tage.uhrzeit(e.aufgenommen), dauerMin: w.trainingDauerMin))
                trainingstage.insert(tag)
            }
        }
        // Weitere Fotos derselben Übung (Vertrag 1.2/1.11): ausgewertet, sobald der Träger Sätze hat.
        for (e, _, _) in eintraege where e.training == nil {
            if let g = e.gruppe, let n = traegerName[g] { verarbeitet[e.id] = "\(n) · weiteres Foto" }
        }
    }

    // MARK: Aufbau

    private mutating func normal(_ roh: String) -> String {
        let t = katalog.normal(roh)
        if let g = t.gruppe, gruppen[t.name] == nil { gruppen[t.name] = g }
        return t.name
    }

    /// Name eines Text-Trainings: Katalogtreffer aus Notiz oder Beschreibung (ohne Zahlen), sonst die Beschreibung.
    private mutating func textName(notiz: String, beschreibung: String) -> String {
        for roh in [notiz, beschreibung] {
            for kandidat in [roh, Self.ohneZahlen(roh)] {
                if let t = katalog.treffer(kandidat) {
                    if let g = t.gruppe { gruppen[t.name] = g }
                    return t.name
                }
            }
        }
        let b = Self.ohneZahlen(beschreibung)
        return b.isEmpty ? Self.ohneZahlen(notiz) : b
    }

    /// Wörter bis zur ersten Zahl („Laufband 10 min“ -> „Laufband“).
    static func ohneZahlen(_ text: String) -> String {
        var woerter: [Substring] = []
        for w in text.split(separator: " ") {
            if w.contains(where: \.isNumber) { break }
            woerter.append(w)
        }
        return woerter.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private mutating func hinzu(_ tag: String, _ u: EinheitsUebung) {
        var liste = proTag[tag] ?? []
        if let i = liste.firstIndex(where: { $0.uebung == u.uebung }) {
            liste[i].saetze += u.saetze
            if let z = u.uhrzeit, liste[i].uhrzeit.map({ z < $0 }) ?? true { liste[i].uhrzeit = z }
            if liste[i].partner == nil, let p = u.partner { liste[i].partner = p; liste[i].verbund = u.verbund }
            if let d = u.dauerMin { liste[i].dauerMin = (liste[i].dauerMin ?? 0) + d }
        } else {
            liste.append(u)
        }
        proTag[tag] = liste
    }

    /// Bestätigte Sätze (leere fallen weg), Gewicht auf 0,1 kg, ohne Uhrzeit (wie `training.csv`).
    static func saetze(_ s: [Satz]) -> [Satz] {
        s.filter { $0.wiederholungen > 0 || ($0.gewichtKg ?? 0) > 0 }
            .map { Satz(gewichtKg: GeraeteZentrale.runde1($0.gewichtKg), wiederholungen: $0.wiederholungen) }
    }

    /// „5 × 10 mit 40 kg“, „3 × 12“ oder „3 Sätze: 40 kg × 10, 42,5 kg × 8, 12 Wdh.“
    static func satzText(_ s: [Satz]) -> String {
        guard let erster = s.first else { return "ohne Sätze" }
        func gewicht(_ g: Double?) -> String? { g.flatMap { $0 > 0 ? "\(Zahlformat.gewicht($0)) kg" : nil } }
        if s.allSatisfy({ $0.gewichtKg == erster.gewichtKg && $0.wiederholungen == erster.wiederholungen }) {
            return "\(s.count) × \(erster.wiederholungen)" + (gewicht(erster.gewichtKg).map { " mit \($0)" } ?? "")
        }
        let teile = s.map { x in gewicht(x.gewichtKg).map { "\($0) × \(x.wiederholungen)" } ?? "\(x.wiederholungen) Wdh." }
        return "\(s.count) Sätze: " + teile.joined(separator: ", ")
    }

    // MARK: Übungsstände

    /// Tage mit Sätzen je Übung (älteste zuerst).
    private func saetzeJeUebung() -> [String: [(tag: String, saetze: [Satz])]] {
        var aus: [String: [(tag: String, saetze: [Satz])]] = [:]
        for tag in proTag.keys.sorted() {
            for u in proTag[tag] ?? [] where !u.saetze.isEmpty { aus[u.uebung, default: []].append((tag, u.saetze)) }
        }
        return aus
    }

    /// `training.uebungen[]`: zuletzt trainierte zuerst, bei gleichem Datum alphabetisch.
    func uebungsStaende() -> [UebungsStand] {
        saetzeJeUebung().compactMap { name, tage -> UebungsStand? in
            guard let letzte = tage.last else { return nil }
            return UebungsStand(uebung: name, muskelgruppe: gruppen[name],
                                letzte: LetzteEinheit(datum: letzte.tag, saetze: letzte.saetze),
                                verlauf: tage.map { Self.verlaufPunkt($0.tag, $0.saetze) })
        }.sorted {
            let a = $0.letzte?.datum ?? "", b = $1.letzte?.datum ?? ""
            return a != b ? a > b : $0.uebung.lowercased() < $1.uebung.lowercased()
        }
    }

    static func verlaufPunkt(_ tag: String, _ s: [Satz]) -> VerlaufsPunkt {
        let bestes = s.compactMap(\.gewichtKg).max()
        let wdh = s.filter { bestes == nil || $0.gewichtKg == bestes }.map(\.wiederholungen)
        let volumen = s.volumenKg
        return VerlaufsPunkt(datum: tag, bestesGewichtKg: GeraeteZentrale.runde1(bestes), besteWiederholungen: wdh.max(),
                             volumenKg: GeraeteZentrale.runde1(volumen))
    }

    // MARK: Plan heute

    /// Sätze der letzten Einheit einer Übung vor `tag`.
    private func letzte(_ name: String, vor tag: String) -> [Satz]? {
        for d in proTag.keys.sorted(by: >) where d < tag {
            if let u = proTag[d]?.first(where: { $0.uebung == name }), !u.saetze.isEmpty { return u.saetze }
        }
        return nil
    }

    /// `training.plan_heute` aus dem Wochenplan, Gewichte nach der letzten Einheit (`stand.py → gewichts_vorschlag`).
    func planHeute(heute: String, plan: GeraetePlan) -> TagesPlan? {
        guard let tag = plan.training.wochenplan[tage.wochentag(heute)] else { return nil }
        let schritt = plan.training.steigerungKg ?? 2.5
        let standard = plan.training.standardSaetze ?? 5
        var uebungen: [PlanUebung] = []
        var hinweise: [String] = []
        for u in tag.uebungen {
            let name = katalog.normal(u.uebung).name
            guard !name.isEmpty else { continue }
            let saetze = u.saetze ?? standard
            let v = Self.gewichtsVorschlag(zielSaetze: saetze, zielWdh: u.wiederholungen, planGewicht: u.gewichtKg,
                                           letzte: letzte(name, vor: heute), schritt: schritt)
            if let h = v.hinweis { hinweise.append("\(name): \(h).") }
            uebungen.append(PlanUebung(uebung: name, saetze: saetze, wiederholungen: v.wiederholungen,
                                       gewichtKg: GeraeteZentrale.runde1(v.gewichtKg)))
        }
        let eigener = tag.hinweis?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hinweis = ((eigener.isEmpty ? [] : [eigener]) + hinweise).joined(separator: " ")
        return TagesPlan(titel: tag.titel ?? "", hinweis: hinweis.isEmpty ? nil : hinweis, uebungen: uebungen)
    }

    /// Häufigster Wert (bei Gleichstand der größte).
    static func haeufigster<T: Hashable & Comparable>(_ werte: [T]) -> T? {
        var zahl: [T: Int] = [:]
        for w in werte { zahl[w, default: 0] += 1 }
        return zahl.max { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key }?.key
    }

    /// Häufigstes Gewicht einer Einheit (bei Gleichstand das größere; `nil` = Gewicht unbekannt).
    static func arbeitsgewicht(_ s: [Satz]) -> Double? {
        var zahl: [Double?: Int] = [:]
        for x in s { zahl[x.gewichtKg, default: 0] += 1 }
        return zahl.max { a, b in
            a.value != b.value ? a.value < b.value : (a.key ?? -1) < (b.key ?? -1)
        }?.key ?? nil
    }

    static func gewichtsVorschlag(zielSaetze: Int, zielWdh: Int?, planGewicht: Double?, letzte: [Satz]?,
                                  schritt: Double) -> (gewichtKg: Double?, wiederholungen: Int?, hinweis: String?) {
        guard let letzte, !letzte.isEmpty else { return (planGewicht, zielWdh, nil) }
        let ziel = zielWdh ?? haeufigster(letzte.map(\.wiederholungen))
        guard let arbeit = letzte.compactMap(\.gewichtKg).max() else { return (planGewicht, ziel, nil) }
        let amMax = letzte.filter { $0.gewichtKg == arbeit }
        let geschafft = ziel.map { z in amMax.count >= max(zielSaetze, 1) && amMax.allSatisfy { $0.wiederholungen >= z } } ?? false
        guard geschafft else { return (arbeit, ziel, nil) }
        if arbeit == 0 { return (0, ziel, "versuch 1 Wdh. mehr") }
        let neu = arbeit + schritt
        return (neu, ziel, "versuch \(Zahlformat.gewicht(neu)) kg")
    }

    // MARK: Katalog

    /// `training.katalog[]` (Vertrag 1.3/1.10/1.20/1.22): Katalog des Plans mit Vorbelegung, dazu Übungen mit Historie,
    /// die nicht im Katalog stehen. Sortiert nach Muskelgruppe und Name.
    func katalogListe(plan: GeraetePlan) -> [KatalogUebung] {
        var letzteJe: [String: [Satz]] = [:]
        for (name, tage) in saetzeJeUebung() { letzteJe[name] = tage.last?.saetze }
        var aus: [KatalogUebung] = []
        for (name, info) in plan.katalog {
            let vorschlag: KatalogUebung.Vorschlag
            if let l = letzteJe[name], !l.isEmpty {
                let arbeit = Self.arbeitsgewicht(l)
                let wdh = l.first { $0.gewichtKg == arbeit }?.wiederholungen
                vorschlag = .init(saetze: l.count, wiederholungen: wdh, gewichtKg: arbeit, quelle: "letztes_mal")
            } else {
                vorschlag = .init(saetze: plan.training.standardSaetze ?? 5, wiederholungen: info.start?.wiederholungen,
                                  gewichtKg: GeraeteZentrale.runde1(info.start?.gewichtKg), quelle: "schaetzung")
            }
            let haupt = info.muskeln.map { $0.haupt.filter { Self.muskeln.contains($0) } }
            let neben = info.muskeln.map { m in m.neben.filter { Self.muskeln.contains($0) && !(haupt ?? []).contains($0) } }
            let hinweis = info.muskeln?.hinweis?.trimmingCharacters(in: .whitespacesAndNewlines)
            let film = info.film?.trimmingCharacters(in: .whitespaces)
            let filmGueltig = film.map { f in !f.isEmpty && f.unicodeScalars.allSatisfy { "abcdefghijklmnopqrstuvwxyz0123456789_-".unicodeScalars.contains($0) } } ?? false
            aus.append(KatalogUebung(uebung: name, muskelgruppe: info.muskelgruppe,
                                     geraet: info.geraet.flatMap(KatalogUebung.Geraet.init(rawValue:)), tag: info.tag,
                                     schrittKg: info.schrittKg, vorschlag: vorschlag, synonyme: info.synonyme,
                                     muskelnHaupt: haupt, muskelnNeben: neben,
                                     muskelHinweis: (hinweis?.isEmpty ?? true) ? nil : hinweis,
                                     tipps: info.tipps, fehler: info.fehler, film: filmGueltig ? film : nil))
        }
        for (name, l) in letzteJe where plan.katalog[name] == nil {
            aus.append(KatalogUebung(uebung: name, muskelgruppe: gruppen[name],
                                     vorschlag: .init(saetze: l.count, wiederholungen: l.first?.wiederholungen,
                                                      gewichtKg: l.first?.gewichtKg, quelle: "letztes_mal")))
        }
        return aus.sorted {
            let a = ($0.muskelgruppe ?? "zz").lowercased(), b = ($1.muskelgruppe ?? "zz").lowercased()
            return a != b ? a < b : $0.uebung.lowercased() < $1.uebung.lowercased()
        }
    }

    // MARK: Einheiten

    /// `training.einheiten[]` ab `ab` (älteste zuerst). Titel aus dem Wochenplan nur, wenn die Einheit dazu passt
    /// (gleiche Übung oder Muskelgruppe), sonst aus den Muskelgruppen.
    func einheiten(ab: String, plan: GeraetePlan) -> [Einheit] {
        proTag.keys.filter { $0 >= ab }.sorted().map { d in
            let us = proTag[d] ?? []
            let geplant = plan.training.wochenplan[tage.wochentag(d)]
            let geplanteNamen = Set((geplant?.uebungen ?? []).map { katalog.normal($0.uebung).name })
            let geplanteGruppen = Set(geplanteNamen.compactMap { gruppen[$0] ?? katalog.gruppe($0) })
            let eigeneGruppen = Set(us.compactMap { gruppen[$0.uebung] })
            let passt = !geplanteNamen.isDisjoint(with: us.map(\.uebung)) || !geplanteGruppen.isDisjoint(with: eigeneGruppen)
            var titel = passt ? geplant?.titel : nil
            if (titel ?? "").isEmpty {
                var gr: [String] = []
                for u in us { if let g = gruppen[u.uebung], !gr.contains(g) { gr.append(g) } }
                titel = gr.isEmpty ? nil : gr.joined(separator: " + ")
            }
            return Einheit(datum: d, titel: titel, uebungen: us)
        }
    }
}
