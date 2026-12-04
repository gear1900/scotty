import Foundation
import Observation

/// Zentrale Anlaufstelle für die Oberfläche: hält alle Teile des Kerns zusammen und bietet die Abläufe
/// („neues Foto“, „Sätze speichern“ …) als einzelne Aufrufe an. In der App einmal anlegen und per
/// `.environment(kern)` weiterreichen.
@MainActor
@Observable
public final class ScottyKern {
    public let speicher: EintragsSpeicher
    public let standLeser: StandLeser
    public let gedaechtnis: GeraeteGedaechtnis
    /// Gelernter Text der Trainingsfotos (A9).
    public let texte: TextGedaechtnis
    public let einstellungen: Einstellungen
    public let ortung: StudioOrtung
    public let ablage: Ablage
    /// Apple Health (nur lesen) und `Gesundheit/gesundheit.json`.
    public let gesundheit: Gesundheit
    /// Polar Loop per Bluetooth: Live-Puls und `Gesundheit/band.json`.
    public let band: Band
    /// Die Rückmeldungen des Nutzers „müde“ / „viel Energie“ (Kurzbefehle und Seite „Energie“).
    public let befinden: Befinden
    /// Offene Übung, Supersätze, Sprachbefehle, Übungswahl (`Training/Trainingssitzung`).
    public let training: Trainingssitzung
    /// Neues Foto bis zum Eintrag: Rohaufnahme, Vision, Studio-Ort, Geräte-Erkennung (`Erkennung/Fotokette`).
    public let fotokette: Fotokette
    /// Profil, Wecker, Labor, Waage, Statusbilder und Befinden als Datei im Ablageort (`Speicher/Dateispiegel`).
    public let spiegel: Dateispiegel
    /// Geplante Wecker und das Protokoll „vom Wecker oder von selbst aufgewacht“.
    public let wecker: WeckerSpeicher
    /// Statusbilder für den Zeitraffer (eigener Ordner, keine Einträge).
    public let statusbilder: StatusbildSpeicher
    /// Laborbefunde (nur die Werte, nicht die Fotos).
    public let labor: LaborSpeicher
    /// Die Körperfettwaage (Renpho MorphoScan) direkt per Bluetooth.
    public let waage: Waage
    /// Vertrag 1.28: verschlüsselte Kopie (nur Betriebsart `tresor`).
    public let tresor: TresorSpiegel
    /// Anzeige für die Tresor-Seite.
    public internal(set) var tresorZuletzt: Date?
    public internal(set) var tresorFehler: [String] = []
    /// Offene Vorschläge einer eigenen KI (nur ohne „immer übernehmen“).
    public internal(set) var offeneVorschlaege: [RueckmeldungEintrag] = []
    /// Läuft gerade eine Auswertung auf dem Gerät?
    public internal(set) var geraetArbeitet = false
    @ObservationIgnored var consumerAufgabe: Task<Void, Never>?
    @ObservationIgnored var consumerErneut = false
    /// Nur in der echten App (nicht im Demo, nicht in Tests mit eigener Wurzel).
    @ObservationIgnored let consumerAktiv: Bool
    /// Wurzel der lokalen Daten (Application Support/Scotty in der echten App).
    @ObservationIgnored public let basisOrdner: URL
    /// `UserDefaults`-Domäne der echten App (für Tresor-Sicherung und Wiederherstellung).
    public static var domaene: String { Bundle.main.bundleIdentifier ?? "de.jopfattheicher.scotty" }
    /// Einträge, deren Auswertung in dieser Sitzung scheiterte (nicht endlos wiederholen).
    @ObservationIgnored var auswertungGescheitert: Set<String> = []
    /// Mitteilungen planen (`Erinnerung/Erinnerungsdienst`); die App übergibt ihren Planer, Tests keinen.
    @ObservationIgnored public let erinnerungen: (any Erinnerungsdienst)?
    /// Kontrolle durch Claude (`ClaudeKontrolle`): `nil` im Simulator, im Demo und in Tests ohne eigenen Dienst.
    @ObservationIgnored public var claudeDienst: (any ClaudeDienst)?
    /// Apples Sprachmodell für die Essens-Kette; `nil`, solange es fehlt oder noch lädt. Im Test gespielt (F30).
    @ObservationIgnored public var essensModell: @Sendable () -> (any EssensModell)? = { EssensModellAuswahl.geraet() }
    /// Einträge, bei denen Claude in dieser Sitzung scheiterte.
    @ObservationIgnored var claudeGescheitert: Set<String> = []
    /// Fragt Scotty gerade Claude?
    public internal(set) var claudeArbeitet = false
    /// Trainingsplan (`Trainingsplan/plan.json`), `nil` = keiner.
    public internal(set) var trainingsplan: Trainingsplan?
    /// Claude plant gerade (Plan oder Tagesvorschlag).
    public internal(set) var planArbeitet = false
    /// Warum zuletzt der Grundplan bzw. der Vorschlag nach Regeln gilt.
    public internal(set) var planFehler: String?
    /// Claude als Trainer; gibt es nur in der echten App auf einem echten Gerät (Tests setzen einen eigenen).
    @ObservationIgnored public var claudePlaner: (any ClaudePlanDienst)?
    /// Letzter Fehler bei Claude (für „Daten und KI“), `nil` nach einer erfolgreichen Antwort.
    public internal(set) var claudeLetzterFehler: String?
    /// Frisch ausgewertetes Essensfoto, dessen Menge noch bestätigt werden soll (Mengen-Blatt).
    public var mengeOffen: GeraetAuswertung?
    /// Auswertungen des iPhones je Eintrag, aus `Geraet/eintraege/` (Grundlage für Tagesstand, „vorläufig“ und Prüfen).
    public internal(set) var geraetErgebnisse: [String: GeraetAuswertung] = [:]
    @ObservationIgnored var letzteScottyNotiz: (signatur: String, text: String)?
    /// Abendberichte von heute und gestern, wie sie in der Mitteilung stehen (F32, `abendberichtText`).
    public internal(set) var abendberichte: [String: ErinnerungsZustand.Abendbericht] = [:]
    /// Namen zusammengefasster Mahlzeiten vom Sprachmodell (`Geraet/mahlzeiten.json`).
    public internal(set) var mahlzeitNamen: [String: String] = [:]
    @ObservationIgnored var mahlzeitNamenGeladen = false
    @ObservationIgnored var mahlzeitNamenLaufend: Set<String> = []
    /// Notizen zur ganzen Mahlzeit, am ersten Foto gemerkt (`Geraet/mahlzeit-notizen.json`).
    public internal(set) var mahlzeitNotizen: [String: String] = [:]
    @ObservationIgnored var mahlzeitNotizenGeladen = false
    /// Einträge, die beim nächsten Lauf sicher neu bewertet werden (Mahlzeit-Notiz geändert).
    @ObservationIgnored var neuBewerten: Set<String> = []
    /// Wie oft ein Eintrag in dieser Sitzung wegen geänderter Nachbarfotos neu bewertet wurde (kein Hin und Her).
    @ObservationIgnored var umfeldRunden: [String: Int] = [:]

    /// Ablageordner im eigenen App-Speicher (`<wurzel>/Ablage/Documents`).
    public let ort: Ablageort
    /// `true`, sobald der Start durch ist (Ausstehendes nachgeholt, Stand-Leser läuft).
    public private(set) var bereit = false
    /// Demo-Ziel aus den Startargumenten (`-demo heute` → „heute“), sonst `nil`.
    public let demoZiel: String?
    /// Beim Start lief der zweite Durchgang von „Alle Daten löschen“ (Oberfläche räumt Mitteilungen und Wecker ab).
    public let frischGeloescht: Bool
    /// Nach „Alle Daten löschen“: nichts mehr anstoßen, nichts mehr schreiben.
    public private(set) var angehalten = false

    @ObservationIgnored var startAufgabe: Task<Void, Never>?

    /// - Parameters:
    ///   - wurzel: Ordner für die lokale Kopie (Standard: Application Support/Scotty; im Demo-Modus Application Support/Demo).
    ///   - demoZiel: Demo-Modus (legt Beispieldaten an).
    ///   - einstellungen: für Tests eigene UserDefaults übergeben.
    ///   - gesundheitsQuelle: für Tests eine eigene Quelle (Standard: Apple Health auf dem Gerät, sonst Beispielwerte).
    ///   - erinnerungen: Mitteilungen planen (die App gibt `ErinnerungsPlaner`; ohne plant der Kern nichts).
    public init(wurzel: URL? = nil, demoZiel: String? = DemoModus.ziel(), einstellungen: Einstellungen? = nil,
                gesundheitsQuelle: GesundheitsQuelle? = nil, bandTreiber: BandTreiber? = nil,
                erinnerungen: (any Erinnerungsdienst)? = nil) {
        self.demoZiel = demoZiel
        self.erinnerungen = erinnerungen
        // Zweiter Durchgang von „Alle Daten löschen“, bevor irgendetwas gelesen wird (nur echte App).
        frischGeloescht = wurzel == nil && demoZiel == nil && AlleDatenLoeschen.nachholenFallsNoetig()
        let basis: URL
        if let wurzel {
            basis = wurzel
        } else if demoZiel != nil {
            basis = DemoModus.wurzel
            try? FileManager.default.removeItem(at: basis)
        } else {
            basis = Dateien.appSupport.appendingPathComponent("Scotty", isDirectory: true)
        }
        // Vorbereitete Wiederherstellung aus einem Tresor einspielen, bevor irgendetwas gelesen wird (nur echte App).
        if wurzel == nil, demoZiel == nil {
            TresorWiederherstellung.anwendenFallsBereit(basis: basis, domaene: Self.domaene)
        }
        basisOrdner = basis
        let start = Ablageort(documents: basis.appendingPathComponent("Ablage/Documents", isDirectory: true))
        try? Dateien.ordnerAnlegen(start.eingang)
        try? Dateien.ordnerAnlegen(start.standOrdner)

        let eintraegeOrdner = basis.appendingPathComponent("Eintraege", isDirectory: true)
        statusbilder = StatusbildSpeicher(ordner: basis.appendingPathComponent("Statusbilder", isDirectory: true))
        labor = LaborSpeicher(datei: basis.appendingPathComponent("Labor", isDirectory: true).appendingPathComponent("labor.json"))
        speicher = EintragsSpeicher(ordner: eintraegeOrdner)
        ablage = Ablage(lokalerOrdner: eintraegeOrdner,
                        protokollDatei: basis.appendingPathComponent("ablage-protokoll.json"), ort: start)
        standLeser = StandLeser(ort: start)
        gedaechtnis = GeraeteGedaechtnis(datei: basis.appendingPathComponent("geraete.json"))
        texte = TextGedaechtnis(datei: basis.appendingPathComponent("texte.json"))
        // Mit `-demo-zeit` (Bildschirm-Rundgang) beginnt die Demo ohne Einstellungen vom letzten Lauf: vergleichbare Bilder.
        if demoZiel != nil, einstellungen == nil, DemoModus.festeZeit() {
            UserDefaults(suiteName: DemoModus.suite)?.removePersistentDomain(forName: DemoModus.suite)
        }
        self.einstellungen = einstellungen
            ?? (demoZiel != nil ? Einstellungen(speicher: UserDefaults(suiteName: DemoModus.suite) ?? .standard) : Einstellungen())
        #if targetEnvironment(simulator)
        let funkMoeglich = false
        #else
        let funkMoeglich = true
        #endif
        waage = Waage(ordner: basis.appendingPathComponent("Waage", isDirectory: true),
                      speicher: self.einstellungen.speicher, mitFunk: funkMoeglich && demoZiel == nil && wurzel == nil)
        ortung = StudioOrtung()
        consumerAktiv = demoZiel == nil && wurzel == nil
        #if SCOTTY_APP && canImport(ClaudeForFoundationModels)
        claudeDienst = consumerAktiv && ClaudeDienstApp.moeglich ? ClaudeDienstApp() : nil
        claudePlaner = consumerAktiv && ClaudeDienstApp.moeglich ? ClaudePlanDienstApp() : nil
        #endif
        tresor = wurzel != nil
            ? TresorSpiegel(protokollDatei: basis.appendingPathComponent("tresor-protokoll.json"))
            : TresorSpiegel()
        // Demo: Apple Health gilt als verbunden, außer bei Zielen mit „-ohne-health“.
        if let demoZiel { self.einstellungen.gesundheitGefragt = !demoZiel.hasSuffix("-ohne-health") }
        gesundheit = Gesundheit(quelle: gesundheitsQuelle ?? Gesundheit.standardQuelle(demoZiel: demoZiel),
                                einstellungen: self.einstellungen,
                                workoutsDatei: demoZiel == nil ? basis.appendingPathComponent("health-workouts.json") : nil)
        // Demo: Band gilt als gekoppelt, außer bei Zielen mit „-ohne-band“. Tests ohne eigenen Treiber: Beispielband.
        if let demoZiel {
            self.einstellungen.bandId = demoZiel.hasSuffix("-ohne-band") ? nil : BeispielBand.kennung
            self.einstellungen.bandName = demoZiel.hasSuffix("-ohne-band") ? nil : "Polar Loop DEMO1234"
        }
        band = Band(treiber: bandTreiber ?? (wurzel != nil ? BeispielBand() : Band.standardTreiber(demoZiel: demoZiel)),
                    einstellungen: self.einstellungen)
        training = Trainingssitzung(speicher: speicher, standLeser: standLeser, gedaechtnis: gedaechtnis, texte: texte,
                                    einstellungen: self.einstellungen)
        wecker = WeckerSpeicher(speicher: self.einstellungen.speicher)
        // Echte App: die eine Instanz, die auch die Kurzbefehle nutzen. Demo und Tests: eigene, ohne Datei.
        befinden = demoZiel == nil && wurzel == nil ? Befinden.shared : Befinden(speicher: self.einstellungen.speicher)
        // Vertrag 1.28: Betriebsart beim ersten Start festlegen: „Nur auf diesem iPhone“.
        if demoZiel == nil, wurzel == nil, self.einstellungen.betriebsart == nil {
            self.einstellungen.betriebsart = .allein
        }
        // Startdaten fürs Geräte-Gedächtnis einmal einspielen (nicht im Demo, nicht in Tests mit eigener Wurzel).
        if demoZiel == nil, wurzel == nil, !self.einstellungen.speicher.bool(forKey: "geraeteStartEingespielt") {
            gedaechtnis.startdatenEinspielen(GeraeteGedaechtnis.startdaten())
            self.einstellungen.speicher.set(true, forKey: "geraeteStartEingespielt")
        }
        if demoZiel != nil {
            training.trainingsmodus.aendere { $0 = TrainingsmodusRegel() }
            // Der Demo-Modus behält seinen Beispielplan Mo/Mi/Fr (wie `DemoDaten`); echte Nutzer starten ohne.
            if self.einstellungen.speicher.array(forKey: "trainingstage") == nil { self.einstellungen.trainingstage = [2, 4, 6] }
        }
        ort = start
        fotokette = Fotokette(speicher: speicher, gedaechtnis: gedaechtnis, einstellungen: self.einstellungen,
                              ortung: ortung, training: training, gesundheit: gesundheit, ort: start,
                              aufnahmenOrdner: basis.appendingPathComponent("Aufnahmen", isDirectory: true))
        spiegel = Dateispiegel(aktiv: demoZiel == nil, ort: start, einstellungen: self.einstellungen, waage: waage,
                               labor: labor, statusbilder: statusbilder, wecker: wecker, band: band, befinden: befinden)
        trainingsplan = TrainingsplanSpeicher.laden(start.trainingsplanDatei, alt: TrainingsplanSpeicher.alteDatei(basis))

        // Demo-Ziele mit der Endung „-leer“ zeigen leere Zustände (keine Beispieldaten).
        if let demoZiel, !demoZiel.hasSuffix("-leer") {
            try? DemoDaten.einrichten(speicher: speicher, ort: start)
        }

        speicher.beiAenderung = { [weak self] e in self?.eintragGeaendert(e) }
        spiegel.zieleQuelle = { [weak self] in self?.tagesZiele }
        standLeser.beiNeuemStand = { [weak self] s in
            self?.training.ausAuswertungLernen(s)
        }
    }

    /// Einmal beim Start aufrufen (z. B. in `.task`): holt Ausstehendes nach, startet den Stand-Leser.
    public func hochfahren() async {
        if band.gewichtQuelle == nil {
            band.gewichtQuelle = { [weak self] in self?.gewichtVerlauf.last?.kg }
        }
        if band.eintraegeQuelle == nil {
            band.eintraegeQuelle = { [weak self] in self?.speicher.eintraege.filter { $0.training != nil } ?? [] }
        }
        if band.trainingsQuelle == nil {
            band.trainingsQuelle = { [weak self] in
                // Auch Texte ohne Foto (Laufband, Dehnen), selbst wenn sie noch als „Sonstiges“ abgelegt sind.
                self?.speicher.eintraege.filter {
                    $0.art == .training || ($0.istNurText && $0.art == .sonstiges && BandRechnung.istTrainingsText($0.notiz))
                }.map(\.aufgenommen) ?? []
            }
        }
        if gesundheit.nachNeuenWorkouts == nil {
            // Spur A: Workouts einer Uhr aus Health zählen im Stand – nach neuen gleich neu rechnen.
            gesundheit.nachNeuenWorkouts = { [weak self] in self?.consumerAnstossen() }
        }
        if startAufgabe == nil {
            startAufgabe = Task { await self.nachholen() }
        }
        await startAufgabe?.value
        standLeser.starten()
        bereit = true
        Task {
            await gesundheit.zustandPruefen()
            await gesundheit.aktualisieren(ort: ort)
        }
        Task { await band.starten(ort: ort) }
        waageStarten()
        spiegel.befindenAblegen()
        await fotokette.rohaufnahmenNachholen()
        await consumerHochfahren()
    }

    /// Beim Aktivwerden der App aufrufen: nachholen, Stand neu lesen.
    public func aktivGeworden() async {
        guard !angehalten else { return }
        await startAufgabe?.value
        await nachholen()
        Task { await gesundheit.aktualisieren(ort: ort) }
        band.setzeVordergrund(true, ort: ort)
        spiegel.befindenAblegen()
        await standLeser.neuLaden()
        spiegel.profilAblegen()
        spiegel.weckerNachtragen()
        spiegel.statusbilderSpiegeln()
        spiegel.laborSpiegeln()
        spiegel.waageSpiegeln()
        consumerAnstossen()
    }

    // MARK: Waage

    private func waageStarten() {
        waage.koerperQuelle = { [weak self] in
            guard let p = self?.einstellungen.profil else { return (nil, nil) }
            let cm = p.groesseCm ?? self?.band.koerper?.groesseCm
            let mann: Bool? = switch p.geschlecht { case .maennlich: true; case .weiblich: false; default: nil }
            return (cm, mann)
        }
        waage.beiMessung = { [weak self] _ in self?.spiegel.waageSpiegeln() }
        waage.alterQuelle = { [weak self] in
            guard let jahr = self?.einstellungen.profil.geburtsjahr else { return nil }
            return VertragsZeit.jahr(Zeitgeber.jetzt) - jahr
        }
        waage.starten()
    }

    /// Gewicht je Tag: aus dem Tagesstand, ergänzt und überschrieben von der Waage (erste Messung des Tages).
    public var gewichtVerlauf: [Gewichtsmessung] {
        var jeTag: [String: Gewichtsmessung] = [:]
        for g in standLeser.stand?.gewicht ?? [] where g.kg != nil { jeTag[g.datum] = g }
        for g in waage.tageswerte() { jeTag[g.datum] = g }
        return jeTag.values.sorted { $0.datum < $1.datum }
    }

    // MARK: Profil und Tageswerte

    /// Letztes bekanntes Gewicht: Messung aus der Auswertung, sonst vom Band, sonst die eigene Angabe im Profil.
    public var aktuellesGewicht: Double? { gemessenesGewicht ?? einstellungen.profil.gewichtKg }

    /// Nur echte Messungen (Auswertung oder Band), nicht die eigene Angabe. Solange es eine gibt, zeigt die
    /// Oberfläche das Gewicht nur an, statt es abzufragen.
    public var gemessenesGewicht: Double? {
        let gemessen = waage.letzte?.gewichtKg ?? gewichtVerlauf.last?.kg
        return gemessen ?? band.koerper?.gewichtKg
    }

    /// Verbrauch aus Essen und Gewichtsverlauf – nur, wenn schon genug Wiegetage da sind.
    public var gemessenerVerbrauch: Double? {
        guard let stand = standLeser.stand,
              let v = Analysen.verbrauch(tage: stand.tage, gewicht: gewichtVerlauf, jetzt: Zeitgeber.jetzt, kalender: .current),
              v.wiegetage >= Analysen.verbrauchWiegetage else { return nil }
        return v.kcal
    }

    /// Die Tageswerte, die gerade gelten: aus dem Profil abgeleitet, sonst die aus dem Stand.
    public var tagesZiele: TagesZiele {
        ZielRechnung.wirksam(profil: einstellungen.profil, stand: standLeser.stand?.ziele, gewichtKg: aktuellesGewicht,
                             verbrauchGemessen: gemessenerVerbrauch, trainingstage: einstellungen.trainingstage.count,
                             jahr: VertragsZeit.jahr(Zeitgeber.jetzt))
    }

    /// Profil speichern und ablegen (`Profil/profil.json`).
    public func setzeProfil(_ profil: Profil) {
        einstellungen.profil = profil
        spiegel.profilAblegen()
    }

    /// App geht in den Hintergrund: Live-Puls anhalten (schont den Akku des Bandes).
    public func inaktivGeworden() {
        guard !angehalten else { return }
        band.setzeVordergrund(false, ort: ort)
    }

    /// Vor „Alle Daten löschen“: laufende Arbeit beenden, Band und Waage trennen. Danach stößt der Kern nichts mehr
    /// an; was trotzdem noch geschrieben wird, räumt der zweite Durchgang beim nächsten Start ab.
    public func anhalten() {
        angehalten = true
        startAufgabe?.cancel()
        consumerAufgabe?.cancel()
        fotokette.anhalten()
        standLeser.stoppen()
        band.entkoppeln()
        waage.sucheBeenden()
        waage.vergessen()
    }

    /// „Apple Health verbinden“ (Einstellungen, Hinweis auf „Heute“).
    public func gesundheitVerbinden() async {
        await gesundheit.verbinden(ort: ort)
    }

    // MARK: Abläufe für die Oberfläche

    /// „Nur Text“: Eintrag ohne Foto (Vertrag 1.1). `art == nil` = automatisch (die Zentrale entscheidet).
    @discardableResult
    /// - Parameter id: feste id (Text aus der Sperrbildschirm-Kamera: gleiche id → nie eine Dublette).
    public func neuerText(_ text: String, art: Art?, zeitpunkt: Date = Zeitgeber.jetzt, id: String? = nil) throws -> Eintrag {
        if let id, let vorhanden = speicher.eintrag(id) { return vorhanden }
        return try speicher.anlegenText(text, art: art, aufgenommen: zeitpunkt,
                                        id: id ?? UUID().uuidString.lowercased())
    }

    /// Notiz setzen.
    @discardableResult
    public func setzeNotiz(_ notiz: String, fuer id: String) throws -> Eintrag {
        try speicher.setzeNotiz(notiz, fuer: id)
    }

    /// Art durch den Nutzer ändern (`art_quelle` = `nutzer`). Wird es Training, wird das Merkmal nachträglich berechnet.
    @discardableResult
    public func setzeArt(_ art: Art, fuer id: String) async throws -> Eintrag {
        let e = try speicher.aendere(id) {
            $0.artVermutung = art
            $0.artQuelle = .nutzer
        }
        if art == .training, !e.istNurText, gedaechtnis.merkmal(fuer: id) == nil,
           let daten = try? Data(contentsOf: speicher.fotoURL(fuer: id)),
           let m = await BildAnalyse.merkmal(fuer: daten) {
            gedaechtnis.merke(m, fuer: id, uebung: e.training?.uebung, datum: e.aufgenommen)
        }
        return e
    }

    /// Schneller Wassereintrag aus der offenen Übung (ein Shaker = 0,5 l). Die Übung bleibt offen.
    @discardableResult
    public func wasserEintragen(jetzt: Date = Zeitgeber.jetzt) throws -> Eintrag {
        try neuerText("Wasser 0,5 l", art: .getraenk, zeitpunkt: jetzt)
    }

    /// „Neu aufnehmen“ in der Vorschau: Liegt das Foto noch nicht im Eingang, verschwindet es ganz; sonst
    /// Löschmarke nach Vertrag. Gibt `true` zurück, wenn es ganz entfernt wurde.
    @discardableResult
    public func verwerfen(_ id: String) async throws -> Bool {
        // Gehörte das Foto zur offenen Übung und bleibt sie leer, wird sie geschlossen.
        defer { training.fotoVerworfen(id) }
        if await ablage.verwerfeWennNichtAbgelegt(id: id) {
            speicher.vergiss(id)
            gedaechtnis.entferne(eintragId: id)
            return true
        }
        try loesche(id)
        return false
    }

    /// Foto um 90° im Uhrzeigersinn drehen („Drehen“ in der Vorschau). Revision +1, Ablage schreibt das Foto neu.
    @discardableResult
    public func dreheFoto(_ id: String) async throws -> Eintrag {
        try await speicher.dreheFoto(id)
    }

    /// Eintrag löschen (Löschmarke) und aus dem Geräte-Gedächtnis entfernen.
    @discardableResult
    public func loesche(_ id: String) throws -> Eintrag {
        let e = try speicher.loesche(id)
        gedaechtnis.entferne(eintragId: id)
        return e
    }

    /// Status für die Eintragsliste.
    public func status(fuer eintrag: Eintrag) -> EintragsStatus {
        let s = standLeser.stand?.status(fuer: eintrag, tagVon: { self.tagesZuordnung()($0) }) ?? .wartet
        // Solange der Tagesstand den Eintrag noch nicht führt, das Ergebnis des iPhones zeigen (vorläufig).
        if case .wartet = s, let a = geraetErgebnisse[eintrag.id], a.revision >= eintrag.revision {
            return .vorlaeufig(art: a.art, ergebnis: a.ergebnisText)
        }
        return s
    }

    /// Neuester Eintrag, wenn er höchstens `sekunden` alt ist (für die Leiste „Letztes Foto“).
    public func frischesFoto(innerhalb sekunden: TimeInterval = 3 * 3600, jetzt: Date = Zeitgeber.jetzt) -> Eintrag? {
        // Text-Einträge haben kein Foto und gehören nicht in die Leiste „Letztes Foto“.
        guard let e = speicher.eintraege.first(where: { !$0.istNurText }),
              jetzt.timeIntervalSince(e.aufgenommen) <= sekunden else { return nil }
        return e
    }

    public func fotoURL(fuer id: String) -> URL { speicher.fotoURL(fuer: id) }

    // MARK: Intern

    /// Vertrag 1.28: wirksame Betriebsart.
    public var betriebsart: Betriebsart { einstellungen.betriebsart ?? .allein }

    private func nachholen() async {
        await ablage.nachholen()
    }

    private func eintragGeaendert(_ e: Eintrag) {
        let id = e.id
        Task {
            await startAufgabe?.value
            await ablage.ablegen(id: id)
            consumerAnstossen()
        }
    }
}
