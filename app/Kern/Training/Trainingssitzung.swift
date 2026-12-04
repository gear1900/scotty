import Foundation
import Observation

/// Vorschlag für „Sätze eintragen“: Übung (falls eine vorgeschlagen werden kann) und vorbelegte Sätze.
public struct TrainingsVorschlag: Sendable, Hashable {
    public var uebung: String?
    public var quelle: UebungsQuelle?
    public var saetze: [Satz]
}

/// Die Trainingssitzung: offene Übung (gemerkt in UserDefaults über `Trainingsmodus`), Supersätze und Verbundsätze,
/// Sätze per Sprache (AirPods), Übungswahl (Rangfolge aus Bild, Text auf dem Foto, Tag, Reihenfolge) und gelernte
/// Übungsnamen. Schreibt Sätze in die Einträge und lernt dabei Geräte- und Text-Gedächtnis. Die Uhr ist immer ein
/// Parameter (`jetzt`). Die Oberfläche erreicht sie über `kern.training`; die Foto-Kette ordnet neue Fotos hier zu.
@MainActor
@Observable
public final class Trainingssitzung {
    let speicher: EintragsSpeicher
    let standLeser: StandLeser
    let gedaechtnis: GeraeteGedaechtnis
    /// Gelernter Text der Trainingsfotos (A9).
    let texte: TextGedaechtnis
    let einstellungen: Einstellungen
    /// Offene Übung und ihre Foto-Gruppe (gemerkt in UserDefaults). Kein Trainingsmodus mehr.
    public let trainingsmodus: Trainingsmodus
    /// Getippter Name (Kompaktform) → echter Katalogname, gelernt aus der Auswertung.
    public private(set) var gelernteNamen: [String: String]
    /// Art, die Vision erkannt hatte, bevor das Foto der offenen Übung zugeordnet wurde („Kein Training“).
    @ObservationIgnored var ersetzteArt: [String: Art] = [:]

    init(speicher: EintragsSpeicher, standLeser: StandLeser, gedaechtnis: GeraeteGedaechtnis, texte: TextGedaechtnis,
         einstellungen: Einstellungen) {
        self.speicher = speicher
        self.standLeser = standLeser
        self.gedaechtnis = gedaechtnis
        self.texte = texte
        self.einstellungen = einstellungen
        trainingsmodus = Trainingsmodus(speicher: einstellungen.speicher)
        gelernteNamen = einstellungen.speicher.dictionary(forKey: "uebungsnamenGelernt") as? [String: String] ?? [:]
    }

    // MARK: Zweite Übung und Übung ohne Foto

    /// Supersatz/Verbundsatz getippt: Die Kamera wartet auf das Foto der zweiten Übung.
    public func zweitesFotoAnfordern(_ art: Verbundart, jetzt: Date = Zeitgeber.jetzt) {
        trainingsmodus.aendere { r in
            r.offen?.wartetAufZweite = art
            r.offen?.fortsetzenBis = jetzt.addingTimeInterval(OffeneUebung.fortsetzenFenster)
        }
    }

    public func zweitesFotoAbbrechen() {
        trainingsmodus.aendere { r in
            r.offen?.wartetAufZweite = nil
            r.offen?.fortsetzenBis = nil
        }
    }

    public func wartetAufZweitesFoto(jetzt: Date = Zeitgeber.jetzt) -> Verbundart? {
        offeneUebung(jetzt: jetzt)?.wartetAufZweitesFoto(jetzt: jetzt)
    }

    /// Foto der zweiten Übung: als zweite Seite anlegen, Vorauswahl nur aus diesem Foto, nie die erste Übung.
    func zweiteAusFoto(_ id: String, art: Verbundart, jetzt: Date) {
        guard var o = offeneUebung(jetzt: jetzt) else { return }
        let t = vorauswahlZweite(id, zu: o, jetzt: jetzt)
        var v = zweiteUebungVorlage(t?.uebung, name: nil, zu: o, jetzt: jetzt)
        v.uebungQuelle = t?.quelle ?? .offen
        o.setzeZweite(art, vorlage: v, jetzt: jetzt)
        o.grund = t?.grund
        o.zweiteFotos = (o.zweiteFotos ?? []) + [id]
        trainingsmodus.aendere { $0.offen = o }
    }

    private func vorauswahlZweite(_ id: String, zu o: OffeneUebung, jetzt: Date) -> Uebungsrangfolge.Treffer? {
        let erste = o.aufHaupt.uebung
        return Uebungsrangfolge.vorauswahl(katalog.filter { !Uebungsname.gleich($0.uebung, erste) },
                                           uebungssignale(fuer: id, nurDiesesFoto: true, jetzt: jetzt))
    }

    /// Zweite Übung von Hand bzw. per Sprache, statt des Fotos.
    public func zweiteUebungOhneFoto(_ k: KatalogUebung?, name: String?, art: Verbundart, jetzt: Date = Zeitgeber.jetzt) throws {
        guard var o = offeneUebung(jetzt: jetzt) else { return }
        o.setzeZweite(art, vorlage: zweiteUebungVorlage(k, name: name, zu: o, jetzt: jetzt), jetzt: jetzt)
        o.wartetAufZweite = nil
        o.fortsetzenBis = nil
        try aktualisiereUebung(o)
    }

    /// Übung ohne Foto (Knopf „Übung wählen“ oder Sprache): Text-Eintrag mit eigener Gruppe, er trägt die Sätze.
    /// Der Eintrag entsteht erst, wenn die Übung feststeht, damit ein Abbrechen nichts hinterlässt.
    @discardableResult
    public func uebungOhneFoto(_ k: KatalogUebung?, name: String?, jetzt: Date = Zeitgeber.jetzt) throws -> OffeneUebung {
        let echt = k ?? name.flatMap { katalogUebung(zuGetippt: $0) }
        let titel = echt?.uebung ?? name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let e = try speicher.anlegenText("Übung ohne Foto: \(titel)", art: .training, aufgenommen: jetzt,
                                         id: UUID().uuidString.lowercased())
        let gruppe = trainingsmodus.regelAendern { r -> String in
            r.fertig()
            return r.gruppeFuerFoto()
        }
        try speicher.aendere(e.id) { $0.gruppe = gruppe }
        var o = OffeneUebung.neu(traegerId: e.id, treffer: echt, quelle: .nutzer, vorhandene: nil,
                                 ersatzGewicht: gewichtVorbelegen(uebung: titel, ausser: e.id, jetzt: jetzt), jetzt: jetzt)
        o.uebung = titel
        o.uebungQuelle = .nutzer
        o.klarTraining = true
        try aktualisiereUebung(o)
        return o
    }

    /// Reihenfolge für die Übungsauswahl der gerade angezeigten Seite.
    public func uebungsRangfolge(fuer o: OffeneUebung?, jetzt: Date = Zeitgeber.jetzt) -> [Uebungsrangfolge.Treffer] {
        let s: Uebungssignale
        if let o, o.aufZweiter, let foto = o.zweiteFotos?.last {
            s = uebungssignale(fuer: foto, nurDiesesFoto: true, jetzt: jetzt)
        } else {
            s = uebungssignale(fuer: o?.traegerId ?? "", jetzt: jetzt)
        }
        return Uebungsrangfolge.sortiere(katalog, s)
    }

    // MARK: Sprache (AirPods)

    /// Was Scotty beim Öffnen einer Übung ansagt.
    public func uebungsAnsage(_ o: OffeneUebung) -> String {
        guard let name = o.uebung else { return "Übung offen. Sag mir, welche." }
        let i = o.aktuellerSatz ?? max(0, o.saetze.count - 1)
        guard !o.geschaetzt, o.saetze.indices.contains(i), let w = o.saetze[i].wiederholungen else { return name }
        if let g = o.saetze[i].gewichtKg, g > 0 {
            return "\(name), zuletzt \(Zahlformat.gewicht(g)) Kilo mal \(w)"
        }
        return "\(name), zuletzt \(w) Wiederholungen"
    }

    /// Führt einen gesprochenen Befehl aus und gibt zurück, was Scotty dazu sagt. Unklares ändert nichts.
    @discardableResult
    public func spracheAnwenden(_ text: String, jetzt: Date = Zeitgeber.jetzt) throws -> String {
        let b = SprachBefehl.lese(text, katalog: katalog, gelernt: gelernteNamen)
        guard !b.unklar else { return "Nicht sicher verstanden. Nichts gespeichert." }
        if b.fertig {
            guard offeneUebung(jetzt: jetzt) != nil else { return "Keine Übung offen." }
            uebungAbschliessen(jetzt: jetzt)
            return "Übung fertig."
        }
        if b.rueckgaengig {
            guard var o = offeneUebung(jetzt: jetzt), let n = o.letztenSatzOeffnen(jetzt: jetzt) else {
                return "Kein Satz zum Zurücknehmen."
            }
            try aktualisiereUebung(o)
            return "\(o.uebung ?? "Übung"), Satz \(n) wieder offen."
        }
        var ansage: String?
        if let k = b.uebung { ansage = try uebungPerSprache(k, korrektur: b.korrektur, jetzt: jetzt) }
        guard b.hatSatz || b.gewichtKg != nil else { return ansage ?? "Nicht sicher verstanden. Nichts gespeichert." }
        guard var o = offeneUebung(jetzt: jetzt) else { return "Keine Übung offen. Mach ein Foto oder nenn die Übung." }
        guard b.hatSatz else {
            let i = o.aktuellerSatz ?? max(0, o.saetze.count - 1)
            o.setzeGewicht(b.gewichtKg, abSatz: i, jetzt: jetzt)
            try aktualisiereUebung(o)
            return "\(Zahlformat.gewicht(b.gewichtKg ?? 0)) Kilo. Wie viele Wiederholungen?"
        }
        let name = o.uebung ?? "Übung"
        let vorher = o.aktuellerSatz ?? o.saetze.count
        let wert = o.saetze.indices.contains(vorher) ? o.saetze[vorher] : o.saetze.last
        guard (b.wiederholungen ?? wert?.wiederholungen) != nil else { return "Wie viele Wiederholungen?" }
        let n = o.satzPerSprache(gewichtKg: b.gewichtKg, wiederholungen: b.wiederholungen, jetzt: jetzt)
        try aktualisiereUebung(o)
        let g = b.gewichtKg ?? wert?.gewichtKg
        let w = b.wiederholungen ?? wert?.wiederholungen ?? 0
        // Kurz halten: Die Werte zum Gegenhören, die Übung nur, wenn sie wechselt.
        let werte = g.flatMap { $0 > 0 ? "\(Zahlformat.gewicht($0)) Kilo, \(w)" : nil } ?? "\(w) Wiederholungen"
        var satz = "\(werte). Satz \(n) gespeichert."
        if o.verbund != nil, let weiter = o.uebung, !Uebungsname.gleich(weiter, name) { satz += " Jetzt \(weiter)." }
        return satz
    }

    /// Eine genannte Übung einordnen: zweite Übung, andere Seite, Korrektur der angezeigten oder eine neue Übung.
    private func uebungPerSprache(_ k: KatalogUebung, korrektur: Bool, jetzt: Date) throws -> String {
        guard var o = offeneUebung(jetzt: jetzt) else {
            return uebungsAnsage(try uebungOhneFoto(k, name: nil, jetzt: jetzt))
        }
        if let art = o.wartetAufZweitesFoto(jetzt: jetzt) {
            try zweiteUebungOhneFoto(k, name: nil, art: art, jetzt: jetzt)
            return offeneUebung(jetzt: jetzt).map(uebungsAnsage) ?? k.uebung
        }
        if Uebungsname.gleich(k.uebung, o.uebung) { return uebungsAnsage(o) }
        if Uebungsname.gleich(k.uebung, o.andere?.uebung), !korrektur {
            o.wechsleSeite(jetzt: jetzt)
            try aktualisiereUebung(o)
            return uebungsAnsage(o)
        }
        if korrektur || (o.bestaetigteSaetze.isEmpty && (o.andere?.bestaetigt ?? 0) == 0) {
            o.waehle(k, name: nil, jetzt: jetzt)
            try aktualisiereUebung(o)
            return uebungsAnsage(o)
        }
        return uebungsAnsage(try uebungOhneFoto(k, name: nil, jetzt: jetzt))
    }

    /// Vorschlag für „Sätze eintragen“ zu einem Eintrag. Hat der Eintrag schon Sätze, werden diese geliefert.
    public func trainingsVorschlag(fuer id: String) -> TrainingsVorschlag {
        if let t = speicher.eintrag(id)?.training {
            return TrainingsVorschlag(uebung: t.uebung, quelle: t.uebungQuelle, saetze: t.saetze)
        }
        let heute = speicher.eintrag(id)?.aufgenommen ?? Zeitgeber.jetzt
        let v = Uebungsvorschlaege.vorschlag(
            fuer: gedaechtnis.merkmal(fuer: id),
            gedaechtnis: gedaechtnis.merkmale,
            plan: standLeser.stand?.heuteIstAktuell(jetzt: heute) == true ? standLeser.stand?.training.planHeute : nil,
            erledigtHeute: Uebungsvorschlaege.erledigteUebungen(in: speicher.alle, am: heute),
            ausser: id)
        let saetze = v.map { saetzeVorbelegen(uebung: $0.uebung, ausser: id) } ?? Vorbelegung.leer()
        return TrainingsVorschlag(uebung: v?.uebung, quelle: v?.quelle, saetze: saetze)
    }

    /// Vorbelegte Sätze für eine (z. B. vom Nutzer gewählte) Übung.
    public func saetzeVorbelegen(uebung: String, ausser id: String? = nil) -> [Satz] {
        Vorbelegung.saetze(fuer: uebung, eintraege: speicher.alle, stand: standLeser.stand, ausser: id)
    }

    /// Alle bekannten Übungsnamen für die Auswahl.
    public var bekannteUebungen: [String] {
        Uebungsvorschlaege.bekannteUebungen(stand: standLeser.stand, eintraege: speicher.alle)
    }

    /// Sätze speichern (oder mit `nil` entfernen) und die Übung dem Gerät zuordnen.
    @discardableResult
    public func speichereTraining(_ training: TrainingsAngabe?, fuer id: String) throws -> Eintrag {
        let e = try speicher.setzeTraining(training, fuer: id)
        gedaechtnis.ordneZu(uebung: training?.uebung, eintragId: id)
        return e
    }

    // MARK: Offene Übung (A7-Präzisierung)

    /// Offene Übung, solange sie gilt (nicht „Fertig“, kein neues Gerätefoto, keine 20 min ohne Änderung).
    public func offeneUebung(jetzt: Date = Zeitgeber.jetzt) -> OffeneUebung? {
        guard let o = trainingsmodus.regel.offen, !o.abgelaufen(jetzt: jetzt),
              speicher.eintrag(o.traegerId).map({ !$0.geloescht }) == true else { return nil }
        return o
    }

    // MARK: Text und Reihenfolge (A9)

    /// Text auf einem Trainingsfoto im Hintergrund lesen, merken, als `text_im_foto` ablegen und die Vorauswahl der
    /// offenen Übung auffrischen (solange der Nutzer sie nicht selbst gewählt und noch keinen Satz bestätigt hat).
    func textLesen(_ jpeg: Data, fuer id: String) {
        Task {
            let zeilen = await BildAnalyse.text(fuer: jpeg)
            await textUebernehmen(zeilen, fuer: id)
        }
    }

    /// Erkannten Text übernehmen (auch für Tests ohne Vision).
    public func textUebernehmen(_ zeilen: [String], fuer id: String, jetzt: Date = Zeitgeber.jetzt) async {
        guard !zeilen.isEmpty, speicher.eintrag(id) != nil else { return }
        texte.merke(zeilen, fuer: id)
        _ = try? speicher.aendere(id) { $0.textImFoto = Array(zeilen.prefix(15)) }
        // Foto der zweiten Übung: Sein Text schärft nur die Vorauswahl der zweiten Übung.
        if var z = trainingsmodus.regel.offen, z.zweiteFotos?.contains(id) == true {
            if z.aufZweiter, z.uebungQuelle != .nutzer, z.bestaetigteSaetze.isEmpty,
               let t = vorauswahlZweite(id, zu: z, jetzt: jetzt),
               !Uebungsname.gleich(t.uebung.uebung, z.uebung) || z.grund != t.grund {
                let q = t.quelle
                z.waehle(t.uebung, name: nil, jetzt: jetzt)
                z.uebungQuelle = q
                z.grund = t.grund
                trainingsmodus.aendere { $0.offen = z }
            }
            return
        }
        // Im Verbund gehört das Foto zur ersten Übung: Die angezeigte zweite wird nicht überschrieben.
        guard var o = trainingsmodus.regel.offen, o.traegerId == saetzeZiel(fuer: id), !o.aufZweiter else { return }
        if o.gewichtVomFoto == nil { o.gewichtVomFoto = Textabgleich.hantelGewicht(zeilen) }
        if o.uebungQuelle != .nutzer, o.bestaetigteSaetze.isEmpty,
           let t = Uebungsrangfolge.vorauswahl(katalog, uebungssignale(fuer: o.traegerId, jetzt: jetzt)),
           !Uebungsname.gleich(t.uebung.uebung, o.uebung) || o.grund != t.grund {
            let q = t.quelle
            o.waehle(t.uebung, name: nil, jetzt: jetzt)
            o.uebungQuelle = q
            o.grund = t.grund
        }
        trainingsmodus.aendere { $0.offen = o }
    }

    /// Text der Fotos einer Gruppe der Übung zuordnen (der Nutzer hat gewählt/bestätigt).
    func textLernen(uebung: String?, traeger: String) {
        guard let uebung else { return }
        let zweite = Set(trainingsmodus.regel.offen?.zweiteFotos ?? [])
        let ids = speicher.eintrag(traeger)?.gruppe.map { Fotogruppen.mitglieder($0, in: speicher.eintraege).map(\.id) } ?? [traeger]
        texte.lerne(uebung: uebung, fotos: ids.filter { !zweite.contains($0) })
    }

    /// Aus der Auswertung des Macs lernen: steht in `verarbeitet[].ergebnis` eine Katalog-Übung zu einem Trainingsfoto,
    /// dessen Übung in der App offen war, wird der Text dieser Fotos ihr zugeordnet.
    func ausAuswertungLernen(_ stand: Stand) {
        let k = stand.training.katalog
        guard !k.isEmpty else { return }
        namenLernen(stand, katalog: k)
        for v in stand.verarbeitet where v.art == .training {
            guard let e = speicher.eintrag(v.id), e.training?.uebung == nil, !texte.zeilen(v.id).isEmpty else { continue }
            let ergebnis = Uebungsname.schluessel(v.ergebnis)
            if let u = k.sorted(by: { $0.uebung.count > $1.uebung.count })
                .first(where: { ergebnis.contains(Uebungsname.schluessel($0.uebung)) }) {
                textLernen(uebung: u.uebung, traeger: v.id)
            }
        }
    }

    /// Vom Nutzer getippte Namen, die nicht im Katalog stehen, lernen: Das Ergebnis des Macs beginnt mit dem echten Namen
    /// (Vertrag 1.4), die zweite Übung steht dahinter. Der Eintrag selbst bleibt unverändert, sonst würde er neu ausgewertet.
    func namenLernen(_ stand: Stand, katalog k: [KatalogUebung]) {
        var neu = gelernteNamen
        let imKatalog: (String) -> Bool = { n in k.contains { Textform.kompakt($0.uebung) == Textform.kompakt(n) } }
        for v in stand.verarbeitet where v.art == .training {
            guard let t = speicher.eintrag(v.id)?.training else { continue }
            let teile = v.ergebnis.components(separatedBy: " · ")
            guard let kopf = teile.first, let echt = k.first(where: { Uebungsname.gleich($0.uebung, kopf) })?.uebung else { continue }
            if let u = t.uebung, t.uebungQuelle == .nutzer, !imKatalog(u) { neu[Textform.kompakt(u)] = echt }
            if let z = t.zweite, let u = z.uebung, z.uebungQuelle == .nutzer, !imKatalog(u) {
                let rest = Uebungsname.schluessel(teile.dropFirst().joined(separator: " "))
                if let treffer = k.filter({ !Uebungsname.gleich($0.uebung, echt) })
                    .sorted(by: { $0.uebung.count > $1.uebung.count })
                    .first(where: { rest.contains(Uebungsname.schluessel($0.uebung)) }) {
                    neu[Textform.kompakt(u)] = treffer.uebung
                }
            }
        }
        guard neu != gelernteNamen else { return }
        gelernteNamen = neu
        einstellungen.speicher.set(neu, forKey: "uebungsnamenGelernt")
    }

    /// Katalog-Übung zu einem getippten Namen, falls bekannt.
    public func katalogUebung(zuGetippt name: String) -> KatalogUebung? {
        Uebungsname.echterName(name, katalog: katalog, gelernt: gelernteNamen)
    }

    /// Name für die Anzeige: der echte Katalogname, sonst wie getippt.
    public func echterName(_ name: String?) -> String? {
        guard let name else { return nil }
        return katalogUebung(zuGetippt: name)?.uebung ?? name
    }

    /// Kurzform für Listen, im Verbund mit beiden Übungen.
    public func uebungsTitel(_ t: TrainingsAngabe) -> String {
        let erste = echterName(t.uebung) ?? "Übung offen"
        guard let z = t.zweite else { return erste }
        return "\(erste) + \(echterName(z.uebung) ?? "Übung offen")"
    }

    /// Vorlage für die zweite Übung eines Verbunds, mit gleich vielen Sätzen wie die erste.
    public func zweiteUebungVorlage(_ k: KatalogUebung?, name: String?, zu o: OffeneUebung, jetzt: Date = Zeitgeber.jetzt) -> OffeneUebung {
        let echt = k ?? name.flatMap { katalogUebung(zuGetippt: $0) }
        var v = OffeneUebung.neu(traegerId: o.traegerId, treffer: echt, quelle: .nutzer, vorhandene: nil,
                                 ersatzGewicht: gewichtVorbelegen(uebung: echt?.uebung ?? name, ausser: o.traegerId, jetzt: jetzt),
                                 jetzt: jetzt)
        if echt == nil {
            v.uebung = name
            v.uebungQuelle = name == nil ? .offen : .nutzer
        }
        let anzahl = max(1, o.saetze.count)
        if v.saetze.count > anzahl { v.saetze.removeLast(v.saetze.count - anzahl) }
        while v.saetze.count < anzahl {
            v.saetze.append(OffeneUebung.PlanSatz(gewichtKg: v.saetze.last?.gewichtKg, wiederholungen: v.saetze.last?.wiederholungen))
        }
        return v
    }

    /// Einheiten für die gelernte Reihenfolge: aus `stand.json` und den eigenen Einträgen (ohne heute).
    func einheitenFuerReihenfolge(jetzt: Date) -> [Reihenfolge.Einheit] {
        var aus: [Reihenfolge.Einheit] = (standLeser.stand?.training.einheiten ?? []).compactMap { e in
            guard let t = VertragsZeit.tag(e.datum), !Calendar.current.isDate(t, inSameDayAs: jetzt) else { return nil }
            return Reihenfolge.Einheit(tag: t, uebungen: e.uebungen.map(\.uebung))
        }
        let bekannt = Set(aus.map { Calendar.current.startOfDay(for: $0.tag) })
        let eigene = Dictionary(grouping: speicher.eintraege.filter { $0.training?.uebung != nil && !($0.training?.saetze.isEmpty ?? true) }) {
            Calendar.current.startOfDay(for: $0.aufgenommen)
        }
        for (tag, liste) in eigene where !bekannt.contains(tag) && !Calendar.current.isDate(tag, inSameDayAs: jetzt) {
            var folge: [String] = []
            for e in liste.sorted(by: { $0.aufgenommen < $1.aufgenommen }) {
                if let u = e.training?.uebung, !folge.contains(where: { Uebungsname.gleich($0, u) }) { folge.append(u) }
            }
            aus.append(Reihenfolge.Einheit(tag: tag, uebungen: folge))
        }
        return aus
    }

    /// Signale für die Übungswahl einer Foto-Gruppe (Bildähnlichkeit, Gerätetyp, Tag, erledigt, Häufigkeit).
    /// - Parameter nurDiesesFoto: für die zweite Übung eines Verbunds zählt nur ihr eigenes Foto.
    public func uebungssignale(fuer eintragId: String, nurDiesesFoto: Bool = false, jetzt: Date = Zeitgeber.jetzt) -> Uebungssignale {
        var s = Uebungssignale()
        let e = speicher.eintrag(eintragId)
        let zweite = Set(trainingsmodus.regel.offen?.zweiteFotos ?? [])
        let gruppe = nurDiesesFoto ? (e.map { [$0] } ?? [])
            : (e?.gruppe.map { Fotogruppen.mitglieder($0, in: speicher.eintraege) } ?? (e.map { [$0] } ?? []))
                .filter { !zweite.contains($0.id) }
        let ids = Set(gruppe.map(\.id))
        let eigene = gedaechtnis.merkmale.filter { ids.contains($0.eintragId) }
        for m in eigene {
            for g in gedaechtnis.merkmale where !ids.contains(g.eintragId) {
                guard let u = g.uebung else { continue }
                let d = m.merkmal.abstand(zu: g.merkmal)
                if Float(d) < (s.abstaende[u] ?? .greatestFiniteMagnitude) { s.abstaende[u] = Float(d) }
            }
        }
        // Gerätetyp: alle Fotos der Gruppe zählen; das sicherste Signal gewinnt.
        s.geraetetyp = eigene.compactMap(\.geraetetyp).max { $0.sicherheit < $1.sicherheit }
        // Katalog-Tag („mo“, „mi“, „fr“) – passt nur, wenn heute dieser Wochentag ist.
        s.tag = Wochentage.kennung(jetzt, kalender: .current)
        s.erledigt = Uebungsvorschlaege.erledigteUebungen(in: speicher.alle.filter { !ids.contains($0.id) }, am: jetzt)
        for x in speicher.eintraege { if let u = x.training?.uebung, !(x.training?.saetze.isEmpty ?? true) { s.haeufigkeit[u, default: 0] += 1 } }
        if let st = standLeser.stand, st.heuteIstAktuell(jetzt: jetzt) {
            s.planHeute = st.training.planHeute?.uebungen.map(\.uebung) ?? []
        }
        // A9: Text auf den Fotos der Gruppe (Katalog/Synonyme und Gelerntes) und gelernte Reihenfolge.
        let zeilen = gruppe.flatMap { texte.zeilen($0.id) }
        s.textKatalog = Textabgleich.katalogTreffer(zeilen, katalog: katalog)
        s.textGelernt = Textabgleich.gelernteTreffer(Textabgleich.markanteStuecke(zeilen), gelernt: texte.gelernt)
        let heute = speicher.eintraege
            .filter { !ids.contains($0.id) && Calendar.current.isDate($0.aufgenommen, inSameDayAs: jetzt) && $0.aufgenommen <= jetzt }
            .filter { $0.training?.uebung != nil && !($0.training?.saetze.isEmpty ?? true) }
            .sorted { $0.aufgenommen < $1.aufgenommen }
        var folgeHeute: [String] = []
        for e in heute { if let u = e.training?.uebung, !folgeHeute.contains(where: { Uebungsname.gleich($0, u) }) { folgeHeute.append(u) } }
        let wochentag = Calendar.current.component(.weekday, from: jetzt)
        s.zuletzt = folgeHeute.last
        s.wochentagName = Wochentage.adverb(wochentag)
        s.reihenfolge = Reihenfolge.vorschlag(einheitenFuerReihenfolge(jetzt: jetzt), wochentag: wochentag, zuletzt: s.zuletzt,
                                              position: folgeHeute.count, erledigt: Set(folgeHeute))
        return s
    }

    /// Katalog (aus dem Stand); ohne Katalog die bekannten Übungen als schlichte Einträge.
    public var katalog: [KatalogUebung] {
        let k = standLeser.stand?.training.katalog ?? []
        return k.isEmpty ? bekannteUebungen.map { KatalogUebung(uebung: $0) } : k
    }

    /// Öffnet (bzw. übernimmt) die Übung zu einem Trainingsfoto: Vorauswahl und Vorbelegung, vorhandene Sätze bleiben.
    @discardableResult
    public func starteUebung(fuer eintragId: String, jetzt: Date = Zeitgeber.jetzt, klarTraining: Bool = true) -> OffeneUebung {
        let ziel = saetzeZiel(fuer: eintragId)
        if let o = trainingsmodus.regel.offen, o.traegerId == ziel, !o.abgelaufen(jetzt: jetzt) { return o }
        let vorhanden = speicher.eintrag(ziel)?.training
        let treffer: Uebungsrangfolge.Treffer?
        if let u = vorhanden?.uebung {
            treffer = katalog.first { Uebungsname.gleich($0.uebung, u) }
                .map { Uebungsrangfolge.Treffer(uebung: $0, punkte: 0, quelle: vorhanden?.uebungQuelle ?? .nutzer) }
        } else {
            treffer = Uebungsrangfolge.vorauswahl(katalog, uebungssignale(fuer: ziel, jetzt: jetzt))
        }
        var o = OffeneUebung.neu(traegerId: ziel, treffer: treffer?.uebung, quelle: treffer?.quelle, vorhandene: vorhanden,
                                 ersatzGewicht: gewichtVorbelegen(uebung: treffer?.uebung.uebung, ausser: ziel, jetzt: jetzt),
                                 jetzt: jetzt)
        o.klarTraining = klarTraining
        o.grund = vorhanden?.uebung == nil ? treffer?.grund : nil
        o.gewichtVomFoto = Textabgleich.hantelGewicht(
            (speicher.eintrag(ziel)?.gruppe.map { Fotogruppen.mitglieder($0, in: speicher.eintraege) } ?? []).flatMap { texte.zeilen($0.id) })
        if let z = vorhanden?.zweite {
            let k = z.uebung.flatMap { katalogUebung(zuGetippt: $0) }
            let v = OffeneUebung.neu(traegerId: ziel, treffer: k, quelle: z.uebungQuelle,
                                     vorhandene: TrainingsAngabe(uebung: z.uebung, uebungQuelle: z.uebungQuelle, saetze: z.saetze),
                                     ersatzGewicht: nil, jetzt: jetzt)
            o.setzeZweite(z.art, vorlage: v, anzeigen: false, jetzt: jetzt)
        }
        trainingsmodus.aendere { r in
            r.offen = o
            if let g = speicher.eintrag(ziel)?.gruppe { r.gruppe = g; r.letzteGruppe = g }
        }
        return o
    }

    /// Jede Änderung sofort speichern: lokal die ganze offene Übung, im Eintrag nur bestätigte Sätze (und die Übung,
    /// wenn der Nutzer sie gewählt hat). Wählt der Nutzer eine Übung, merkt sich das Geräte-Gedächtnis alle Fotos der Gruppe dafür.
    public func aktualisiereUebung(_ o: OffeneUebung) throws {
        let alt = trainingsmodus.regel.offen
        trainingsmodus.aendere { r in r.offen = o }
        let a = o.angabe
        // Fotos und gelernter Text gehören immer zur ersten Übung, auch wenn gerade die zweite angezeigt wird.
        let h = o.aufHaupt
        let altH = alt?.aufHaupt
        let vorher = speicher.eintrag(o.traegerId)?.training
        let hatSaetze = !a.saetze.isEmpty || a.zweite != nil || a.ausdauer != nil
        if hatSaetze || h.uebungQuelle == .nutzer || vorher != nil {
            try speicher.setzeTraining(!hatSaetze && h.uebungQuelle != .nutzer ? nil : a, fuer: o.traegerId)
        }
        // A9: Text lernen, sobald der Nutzer die Übung wählt oder mit einem bestätigten Satz bestätigt.
        if h.uebung != nil, h.uebungQuelle == .nutzer || !h.bestaetigteSaetze.isEmpty,
           altH?.uebung != h.uebung || (altH?.bestaetigteSaetze.isEmpty ?? true) != h.bestaetigteSaetze.isEmpty {
            textLernen(uebung: h.uebung, traeger: h.traegerId)
        }
        if h.uebungQuelle == .nutzer, altH?.uebung != h.uebung || altH?.uebungQuelle != .nutzer {
            let ids = speicher.eintrag(h.traegerId)?.gruppe.map { Fotogruppen.mitglieder($0, in: speicher.eintraege).map(\.id) }
                ?? [h.traegerId]
            let zweite = Set(h.zweiteFotos ?? [])
            for id in ids where !zweite.contains(id) { gedaechtnis.ordneZu(uebung: h.uebung, eintragId: id) }
        }
        // Fotos der zweiten Übung lernen ihre eigene Übung, sobald der Nutzer sie gewählt oder einen Satz bestätigt hat.
        if let fotos = h.zweiteFotos, let z = h.andere, let name = z.uebung, z.uebungQuelle == .nutzer || z.bestaetigt > 0 {
            let altZ = altH?.andere
            if altZ?.uebung != name || altZ?.uebungQuelle != z.uebungQuelle || (altZ?.bestaetigt ?? 0 == 0) != (z.bestaetigt == 0) {
                texte.lerne(uebung: name, fotos: fotos)
                for id in fotos { gedaechtnis.ordneZu(uebung: name, eintragId: id) }
            }
        }
    }

    /// „Fertig“ bzw. „Nächste Übung“: offene Übung schließen, das nächste Foto beginnt eine neue.
    public func uebungAbschliessen(jetzt: Date = Zeitgeber.jetzt) {
        trainingsmodus.aendere { $0.fertig() }
    }

    /// „Kamera“ aus der Sätze-Ansicht: das nächste Foto (z. B. Gewichtsstapel) gehört noch zu dieser Übung.
    public func uebungMitKameraFortsetzen(jetzt: Date = Zeitgeber.jetzt) {
        trainingsmodus.aendere { r in
            r.offen?.fortsetzenBis = jetzt.addingTimeInterval(OffeneUebung.fortsetzenFenster)
        }
    }

    /// „Kein Training“ in der Sätze-Ansicht: Art zurück auf die erkannte Art (sonst Sonstiges), aus der Gruppe,
    /// keine Sätze; ist die Übung damit leer, wird sie geschlossen.
    @discardableResult
    public func keinTraining(_ id: String) throws -> Eintrag {
        let art = ersetzteArt[id] ?? .sonstiges
        let e = try speicher.aendere(id) {
            $0.artVermutung = art
            $0.artQuelle = .geraet
            $0.gruppe = nil
            $0.training = nil
        }
        // Fließt in die Wiedererkennung ein: dieses Foto ist ein Beispiel für „kein Gerät“.
        gedaechtnis.markiere(eintragId: id, keinGeraet: true)
        trainingsmodus.aendere { r in
            guard let o = r.offen else { return }
            let rest = speicher.eintrag(o.traegerId)?.gruppe.map { Fotogruppen.mitglieder($0, in: speicher.eintraege) } ?? []
            if o.traegerId == id || rest.isEmpty { r.fertig() } else { r.offen?.zweitesFotoEntfernen(id, jetzt: Zeitgeber.jetzt) }
        }
        return e
    }

    /// „Ist Training → Sätze“ in der Vorschau: Foto wird Training (vom Nutzer gesetzt), gehört zur offenen Übung, wenn
    /// der Nutzer über „Kamera“ aus den Sätzen kam, sonst beginnt es eine neue. Fließt in die Wiedererkennung ein (Gerätefoto).
    /// Gibt den Träger der Übung zurück.
    @discardableResult
    public func istTraining(_ id: String, jetzt: Date = Zeitgeber.jetzt) async throws -> String {
        let fortsetzen = offeneUebung(jetzt: jetzt).flatMap { $0.fortsetzenBis }.map { jetzt <= $0 } ?? false
        let gruppe = trainingsmodus.regelAendern { r -> String in
            if !fortsetzen { r.fertig() } else { r.offen?.fortsetzenBis = nil }
            return r.gruppeFuerFoto()
        }
        let e = try speicher.aendere(id) {
            $0.artVermutung = .training
            $0.artQuelle = .nutzer
            $0.gruppe = gruppe
        }
        if gedaechtnis.merkmal(fuer: id) == nil, let daten = try? Data(contentsOf: speicher.fotoURL(fuer: id)),
           let m = await BildAnalyse.merkmal(fuer: daten) {
            gedaechtnis.merke(m, fuer: id, datum: e.aufgenommen)
        }
        gedaechtnis.markiere(eintragId: id, keinGeraet: false)
        let o = starteUebung(fuer: id, jetzt: jetzt, klarTraining: true)
        return o.traegerId
    }

    /// „Nächste Übung“: das nächste Foto beginnt eine neue Gruppe.
    public func naechsteUebung() {
        uebungAbschliessen()
    }

    /// Offene Übung: Träger der Sätze und alle Fotos, älteste zuerst (für die Leiste in der Kamera).
    public func aktuelleUebung(jetzt: Date = Zeitgeber.jetzt) -> (traeger: Eintrag, fotos: [Eintrag])? {
        guard offeneUebung(jetzt: jetzt) != nil else { return nil }
        let r = trainingsmodus.regel
        for g in [r.gruppe, r.letzteGruppe].compactMap({ $0 }) {
            let m = Fotogruppen.mitglieder(g, in: speicher.eintraege)
            if let t = Fotogruppen.traeger(g, in: speicher.eintraege), !m.isEmpty { return (t, m) }
        }
        return nil
    }

    /// Foto aus seiner Gruppe lösen („Foto gehört zu anderer Übung“): eigene, neue Gruppe.
    @discardableResult
    public func ausGruppeLoesen(_ id: String) throws -> Eintrag {
        try speicher.aendere(id) { $0.gruppe = UUID().uuidString.lowercased() }
    }

    /// Eintrag, an dem Sätze für dieses Foto gespeichert werden (Träger der Gruppe bzw. das Foto selbst).
    public func saetzeZiel(fuer id: String) -> String {
        guard let e = speicher.eintrag(id) else { return id }
        return Fotogruppen.saetzeZiel(fuer: e, in: speicher.eintraege).id
    }

    /// Vorbelegtes Gewicht: zuletzt in dieser Einheit (letzte 3 h) benutztes, sonst das letzte bekannte der Übung.
    public func gewichtVorbelegen(uebung: String?, ausser id: String? = nil, jetzt: Date = Zeitgeber.jetzt) -> Double? {
        Vorbelegung.gewicht(uebung: uebung, eintraege: speicher.alle, stand: standLeser.stand, ausser: id, jetzt: jetzt)
    }

    /// Ein Foto wurde verworfen („Neu aufnehmen“): Gehörte es zur offenen Übung und bleibt sie leer, wird sie
    /// geschlossen; sonst verliert sie nur dieses Foto.
    func fotoVerworfen(_ id: String) {
        trainingsmodus.aendere { r in
            guard let o = r.offen else { return }
            let rest = speicher.eintrag(o.traegerId).flatMap { $0.geloescht ? nil : $0 }?.gruppe
                .map { Fotogruppen.mitglieder($0, in: speicher.eintraege) } ?? []
            if rest.isEmpty || o.traegerId == id {
                r.offen = nil
                r.gruppeAbschliessen()
            } else {
                r.offen?.zweitesFotoEntfernen(id, jetzt: Zeitgeber.jetzt)
            }
        }
    }
}
