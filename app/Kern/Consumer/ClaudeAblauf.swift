import Foundation

// Kontrolle durch Claude im Durchgang der Consumer-Fassung (siehe `ClaudeKontrolle`). Läuft nach der Auswertung auf
// dem Gerät und vor dem Tagesstand: Der Tag rechnet dann schon mit Claudes Werten.
extension ScottyKern {
    /// Kontrolle durch Claude eingeschaltet und auf diesem Gerät möglich?
    public var claudeAktiv: Bool {
        // `claudeDienst` gibt es nur in der echten App auf einem echten Gerät (Tests setzen einen eigenen).
        einstellungen.claudePruefen && einstellungen.claudeZugestimmt && claudeDienst != nil
    }

    /// Warum der Schalter „Jedes Foto von Claude prüfen“ aus bleibt (Fußnote unter Ich › Daten und KI); `nil`, wenn
    /// es einen Claude-Dienst gibt. Ohne Dienst nennt `ClaudeZugang` den Grund (Simulator oder keine Kennung).
    public var claudeHinweis: String? {
        guard claudeDienst == nil else { return nil }
        return ClaudeKontrolle.zugang.hinweisDaten ?? ClaudeZugang.nurAmGeraet.hinweisDaten
    }

    /// Einträge der letzten Tage, die noch zu Claude müssen, neueste zuerst.
    func claudeKandidaten(jetzt: Date) -> [Eintrag] {
        let grenze = jetzt.addingTimeInterval(-Self.auswertenTage * 86_400)
        return speicher.eintraege
            .filter { $0.aufgenommen >= grenze || $0.geaendert >= grenze }
            .filter { e in
                guard !claudeGescheitert.contains(e.id), let a = geraetErgebnisse[e.id] else { return false }
                return ClaudeKontrolle.braucht(a, eintrag: e)
            }
            .sorted { $0.aufgenommen > $1.aufgenommen }
    }

    /// Frühere Fotos derselben Mahlzeit, die Claude zu `e` mitbekommt (älteste zuerst, ohne Reste). Beim Rest-Foto die
    /// Mahlzeit, zu der es gehört (auch wenn der Rest später als 20 min danach kam).
    func claudeFrueher(_ e: Eintrag) -> [Eintrag] {
        let mahlzeit: [Eintrag]
        if let zu = e.restZu, let erstes = speicher.eintrag(zu) {
            mahlzeit = mahlzeitFotos(erstes)
        } else {
            mahlzeit = mahlzeitFotos(e)
        }
        return Array(mahlzeit.filter { $0.id != e.id && $0.restZu == nil && $0.aufgenommen <= e.aufgenommen }
            .sorted { $0.aufgenommen < $1.aufgenommen }
            .suffix(ClaudeKontrolle.fruehereHoechstens))
    }

    /// Wartet `e` noch auf Claude bei einem früheren Foto der Mahlzeit? Dann erst später: „Was ist neu?“ braucht das,
    /// was dort gezählt ist.
    func claudeWartetAufFrueher(_ e: Eintrag) -> Bool {
        claudeFrueher(e).contains { f in
            guard !claudeGescheitert.contains(f.id), let a = geraetErgebnisse[f.id] else { return false }
            return ClaudeKontrolle.braucht(a, eintrag: f)
        }
    }

    /// Bis zu `ClaudeKontrolle.jeDurchgang` Einträge prüfen (je zwei gleichzeitig); bleibt etwas übrig, folgt ein
    /// weiterer Durchgang. Ohne Netz oder bei Fehlern bleibt der Wert des iPhones stehen; der Eintrag wird in dieser
    /// Sitzung nicht noch einmal versucht (beim nächsten Start wieder).
    func claudeNachholen(jetzt: Date = Zeitgeber.jetzt) async {
        guard claudeAktiv, let dienst = claudeDienst else { return }
        let alle = claudeKandidaten(jetzt: jetzt)
        let offen = alle.filter { !claudeWartetAufFrueher($0) }
        guard !offen.isEmpty else { return }
        if offen.count < alle.count { consumerErneut = true }
        let frei = claudeFreiHeute(jetzt: jetzt)
        guard frei > 0 else { return }
        let jetztDran = Array(offen.prefix(min(ClaudeKontrolle.jeDurchgang, frei)))
        if offen.count > jetztDran.count, frei > jetztDran.count { consumerErneut = true }

        struct Auftrag: Sendable {
            let id: String; let revision: Int; let jpeg: Data?; let frage: String
            let produkte: [ClaudeKontrolle.BekanntesProdukt]
            let kontext: ClaudeKontrolle.Kontext
            let schonAuf: Date?
        }
        // Gedächtnis: alles, was auf diesem iPhone schon sicher erkannt wurde (ohne den Eintrag selbst).
        let bisher: [(id: String, aufgenommen: Date, auswertung: GeraetAuswertung)] = speicher.eintraege
            .filter { !$0.geloescht }
            .compactMap { e in geraetErgebnisse[e.id].map { (e.id, e.aufgenommen, $0) } }
        let auftraege: [Auftrag] = jetztDran.compactMap { e in
            guard let a = geraetErgebnisse[e.id] else { return nil }
            let jpeg = e.istNurText ? nil : try? Data(contentsOf: speicher.fotoURL(fuer: e.id))
            if !e.istNurText, jpeg == nil { return nil }
            let rest = e.restZu != nil && !e.istNurText
            let frage = rest
                ? ClaudeKontrolle.restFrage(aufgenommen: e.aufgenommen, notiz: e.notiz)
                : ClaudeKontrolle.frage(art: a.art, aufgenommen: e.aufgenommen, notiz: e.notiz,
                                        nurText: e.istNurText, fakten: ClaudeKontrolle.fakten(a))
            let produkte = rest ? [] : ClaudeKontrolle.gedaechtnis(bisher.filter { $0.id != e.id }.map { ($0.aufgenommen, $0.auswertung) })
            let vorher = e.istNurText ? [] : claudeFrueher(e)
            let frueher: [ClaudeKontrolle.FruehereFoto] = vorher.compactMap { f in
                guard let d = try? Data(contentsOf: speicher.fotoURL(fuer: f.id)) else { return nil }
                let gezaehlt = (geraetErgebnisse[f.id]?.posten ?? []).map { p in
                    let menge = p.menge.map { "\(Int($0.rounded())) \(p.einheit), " } ?? ""
                    return "\(p.name) \(menge)\(Int((p.kcal ?? 0).rounded())) kcal"
                }
                return .init(aufgenommen: f.aufgenommen, notiz: f.notiz, jpeg: d, gezaehlt: gezaehlt)
            }
            return Auftrag(id: e.id, revision: e.revision, jpeg: jpeg, frage: frage, produkte: produkte,
                           kontext: .init(frueher: frueher, rest: rest), schonAuf: vorher.last?.aufgenommen)
        }
        claudeZaehlen(auftraege.count, jetzt: jetzt)
        claudeArbeitet = true
        defer { claudeArbeitet = false }

        typealias Ergebnis = (id: String, revision: Int, antwort: ClaudeKontrolle.Antwort?,
                              produkte: [ClaudeKontrolle.BekanntesProdukt], sekunden: Double, fehler: String?,
                              rest: Bool, schonAuf: Date?)
        var ergebnisse: [Ergebnis] = []
        for paar in stride(from: 0, to: auftraege.count, by: 2) {
            let teil = auftraege[paar..<min(paar + 2, auftraege.count)]
            await withTaskGroup(of: Ergebnis.self) { gruppe in
                for a in teil {
                    gruppe.addTask {
                        let start = Zeitgeber.jetzt
                        do {
                            let r = try await dienst.pruefen(jpeg: a.jpeg, frage: a.frage, produkte: a.produkte,
                                                             kontext: a.kontext)
                            return (a.id, a.revision, r, a.produkte, Zeitgeber.jetzt.timeIntervalSince(start), nil,
                                    a.kontext.rest, a.schonAuf)
                        } catch {
                            return (a.id, a.revision, nil, a.produkte, Zeitgeber.jetzt.timeIntervalSince(start), "\(error)",
                                    a.kontext.rest, a.schonAuf)
                        }
                    }
                }
                for await r in gruppe { ergebnisse.append(r) }
            }
        }

        for r in ergebnisse {
            // Beim Rest-Foto heißt „keine Posten“: nichts übrig.
            guard let antwort = r.antwort, r.rest || !antwort.schaetzung.posten.isEmpty else {
                claudeGescheitert.insert(r.id)
                claudeLetzterFehler = r.fehler ?? "Claude hat keine Posten genannt."
                continue
            }
            // Inzwischen geändert (neue Notiz, Menge bestätigt)? Dann gilt der neue Stand, diese Antwort nicht.
            guard let a = gelesenAuswertung(r.id) ?? geraetErgebnisse[r.id], a.revision == r.revision,
                  !a.mengeBestaetigt else { continue }
            schreibeAuswertung(ClaudeKontrolle.uebernehmen(a, schaetzung: antwort.schaetzung, urteil: antwort.urteil,
                                                           modell: antwort.modell, sekunden: r.sekunden, jetzt: Zeitgeber.jetzt,
                                                           zuordnung: antwort.zuordnung, produkte: r.produkte,
                                                           neu: antwort.neu, schonAuf: r.schonAuf,
                                                           aufgenommen: speicher.eintrag(r.id)?.aufgenommen, rest: r.rest))
            claudeLetzterFehler = nil
        }
    }

    /// „Passt“ in der Durchsicht: Ausrufezeichen weg, Werte bleiben.
    public func claudePasst(_ eintragId: String) {
        guard let a = geraetErgebnisse[eintragId] ?? gelesenAuswertung(eintragId), a.claude != nil else { return }
        schreibeAuswertung(ClaudeKontrolle.bestaetigt(a))
        consumerAnstossen()
    }

    /// „Neu, zählen“ in der Durchsicht: Was Claude für schon gezählt hielt, zählt doch (zweite Portion).
    public func claudeDochNeu(_ eintragId: String) {
        guard let a = geraetErgebnisse[eintragId] ?? gelesenAuswertung(eintragId), a.claude?.weggelassen != nil else { return }
        schreibeAuswertung(ClaudeKontrolle.dochNeu(a))
        consumerAnstossen()
    }

    /// Notiz ergänzen und neu auswerten lassen (iPhone und Claude).
    public func claudeNotizErgaenzen(_ eintragId: String, _ text: String) throws {
        let neu = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !neu.isEmpty, let e = speicher.eintrag(eintragId) else { return }
        let alt = e.notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        try setzeNotiz(alt.isEmpty ? neu : alt + ". " + neu, fuer: eintragId)
        claudeGescheitert.remove(eintragId)
        consumerAnstossen()
    }

    /// Heute ganz unsicher von Claude bewertete Einträge (für „N Fotos prüfen“), neueste zuerst.
    public var claudeUnsicherHeute: [GeraetAuswertung] {
        let tagVon = tagesZuordnung()
        let heute = tagVon(Zeitgeber.jetzt)
        return speicher.eintraege
            .filter { !$0.geloescht && tagVon($0.aufgenommen) == heute }
            .sorted { $0.aufgenommen > $1.aufgenommen }
            .compactMap { e in
                guard let a = geraetErgebnisse[e.id], let c = a.claude, c.unsicher, !c.geprueft,
                      a.revision == e.revision, !a.mengeBestaetigt else { return nil }
                return a
            }
    }

    // MARK: Tageslimit

    func claudeFreiHeute(jetzt: Date) -> Int {
        let d = einstellungen.speicher
        guard d.string(forKey: "claude.tag") == VertragsZeit.tagText(jetzt, kalender: .current) else { return ClaudeKontrolle.tagesLimit }
        return max(0, ClaudeKontrolle.tagesLimit - d.integer(forKey: "claude.anzahl"))
    }

    func claudeZaehlen(_ n: Int, jetzt: Date) {
        let d = einstellungen.speicher
        let tag = VertragsZeit.tagText(jetzt, kalender: .current)
        let bisher = d.string(forKey: "claude.tag") == tag ? d.integer(forKey: "claude.anzahl") : 0
        d.set(tag, forKey: "claude.tag")
        d.set(bisher + n, forKey: "claude.anzahl")
    }
}

// MARK: Rest-Foto zur Mahlzeit
extension ScottyKern {
    /// So lange gilt „Rest fotografieren“, danach ist das nächste Foto wieder ein normales.
    public static let restFrist: TimeInterval = 10 * 60

    /// „Rest fotografieren“ in der Mahlzeit: Das nächste Foto wird der Rest dieser Mahlzeit.
    public func restVormerken(mahlzeit eintragIds: [String], jetzt: Date = Zeitgeber.jetzt) {
        let erstes = eintragIds.compactMap { speicher.eintrag($0) }.filter { $0.restZu == nil }
            .min { $0.aufgenommen < $1.aufgenommen }
        guard let erstes else { return }
        fotokette.restVorgemerkt = (erstes.id, jetzt.addingTimeInterval(Self.restFrist))
    }

    public func restAbbrechen() { fotokette.restVorgemerkt = nil }

    /// Erstes Foto der Mahlzeit, für die gerade ein Rest vorgemerkt ist (nur solange die Frist läuft).
    public func restFuer(jetzt: Date = Zeitgeber.jetzt) -> Eintrag? {
        guard let r = fotokette.restVorgemerkt, jetzt <= r.bis else { return nil }
        return speicher.eintrag(r.zu)
    }

    /// Mahlzeit-Leiste in der Kamera (F55): nur, wenn die 20-Minuten-Kette (samt Resten) mindestens zwei Fotos hat und
    /// eines davon Essen ist. Ein einzelnes Foto oder nur Getränke sind keine Mahlzeit; die Kamera zeigt dann „Letztes
    /// Foto“ mit dem Namen (Fund 4.12.: „Espresso fotografiert, und dann steht oben Mahlzeit“). `nil` = keine Mahlzeit.
    public func kameraMahlzeit(_ e: Eintrag) -> [Eintrag]? {
        guard [.essen, .getraenk].contains(Self.auswertungsArt(e)) || e.restZu != nil else { return nil }
        let fotos = mahlzeitMitResten(e)
        return Self.istMahlzeit(fotos.map { Self.auswertungsArt($0) }) ? fotos : nil
    }

    /// Mindestens zwei Fotos, und eines ist Essen.
    public static func istMahlzeit(_ arten: [Art]) -> Bool {
        arten.count >= 2 && arten.contains(.essen)
    }

    /// Kurzer Name eines Fotos aus seiner Auswertung („Espresso“, „Schnitzel, Pommes + 1“); `nil` ohne Auswertung.
    public func fotoName(_ e: Eintrag) -> String? {
        guard let a = geraetErgebnisse[e.id] else { return nil }
        var namen: [String] = []
        for p in a.posten where !p.name.isEmpty && p.name != "Unbekannt" && !namen.contains(p.name) { namen.append(p.name) }
        guard !namen.isEmpty else { return nil }
        return namen.prefix(2).joined(separator: ", ") + (namen.count > 2 ? " + \(namen.count - 2)" : "")
    }

    /// Alle Fotos der Mahlzeit von `e` samt ihrer Rest-Fotos (auch wenn der Rest später als 20 min kam), älteste zuerst.
    public func mahlzeitMitResten(_ e: Eintrag) -> [Eintrag] {
        let basis = e.restZu.flatMap { speicher.eintrag($0) } ?? e
        var fotos = mahlzeitFotos(basis)
        let ids = Set(fotos.map(\.id))
        let reste = speicher.eintraege.filter { !$0.geloescht && $0.restZu != nil && ids.contains($0.restZu!) && !ids.contains($0.id) }
        fotos += reste
        return fotos.sorted { $0.aufgenommen < $1.aufgenommen }
    }
}
