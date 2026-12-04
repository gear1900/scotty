import CryptoKit
import Foundation

// Vertrag 1.28: Ablauf der Consumer-Fassung („Scotty ohne Claude“).
//
// Nach jeder Änderung eines Eintrags und beim Aktivwerden läuft (entprellt, nie doppelt):
//  1. Auswertung auf dem Gerät für neue oder geänderte Einträge → `Geraet/eintraege/<id>.json`.
//  2. Tresor: Rückmeldungen einer eigenen KI einlesen (`tresor`).
//  3. Tagesstand selbst rechnen und `Stand/stand.json` schreiben, Scottys Notiz dazu.
//  4. Erinnerungen für den Rest des Tages planen (wenn eingeschaltet).
//  5. Tresor spiegeln (`tresor`).
extension ScottyKern {
    /// Auswertungen nur für Einträge der letzten Tage nachholen (ältere bleiben, wie sie sind).
    static let auswertenTage = 3.0
    /// Höchstens so viele Auswertungen je Durchgang; der Rest folgt im nächsten (App bleibt flüssig, iPhone kühl).
    static let auswertenJeDurchgang = 5
    /// Fassung der Auswertungs-Regeln. Steigt sie, rechnet die App frische Auswertungen (ohne bestätigte Menge) neu.
    /// K2 (26.11.): Notiz geht vor Foto. K10 (28.11.): die im Prüfstand gemessenen Regeln laufen jetzt auch in Scotty.
    static let kettenFassung = essensRegeln.name
    /// Die Regeln der Essens-Kette, mit denen Scotty rechnet (im Prüfstand an 90 Fotos gemessen, siehe `EssensRegeln`).
    static let essensRegeln = EssensRegeln.k10

    /// Ein Essens- oder Getränkefoto, das in unter 1,5 s als „nicht erkannt“ endet: So schnell antwortet das Modell nie
    /// (kleinste Frage 1,2 s, dazu das Lesen des Textes), es war also nicht erreichbar (28.11.: drei Fotos beim Start
    /// im Hintergrund nach 0,7 s „Unbekannt“).
    static func ohneModellAntwort(_ a: GeraetAuswertung, _ e: Eintrag) -> Bool {
        !e.istNurText && e.restZu == nil && [.essen, .getraenk].contains(auswertungsArt(e)) && a.weg == .keiner && a.sekunden < 1.5
            && ModellArt.beschreibung.contains("SystemLanguageModel")
    }

    /// F30 (Gerätetest 1.12.): Ein Essens- oder Getränkefoto, das ausgewertet wurde, während Apples Sprachmodell fehlte
    /// oder noch lud („Ohne Sprachmodell nicht erkannt“). Ist das Modell inzwischen bereit, wertet Scotty es noch einmal
    /// aus; danach trägt die Auswertung den Namen des Modells und bleibt.
    static func ohneModellAusgewertet(_ a: GeraetAuswertung, _ e: Eintrag) -> Bool {
        !e.istNurText && e.restZu == nil && [.essen, .getraenk].contains(auswertungsArt(e)) && a.modell.hasPrefix(EssensAuswertung.ohneModell)
    }

    /// Art, mit der das iPhone einen Eintrag auswertet: bei Fotos die des Eintrags, außer die Notiz nennt sicher Essen
    /// oder ein Getränk, wo das Gerät ein Supplement oder „Sonstiges“ vermutet hat (F47, `ArtEntscheidung.mitNotiz`).
    /// Texte ordnet `TextVerstehen` selbst ein.
    static func auswertungsArt(_ e: Eintrag) -> Art {
        e.istNurText ? e.art : ArtEntscheidung.mitNotiz(art: e.art, quelle: e.artQuelle, notiz: e.notiz)
    }

    /// Anstoßen (beliebig oft): läuft gerade ein Durchgang, folgt genau einer danach.
    public func consumerAnstossen() {
        guard consumerAktiv, !angehalten else { return }
        if consumerAufgabe != nil {
            consumerErneut = true
            return
        }
        consumerAufgabe = Task { [weak self] in
            guard let self else { return }
            var erster = true
            repeat {
                if !erster { try? await Task.sleep(for: .seconds(2)) }   // iPhone kühl, Kamera frei
                erster = false
                self.consumerErneut = false
                await self.consumerLauf()
            } while self.consumerErneut
            self.consumerAufgabe = nil
        }
    }

    /// Ein ganzer Durchgang. Öffentlich für Tests.
    public func consumerLauf(jetzt: Date = Zeitgeber.jetzt) async {
        await startAufgabe?.value
        let art = betriebsart
        geraetArbeitet = true
        defer { geraetArbeitet = false }

        if geraetErgebnisse.isEmpty {
            geraetErgebnisseLaden(jetzt: jetzt)
        }
        await auswertungenNachholen(jetzt: jetzt)
        await claudeNachholen(jetzt: jetzt)

        var einleseFehler: [String] = []
        if art == .tresor {
            _ = await tresor.rueckmeldungenEinlesen(ziel: ort.rueckmeldungOrdner)
            einleseFehler = await tresor.letzteEinleseFehler
        }

        await standRechnen(jetzt: jetzt)

        // Spur C: Essen, Getränke, Gewicht, Körperfett nach Apple Health (nur mit Schalter, Fehler still).
        if einstellungen.healthSchreiben {
            await healthSchreiben(jetzt: jetzt)
        }

        if einstellungen.erinnerungenAn {
            await erinnerungenPlanen(jetzt: jetzt)
        }

        if art == .tresor {
            let sicherungFehler = sicherungSchreiben()
            let bericht = await tresor.spiegeln(quelle: ort.documents)
            tresorZuletzt = await tresor.zuletztGespiegelt
            tresorFehler = sicherungFehler + bericht.fehler + einleseFehler
        }
    }

    /// `Sicherung/` (Einstellungen, Geräte- und Text-Gedächtnis) in die Ablage legen, damit der Tresor alles für eine
    /// Wiederherstellung enthält. Nur in der echten App (Tests und Demo haben eigene Einstellungen).
    func sicherungSchreiben() -> [String] {
        guard consumerAktiv else { return [] }
        return TresorSicherung.schreiben(nach: ort.documents, domaene: Self.domaene, defaults: einstellungen.speicher,
                                         geraeteDatei: gedaechtnis.datei, texteDatei: texte.datei)
    }

    // MARK: 1. Auswertung auf dem Gerät

    func auswertungenNachholen(jetzt: Date) async {
        let grenze = jetzt.addingTimeInterval(-Self.auswertenTage * 86_400)
        // Auch nachgetragene Einträge (alt aufgenommen, frisch geändert); gescheiterte nicht endlos wiederholen.
        let kandidaten = speicher.eintraege
            .filter { ($0.aufgenommen >= grenze || $0.geaendert >= grenze) && !auswertungGescheitert.contains($0.id) }
            // Älteste zuerst: Das zweite Foto einer Mahlzeit sieht so schon, was im ersten erkannt wurde.
            .sorted { $0.aufgenommen < $1.aufgenommen }
        try? Dateien.ordnerAnlegen(ort.geraetEintraegeOrdner)
        if mahlzeitNotizenGeladen == false { mahlzeitNotizenLaden() }
        let modellBereit = essensModell() != nil
        var erledigt = 0
        for e in kandidaten {
            let vorher = gelesenAuswertung(e.id)
            let erzwingen = neuBewerten.contains(e.id)
            if !erzwingen, let vorher, vorher.revision >= e.revision {
                if vorher.mengeBestaetigt { continue }
                // Aktuell, außer die übrigen Fotos der Mahlzeit sehen inzwischen anders aus (gemeinsam bewerten).
                // Neu bewerten nur, wenn sich für die Mahlzeit etwas Entscheidendes geändert hat: das Restaurant
                // (z. B. McDonald's an den Pommes erkannt) oder die Notiz zur Mahlzeit – nicht bei jedem Namen.
                let umfeldNeu = [.essen, .getraenk].contains(Self.auswertungsArt(e)) ? mahlzeitUmfeld(vor: e) : []
                let notizNeu = mahlzeitNotiz(fuer: e)
                let gleichesUmfeld = EssensAuswertung.restaurant(umfeld: vorher.umfeld ?? [], notiz: vorher.mahlzeitNotiz)
                    == EssensAuswertung.restaurant(umfeld: umfeldNeu, notiz: notizNeu)
                    && (vorher.mahlzeitNotiz ?? "") == (notizNeu ?? "")
                // Neue Fassung der Kette: nur Fotos des letzten Tages neu rechnen, ältere behalten ihr Ergebnis.
                // Auch neu rechnen, was beim letzten Mal ohne Antwort des Modells als „Unbekannt“ abgelegt wurde,
                // und (F30) was ohne Modell ausgewertet wurde, sobald es bereit ist (ganzes Fenster `auswertenTage`).
                let alteFassung = ((!vorher.modell.hasSuffix(Self.kettenFassung) || Self.ohneModellAntwort(vorher, e))
                    && jetzt.timeIntervalSince(e.aufgenommen) < 86_400)
                    || (modellBereit && Self.ohneModellAusgewertet(vorher, e))
                if !alteFassung, gleichesUmfeld || (umfeldRunden[e.id] ?? 0) >= 1 { continue }
                if !alteFassung { umfeldRunden[e.id, default: 0] += 1 }
            }
            if erledigt >= Self.auswertenJeDurchgang {
                consumerErneut = true
                break
            }
            erledigt += 1
            neuBewerten.remove(e.id)
            // Mengen schon bestätigt, Art und Notiz unverändert: Bestätigung behalten, nur die Revision nachziehen.
            if !erzwingen, var vorher, vorher.mengeBestaetigt, vorher.art == Self.auswertungsArt(e), (vorher.notiz ?? "") == e.notiz {
                vorher.revision = e.revision
                schreibeAuswertung(vorher)
                continue
            }
            guard var neu = await geraetAuswertung(fuer: e) else {
                auswertungGescheitert.insert(e.id)
                continue
            }
            // Das Modell hat gar nicht geantwortet (App im Hintergrund, iPhone gesperrt): nichts ablegen, sonst stünde
            // „Unbekannt“ fest. Beim nächsten Start der App wird der Eintrag wieder versucht.
            if Self.ohneModellAntwort(neu, e) {
                auswertungGescheitert.insert(e.id)
                continue
            }
            neu.notiz = e.notiz
            if [.essen, .getraenk].contains(neu.art) {
                neu.umfeld = mahlzeitUmfeld(vor: e)
                neu.mahlzeitNotiz = mahlzeitNotiz(fuer: e)
            }
            neu.modell += " · " + Self.kettenFassung
            // Hat Claude diesen Stand schon geprüft, bleibt Claudes Ergebnis; das neue des iPhones wird gemerkt.
            if let vorher { neu = ClaudeKontrolle.behalten(vorher: vorher, neu: neu) }
            guard schreibeAuswertung(neu) else {
                auswertungGescheitert.insert(e.id)
                continue
            }
            if neu.art == .essen || neu.art == .getraenk, !neu.mengeBestaetigt, e.foto != nil,
               einstellungen.mengeFragen, !claudeAktiv, jetzt.timeIntervalSince(e.aufgenommen) < 15 * 60 {
                mengeOffen = neu
            }
        }
    }

    public func gelesenAuswertung(_ id: String) -> GeraetAuswertung? {
        guard let d = try? Data(contentsOf: ort.geraetDatei(id)) else { return nil }
        return try? JSONFormat.dekodierer(.geraet).decode(GeraetAuswertung.self, from: d)
    }

    @discardableResult
    func schreibeAuswertung(_ a: GeraetAuswertung) -> Bool {
        guard let d = try? JSONFormat.kodierer(.geraet).encode(a) else { return false }
        try? Dateien.ordnerAnlegen(ort.geraetEintraegeOrdner)
        let ok = (try? Dateien.schreibeAtomar(d, nach: ort.geraetDatei(a.eintragId))) != nil
        if ok { geraetErgebnisse[a.eintragId] = a }
        return ok
    }

    /// Vorhandene Auswertungen der letzten Tage einlesen (für „vorläufig“ nach einem Neustart).
    func geraetErgebnisseLaden(jetzt: Date = Zeitgeber.jetzt) {
        let grenze = jetzt.addingTimeInterval(-Self.auswertenTage * 86_400)
        for e in speicher.eintraege where e.aufgenommen >= grenze || e.geaendert >= grenze {
            if geraetErgebnisse[e.id] == nil, let a = gelesenAuswertung(e.id) { geraetErgebnisse[e.id] = a }
        }
    }

    /// Mengen-Blatt bestätigt: Auswertung speichern, Produkte merken, neu rechnen.
    public func mengeBestaetigen(_ a: GeraetAuswertung) {
        var a = a
        a.mengeBestaetigt = true
        // Neue Revision des Eintrags: Tresor und eine eigene KI sehen die Änderung; bestätigte Mengen sind Tatsache.
        if let neu = try? speicher.aendere(a.eintragId, erzwingen: true, { _ in }) { a.revision = neu.revision }
        for i in a.posten.indices where a.posten[i].sicherheit != nil { a.posten[i].sicherheit = 2 }
        schreibeAuswertung(a)
        if mengeOffen?.eintragId == a.eintragId { mengeOffen = nil }
        consumerAnstossen()
    }

    /// Je Eintrag die passende Auswertung: Essen/Getränk über die Essens-Kette, Text über `TextVerstehen`,
    /// sonst eine kurze Auswertung ohne Nährwerte (Waage, Training, Supplement, Sonstiges).
    func geraetAuswertung(fuer e: Eintrag) async -> GeraetAuswertung? {
        let start = Zeitgeber.jetzt
        let modell = ModellArt.beschreibung
        // Rest-Foto: Das iPhone zählt nichts (es kann den Rest nicht gegen die Mahlzeit rechnen); mit Claude bestimmt
        // Claude, was übrig ist, und das zählt negativ.
        if e.restZu != nil, !e.istNurText {
            return GeraetAuswertung(eintragId: e.id, revision: e.revision, art: .essen, weg: .keiner, posten: [],
                                    sicherheit: "mittel", beschreibung: "Rest zur Mahlzeit", modell: modell,
                                    sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
        }
        if e.istNurText {
            let text = e.notiz
            let einordnung = await TextVerstehen.einordnen(text, vorschlag: e.artQuelle == .nutzer ? e.art : nil)
            // Nur Essen und Getränke gehen durch die Essens-Kette. Supplements („Magnesium“) und Befinden mit
            // Essenswort („Pizza gegessen, danach Bauchweh“) buchen keine Mahlzeit (Prüfer-Funde 7 und 9).
            if let essen = einordnung.essenText, einordnung.befinden == nil, [.essen, .getraenk].contains(einordnung.art) {
                return await essenAuswerten(text: essen, art: einordnung.art, eintrag: e)
            }
            var beschreibung = text
            if einordnung.art == .supplement {
                beschreibung = SupplementName.beschreibung(name: SupplementName.erkennen(notiz: text, eigene: eigeneSupplements),
                                                           notiz: text)
            }
            if let b = einordnung.befinden { beschreibung = "Befinden notiert: \(b.art)" }
            if einordnung.art == .training {
                let name = einordnung.trainingUebung ?? text
                beschreibung = einordnung.trainingDauerMin.map { "\(name) \($0) min" } ?? name
            }
            return GeraetAuswertung(eintragId: e.id, revision: e.revision, art: einordnung.art, weg: .text, posten: [],
                                    sicherheit: einordnung.sicher ? "mittel" : "niedrig", beschreibung: beschreibung,
                                    befinden: einordnung.befinden, trainingDauerMin: einordnung.trainingDauerMin,
                                    modell: modell, sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
        }
        let art = Self.auswertungsArt(e)
        switch art {
        case .essen, .getraenk:
            guard let jpeg = try? Data(contentsOf: speicher.fotoURL(fuer: e.id)) else { return nil }
            return await essenAuswerten(jpeg: jpeg, art: art, eintrag: e)
        case .training:
            let name = e.training?.uebung ?? "Training"
            return GeraetAuswertung(eintragId: e.id, revision: e.revision, art: .training, weg: .keiner, posten: [],
                                    sicherheit: e.training?.uebung == nil ? "niedrig" : "hoch", beschreibung: name,
                                    modell: modell, sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
        case .supplement:
            // Welches Supplement? Notiz und Aufschrift der Packung (F46: sonst blieb Kreatin offen).
            var packung: [String] = []
            if let jpeg = try? Data(contentsOf: speicher.fotoURL(fuer: e.id)) { packung = await BildAnalyse.text(fuer: jpeg) }
            let name = SupplementName.erkennen(notiz: e.notiz, packung: packung, eigene: eigeneSupplements)
            return GeraetAuswertung(eintragId: e.id, revision: e.revision, art: .supplement, weg: .keiner, posten: [],
                                    sicherheit: "mittel", beschreibung: SupplementName.beschreibung(name: name, notiz: e.notiz),
                                    modell: modell, sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
        case .waage, .sonstiges:
            let titel = e.notiz.isEmpty ? e.art.name : "\(e.art.name): \(e.notiz)"
            return GeraetAuswertung(eintragId: e.id, revision: e.revision, art: e.art, weg: .keiner, posten: [],
                                    sicherheit: "mittel", beschreibung: titel, modell: modell,
                                    sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
        }
    }

    /// Namen der Supplements unter Ich › Supplements.
    var eigeneSupplements: [String] { (einstellungen.supplements ?? []).map(\.name) }

    // MARK: Essens-Kette (Spur C)

    /// Alle Essens- und Getränkefotos derselben Mahlzeit wie `e` (Fotos mit höchstens 20 min Abstand, verkettet).
    func mahlzeitFotos(_ e: Eintrag) -> [Eintrag] {
        let essen = speicher.eintraege.filter { !$0.geloescht && [.essen, .getraenk].contains(Self.auswertungsArt($0)) && $0.foto != nil }
            .sorted { $0.aufgenommen < $1.aufgenommen }
        guard let i = essen.firstIndex(where: { $0.id == e.id }) else { return [e] }
        var von = i, bis = i
        while von > 0, essen[von].aufgenommen.timeIntervalSince(essen[von - 1].aufgenommen) <= MahlzeitGruppen.abstand { von -= 1 }
        while bis < essen.count - 1, essen[bis + 1].aufgenommen.timeIntervalSince(essen[bis].aufgenommen) <= MahlzeitGruppen.abstand { bis += 1 }
        return Array(essen[von...bis])
    }

    /// Was das iPhone auf den übrigen Fotos derselben Mahlzeit erkannt hat (davor und danach), z. B. „McDonald's
    /// Pommes Frites mittel“. Bewusst ohne Korrekturen von außen: Das iPhone soll es allein schaffen (Entscheid 26.11.).
    func mahlzeitUmfeld(vor e: Eintrag) -> [String] {
        let namen = mahlzeitFotos(e).filter { $0.id != e.id }
            .flatMap { d in geraetErgebnisse[d.id]?.posten.map(\.name).filter { $0 != "Unbekannt" } ?? [] }
        var gesehen = Set<String>()
        return namen.filter { gesehen.insert($0).inserted }
    }

    /// Notiz zur ganzen Mahlzeit, zu der `e` gehört.
    func mahlzeitNotiz(fuer e: Eintrag) -> String? {
        mahlzeitFotos(e).lazy.compactMap { self.mahlzeitNotizen[$0.id] }.first { !$0.isEmpty }
    }

    /// Notiz für die ganze Mahlzeit setzen (am ersten Foto gemerkt) und alle Fotos der Mahlzeit neu bewerten.
    public func mahlzeitNotizSetzen(_ text: String, eintragIds: [String]) {
        if mahlzeitNotizenGeladen == false { mahlzeitNotizenLaden() }
        let fotos = eintragIds.compactMap { speicher.eintrag($0) }.flatMap { mahlzeitFotos($0) }
        let ids = Array(Set(fotos.map(\.id) + eintragIds))
        for id in ids { mahlzeitNotizen[id] = nil }
        let erster = fotos.min { $0.aufgenommen < $1.aufgenommen }?.id ?? eintragIds.first
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let erster, !t.isEmpty { mahlzeitNotizen[erster] = t }
        mahlzeitNotizenSpeichern()
        neuBewerten.formUnion(ids)
        consumerAnstossen()
    }

    var mahlzeitNotizenDatei: URL { ort.geraetOrdner.appendingPathComponent("mahlzeit-notizen.json") }

    func mahlzeitNotizenLaden() {
        mahlzeitNotizenGeladen = true
        guard let d = try? Data(contentsOf: mahlzeitNotizenDatei),
              let n = try? JSONFormat.dekodierer(.geraet).decode([String: String].self, from: d) else { return }
        mahlzeitNotizen = n
    }

    func mahlzeitNotizenSpeichern() {
        guard let d = try? JSONFormat.kodierer(.geraet).encode(mahlzeitNotizen) else { return }
        try? Dateien.ordnerAnlegen(ort.geraetOrdner)
        try? Dateien.schreibeAtomar(d, nach: mahlzeitNotizenDatei)
    }

    func essenAuswerten(jpeg: Data, art: Art, eintrag e: Eintrag) async -> GeraetAuswertung {
        var kette = EssensAuswertung(produkte: Produktliste.laden(ort), modell: essensModell())
        kette.umfeld = mahlzeitUmfeld(vor: e)
        kette.mahlzeitNotiz = mahlzeitNotiz(fuer: e)
        kette.restaurant = EssensAuswertung.restaurant(umfeld: kette.umfeld, notiz: kette.mahlzeitNotiz)
        kette.regeln = Self.essensRegeln
        return await kette.auswerten(jpeg: jpeg, notiz: e.notiz.isEmpty ? nil : e.notiz, art: art,
                                     eintragId: e.id, revision: e.revision).auswertung
    }

    func essenAuswerten(text: String, art: Art, eintrag e: Eintrag) async -> GeraetAuswertung {
        var kette = EssensAuswertung(produkte: Produktliste.laden(ort))
        kette.regeln = Self.essensRegeln
        return await kette.auswerten(text: text, art: art, eintragId: e.id, revision: e.revision).auswertung
    }

    // MARK: 3. Tagesstand

    func standRechnen(jetzt: Date) async {
        let ziele = tagesZiele
        let immer = einstellungen.immerUebernehmen
        let eintraege = speicher.alle
        let gesundheitTage = gesundheit.tage
        let uhrTrainings = gesundheit.workouts
        let bandTage = band.tage
        let gewicht = gewichtVerlauf
        let namen = training.gelernteNamen
        let mitSchlaf = einstellungen.tagEndetMitSchlaf
        let o = ort
        let zieleWerte = ziele.alsZiele
        let alteNotiz = letzteScottyNotiz?.text
        let plaene = tagesplaeneFuerStand()
        // Rechnen und Schreiben im Hintergrund (Prüfer-Fund 13). Erst ohne neue Notiz, dann mit.
        guard let roh = await Task.detached(priority: .utility, operation: {
            try? GeraeteZentraleLauf.laufen(
                ort: o, eintraege: eintraege, ziele: zieleWerte, gesundheit: gesundheitTage, band: bandTage,
                gewicht: gewicht, immerUebernehmen: immer, scottyNotiz: alteNotiz, gelernteNamen: namen, tagEndetMitSchlaf: mitSchlaf, tagesplaene: plaene, uhrTrainings: uhrTrainings, jetzt: jetzt)
        }).value else { return }
        let signatur = Self.notizSignatur(roh.heute, jetzt: jetzt)
        if letzteScottyNotiz?.signatur != signatur {
            let notiz = await ScottyTexte.scottyNotiz(heute: roh.heute, ziele: ziele.alsZiele, zielArt: ziele.kcalArt,
                                                    untergrenzeKcal: untergrenzeKcal, jetzt: jetzt)
            letzteScottyNotiz = (signatur, notiz)
            _ = await Task.detached(priority: .utility, operation: {
                try? GeraeteZentraleLauf.laufen(
                    ort: o, eintraege: eintraege, ziele: zieleWerte, gesundheit: gesundheitTage, band: bandTage,
                    gewicht: gewicht, immerUebernehmen: immer, scottyNotiz: notiz, gelernteNamen: namen, tagEndetMitSchlaf: mitSchlaf, tagesplaene: plaene, uhrTrainings: uhrTrainings, jetzt: jetzt)
            }).value
        }
        offeneVorschlaege = immer ? [] : await Task.detached(priority: .utility, operation: {
            GeraeteZentraleLauf.offeneVorschlaege(ort: o, eintraege: eintraege)
        }).value
        await standLeser.neuLaden()
    }

    /// Neue Notiz nur, wenn sich die Zahlen des Tages oder die Tageszeit (je 2 Stunden) geändert haben.
    static func notizSignatur(_ h: Heute?, jetzt: Date) -> String {
        guard let h else { return "leer" }
        let stunde = Calendar.current.component(.hour, from: jetzt) / 2
        func r(_ x: Double?) -> String { x.map { String(Int($0.rounded())) } ?? "-" }
        return [h.datum, r(h.kcal), r(h.eiweissG), r(h.trinkenMl), r(h.koffeinMg), String(h.mahlzeiten.count),
                String(stunde)].joined(separator: "|")
    }

    /// Alter aus dem Geburtsjahr, das Jahr immer gregorianisch in der Zeitzone des Kalenders (F37: mit buddhistischem
    /// Gerätekalender wären es 543 Jahre mehr).
    static func alter(geburtsjahr: Int, jetzt: Date, kalender: Calendar = .current) -> Int {
        VertragsZeit.jahr(jetzt, zone: kalender.timeZone) - geburtsjahr
    }

    /// Mindestmenge beim Abnehmen (Grundumsatz bzw. 1.200/1.500 kcal), wenn das Profil reicht.
    var untergrenzeKcal: Double? {
        let p = einstellungen.profil
        guard let kg = aktuellesGewicht ?? p.gewichtKg else { return nil }
        let alter = p.geburtsjahr.map { Self.alter(geburtsjahr: $0, jetzt: Zeitgeber.jetzt) }
        let gu = ZielRechnung.grundumsatz(gewichtKg: kg, groesseCm: p.groesseCm, alter: alter, geschlecht: p.geschlecht)
        return ZielRechnung.untergrenze(grundumsatz: gu, geschlecht: p.geschlecht)
    }

    /// Vorschläge einer eigenen KI annehmen (Schalter „immer übernehmen“ aus).
    public func vorschlaegeAnnehmen(_ ids: [String]) {
        try? GeraeteZentraleLauf.annehmen(ids: ids, ort: ort)
        consumerAnstossen()
    }

    // MARK: 4. Erinnerungen

    /// Die Supplements, an die erinnert wird: die eingestellten; wurde nie gefragt, ein Kreatin aus dem Stand,
    /// stündlich ab 8 Uhr.
    public var erinnerungsSupplements: [ErinnerungsSupplement] {
        if let s = einstellungen.supplements { return s }
        return (standLeser.stand?.heute?.supplements ?? []).first { $0.name.lowercased().contains("kreatin") }
            .map { [ErinnerungsSupplement(name: $0.name, dosis: "5 g", ab: 8, stuendlich: true)] } ?? []
    }

    /// Die Supplements für die Seite „Essen“: die eingestellten mit „heute genommen“, dazu was der Stand sonst
    /// als genommen führt.
    public func supplementeHeute(jetzt: Date = Zeitgeber.jetzt) -> [SupplementStatus] {
        let stand = standLeser.stand
        let eigene = ErinnerungsLage.supplementStand(erinnerungsSupplements, stand: stand, eintraege: speicher.eintraege,
                                                     jetzt: jetzt)
        var aus = eigene.map { SupplementStatus(name: $0.supplement.name, genommen: $0.genommen) }
        for s in stand?.heute?.supplements ?? [] where !eigene.contains(where: { $0.supplement.passt(zu: s.name) })
            && !aus.contains(where: { $0.name == s.name }) {
            aus.append(s)
        }
        return aus
    }

    /// „Genommen“ antippen: ein Texteintrag wie vom Widget („Kreatin 5 g“), höchstens einmal am Tag.
    public func supplementAbhaken(_ name: String, jetzt: Date = Zeitgeber.jetzt) {
        guard let s = erinnerungsSupplements.first(where: { $0.name == name }),
              !ErinnerungsLage.supplementStand([s], stand: standLeser.stand, eintraege: speicher.eintraege, jetzt: jetzt)
                .contains(where: \.genommen) else { return }
        _ = try? neuerText(s.mitDosis, art: .supplement, zeitpunkt: jetzt)
        consumerAnstossen()
    }

    /// Liste aus der Einrichtung bzw. aus „Ich“ übernehmen; fragt beim ersten Supplement nach Mitteilungen.
    public func setzeSupplements(_ liste: [ErinnerungsSupplement]) {
        einstellungen.supplements = liste
        Task {
            if !liste.isEmpty { _ = await erinnerungen?.erlaubnisAnfragen() }
            consumerAnstossen()
        }
    }

    func erinnerungenPlanen(jetzt: Date) async {
        let stand = standLeser.stand
        let liste = erinnerungsSupplements
        let ziele = tagesZiele
        let untergrenze = untergrenzeKcal
        // Nur der Stand von heute zählt für den Abendbericht (nicht der Bio-Vortag von heute Nacht).
        let heuteDatum = VertragsZeit.tagText(jetzt)
        let heute = stand?.heute.flatMap { $0.datum == heuteDatum ? $0 : nil }
        let tag = Calendar.current.component(.weekday, from: jetzt)
        let trainingstag: String? = stand?.training.planHeute == nil && einstellungen.trainingstage.contains(tag)
            ? "Training" : nil
        let abend: @Sendable (ErinnerungsLage) async -> String = { _ in
            await ScottyTexte.abendbericht(heute: heute, ziele: ziele.alsZiele, zielArt: ziele.kcalArt,
                                          untergrenzeKcal: untergrenze)
        }
        // Abgelaufene Pausen (F16) gleich aus den Einstellungen nehmen.
        let pause = einstellungen.supplementPause.aktuell(jetzt: jetzt, kalender: .current)
        if pause != einstellungen.supplementPause { einstellungen.supplementPause = pause }
        let lage = ErinnerungsLage.bauen(
            stand: stand, eintraege: speicher.eintraege, kcalArt: ErinnerungsKcalArt(text: ziele.kcalArt.rawValue),
            supplements: liste, trainingstag: trainingstag, supplementPause: pause, jetzt: jetzt)
        await erinnerungen?.planen(lage: lage, voraus: liste, zustandsDatei: erinnerungZustand, abendbericht: abend,
                                   jetzt: jetzt)
        abendberichteLaden(jetzt: jetzt)
    }

    /// Was an Erinnerungen kam und eingetragen ist (in der echten App `Application Support/Scotty/erinnerung_stand.json`).
    var erinnerungZustand: URL {
        basisOrdner.appendingPathComponent("erinnerung_stand.json")
    }

    /// Liest die Abendberichte von heute und gestern aus dem Erinnerungsstand (F32), wie sie in der Mitteilung stehen.
    func abendberichteLaden(jetzt: Date, kalender: Calendar = .current) {
        guard let z = ErinnerungsSpeicher.lesen(erinnerungZustand) else { return }
        let heute = kalender.startOfDay(for: jetzt)
        let gestern = kalender.date(byAdding: .day, value: -1, to: heute) ?? heute
        var neu: [String: ErinnerungsZustand.Abendbericht] = [:]
        for tag in [gestern, heute].map({ VertragsZeit.tagText($0, kalender: kalender) }) {
            neu[tag] = z.abendbericht(am: tag, kalender: kalender)
        }
        if neu != abendberichte { abendberichte = neu }
    }

    /// Text für die Karte auf „Heute“ (F32, Entscheid 2.12.): Ab 20:30 ersetzt der Abendbericht „Von Scotty“. Es ist derselbe
    /// Text wie in der Mitteilung, nicht neu erzeugt; erst wenn ihre Zeit da ist. `datum`: der Tag, den „Heute“ zeigt
    /// (nach Mitternacht bis zum Schlafen der Vortag). `nil` = keiner, dann bleibt „Von Scotty“.
    public func abendberichtText(datum: String, jetzt: Date = Zeitgeber.jetzt) -> String? {
        guard let b = abendberichte[datum], b.zeit <= jetzt else { return nil }
        let text = b.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Schalter in „Daten und KI“: an = Erlaubnis fragen und planen, aus = alles entfernen.
    public func erinnerungenSchalten(_ an: Bool) {
        einstellungen.erinnerungenAn = an
        Task {
            if an {
                _ = await erinnerungen?.erlaubnisAnfragen()
                consumerAnstossen()
            } else {
                await erinnerungen?.alleEntfernen()
            }
        }
    }

    /// Beim Start einmal: Anzeige bei offener App, Erlaubnis, erster Durchgang.
    func consumerHochfahren() async {
        guard consumerAktiv else { return }
        erinnerungen?.anzeigeEinrichten()
        // Ein Abendbericht von vorhin steht gleich auf „Heute“, nicht erst nach dem ersten Durchgang (F32).
        abendberichteLaden(jetzt: Zeitgeber.jetzt)
        // Erlaubnis nicht im Start abwarten (der Dialog darf Start und Widgets nicht aufhalten).
        if einstellungen.erinnerungenAn, !speicher.eintraege.isEmpty {
            Task { _ = await erinnerungen?.erlaubnisAnfragen() }
        }
        consumerAnstossen()
    }

    // MARK: 5. Tresor

    public func tresorSpiegelnJetzt() async {
        let sicherungFehler = sicherungSchreiben()
        let bericht = await tresor.spiegeln(quelle: ort.documents)
        tresorZuletzt = await tresor.zuletztGespiegelt
        tresorFehler = sicherungFehler + bericht.fehler
    }

    /// „Aus einem Tresor wiederherstellen“, Schritt 1: entschlüsseln und für den nächsten Start bereitlegen.
    public func tresorWiederherstellenVorbereiten(ordner: URL, schluessel: SymmetricKey,
                                                  fortschritt: @escaping @Sendable (Int, Int) -> Void) async throws
        -> TresorWiederherstellung.Bericht {
        let basis = basisOrdner
        return try await Task.detached(priority: .userInitiated) {
            let zugriff = ordner.startAccessingSecurityScopedResource()
            defer { if zugriff { ordner.stopAccessingSecurityScopedResource() } }
            return try TresorWiederherstellung.vorbereiten(ordner: ordner, schluessel: schluessel, basis: basis,
                                                           fortschritt: fortschritt)
        }.value
    }

    public func tresorNeuerSchluessel() async throws {
        _ = try await tresor.neuerSchluessel()
        await tresorSpiegelnJetzt()
    }
}

extension GeraetAuswertung {
    /// Ergebnis-Satz im Stil der Zentrale: „yfood Fruity Mango 500 ml · 500 kcal · 30 g Eiweiß · Quelle: Produktliste“.
    /// Zahlen in der einen Form (F39, Entscheid 1.12.): „1.234 kcal“.
    public var ergebnisText: String {
        guard !posten.isEmpty else { return beschreibung }
        func zahl(_ x: Double) -> String { Zahlformat.ganz(x) }
        var teile: [String] = [posten.map { p in
            p.menge.map { "\(p.name) \(zahl($0)) \(p.einheit)" } ?? p.name
        }.joined(separator: " + ")]
        let k = posten.compactMap(\.kcal)
        if !k.isEmpty { teile.append("\(zahl(k.reduce(0, +))) kcal") }
        let e = posten.compactMap(\.eiweissG)
        if !e.isEmpty, e.reduce(0, +) >= 1 { teile.append("\(zahl(e.reduce(0, +))) g Eiweiß") }
        let quellen = Set(posten.map(\.quelle))
        let q: String = quellen.count == 1 ? (quellen.first.map(Self.quelleText) ?? "iPhone") : "mehrere"
        teile.append("Quelle: iPhone, \(q)")
        return teile.joined(separator: " · ")
    }

    static func quelleText(_ q: NaehrwertQuelle) -> String {
        switch q {
        case .nutzer: "deine Angabe"
        case .etikett: "Etikett"
        case .strichcode: "Strichcode"
        case .produktliste: "Produktliste"
        case .tabelle: "Nährwerttabelle"
        case .schaetzung: "geschätzt"
        case .claude: "Claude"
        }
    }
}
