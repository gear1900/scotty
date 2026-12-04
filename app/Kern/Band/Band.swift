import Foundation
import Observation

/// Der Polar Loop in der App: Kopplung, Verbindung, Live-Puls und der Abgleich der gespeicherten Tage nach
/// `Gesundheit/band.json` (Vertrag 1.5).
///
/// - Bluetooth wird erst angefasst, wenn der Nutzer „Band suchen“ tippt oder schon ein Band gekoppelt ist.
/// - Der Live-Puls läuft nur, solange die App im Vordergrund ist (schont den Akku des Bandes).
/// - Abgeglichen wird nach dem Verbinden und beim Aktivwerden, höchstens alle 15 Minuten.
@MainActor
@Observable
public final class Band {
    public enum Zustand: Sendable, Equatable {
        case nichtGekoppelt
        case bluetoothAus
        case verbindet
        case verbunden
        /// Gekoppelt, aber gerade nicht in Reichweite (oder am Ladegerät ohne Verbindung).
        case getrennt
    }

    public private(set) var zustand: Zustand = .nichtGekoppelt
    public private(set) var name: String?
    /// Live-Werte der letzten drei Minuten (älteste zuerst).
    public private(set) var verlauf: [PulsProbe] = []
    public private(set) var akku: Int?
    public private(set) var laedt: Bool?
    /// Die letzten 100 Tage vom Band (älteste zuerst).
    public private(set) var tage: [BandTag] = []
    /// Gespeicherter Puls von heute (rund um die Uhr, meist alle 5 Minuten).
    public private(set) var pulsHeute: [BandPulsPunkt] = []
    /// Pulskurven der letzten Nächte, Schlüssel ist das Datum der Nacht (Tag des Aufwachens).
    public private(set) var nachtPuls: [String: [NachtPulsPunkt]] = [:]
    /// Zu welchem Tag `pulsHeute` gehört (`JJJJ-MM-TT`).
    @ObservationIgnored private var pulsDatum: String?
    public private(set) var abgeglichenUm: Date?
    public private(set) var gleichtAb = false
    /// Was beim letzten Abgleich fehlte, z. B. „Schlaf“.
    public private(set) var fehlt: [String] = []
    public private(set) var fehler: String?
    /// Was der letzte Abgleich an Pulsdaten gebracht hat (Klartext, zur Kontrolle).
    public private(set) var gelesen: String?
    /// Klartext, wenn der Nutzer etwas tun muss (Kopplung neu, Band einrichten).
    public private(set) var hinweis: String?
    public private(set) var funde: [BandFund] = []
    public private(set) var sucht = false
    /// `false`: Das Band hat seine Grunddaten noch nicht (Ersteinrichtung fehlt).
    public private(set) var eingerichtet: Bool?
    /// Das Band zeichnet noch Schlaf auf: Die Nacht kommt erst, wenn die Aufzeichnung beendet ist.
    public private(set) var schlafLaeuft = false
    /// Scotty will „Schon wach?“ fragen (Band zeichnet morgens noch Schlaf auf, App ist offen).
    public private(set) var wachFrageOffen = false
    /// „Ich bin wach“ läuft gerade (beenden, warten, abgleichen).
    public private(set) var beendetSchlaf = false
    /// Körperdaten, mit denen das Band rechnet (`nil`: noch nicht gelesen oder nie gesetzt).
    public private(set) var koerper: BandKoerper?
    public private(set) var schreibtKoerper = false
    /// Ergebnis von „Größe aufs Band schreiben“ (F33); die Seite zeigt es, bis sie verlassen oder neu geschrieben wird.
    /// Setzbar für die Demo (`-demo band-fehler`) und die Seite (beim Verlassen weg).
    public internal(set) var koerperMeldung: BandMeldung?
    /// Software auf dem Band.
    public private(set) var firmwareVersion: String?
    /// Antwort auf die letzte Update-Frage (`nil`: noch nicht gefragt).
    public private(set) var firmwareStand: BandFirmwareStand?
    public private(set) var firmwarePrueft = false
    /// Schritt des laufenden oder zuletzt gelaufenen Updates.
    public private(set) var updateSchritt: BandUpdateSchritt?
    public var updateLaeuft: Bool { updateSchritt.map { !$0.beendet } ?? false }
    /// Freier Speicher auf dem Band, 0 … 1.
    public private(set) var speicherFrei: Double?

    @ObservationIgnored private let treiber: BandTreiber
    @ObservationIgnored private let einstellungen: Einstellungen
    @ObservationIgnored public var kalender: Calendar = .current
    @ObservationIgnored private var ort: Ablageort?
    @ObservationIgnored private var lauscher: Task<Void, Never>?
    @ObservationIgnored private var pulsAufgabe: Task<Void, Never>?
    @ObservationIgnored private var suchAufgabe: Task<Void, Never>?
    @ObservationIgnored private var pulsBereit = false
    @ObservationIgnored private var datenBereit = false
    @ObservationIgnored private var imVordergrund = true
    @ObservationIgnored private var wachFrageNichtVor: Date?
    /// Das echte Gewicht (letzte Messung). Weicht es um mindestens 1 kg vom Band ab, schreibt Scotty es aufs Band.
    @ObservationIgnored public var gewichtQuelle: (@MainActor () -> Double?)?
    /// Trainings-Einträge mit Sätzen (für den Verlauf der Runden über Wochen).
    @ObservationIgnored public var eintraegeQuelle: (@MainActor () -> [Eintrag])?
    /// Abgelegte Runden aller Trainings (Pause, Start, Spitze, Wiederholungen) – Grundlage der Pausen-Analyse.
    public private(set) var runden: [RundenWert] = []
    /// Zeitpunkte der eigenen Trainings-Einträge in Scotty: Damit heißt eine Einheit des Bandes „Training“.
    @ObservationIgnored public var trainingsQuelle: (@MainActor () -> [Date])?
    /// Pause zwischen „Schlaf beenden“ und den Leseversuchen (das Band rechnet die Nacht erst danach fertig).
    @ObservationIgnored public var schlafWartezeit: Duration = .seconds(5)

    public init(treiber: BandTreiber, einstellungen: Einstellungen) {
        self.treiber = treiber
        self.einstellungen = einstellungen
        name = einstellungen.bandName
        if einstellungen.bandId != nil { zustand = .getrennt }
        pulsLaden()
        if let d = einstellungen.speicher.data(forKey: Self.rundenSchluessel),
           let r = try? JSONFormat.dekodierer(.knapp).decode([RundenWert].self, from: d) { runden = r }
        let strom = treiber.ereignisse
        lauscher = Task { [weak self] in
            for await e in strom {
                self?.verarbeite(e)
            }
        }
    }

    /// Standardtreiber: echtes Bluetooth auf dem iPhone, Beispielband im Simulator und im Demo.
    public static func standardTreiber(demoZiel: String?) -> BandTreiber {
        if demoZiel != nil { return BeispielBand() }
        #if targetEnvironment(simulator)
        return BeispielBand()
        #else
        return PolarTreiber()
        #endif
    }

    public var gekoppelt: Bool { einstellungen.bandId != nil }

    /// Aktueller Puls, wenn der letzte Wert frisch ist.
    public func puls(jetzt: Date = Zeitgeber.jetzt) -> Int? {
        BandRechnung.aktuell(verlauf, jetzt: jetzt)
    }

    public var heute: BandTag? {
        let d = VertragsZeit.tagText(Zeitgeber.jetzt, zone: kalender.timeZone)
        return tage.first { $0.datum == d }
    }

    /// Schlafschuld der letzten 14 Nächte gegen den eingestellten Bedarf.
    public func schlafschuld(jetzt: Date = Zeitgeber.jetzt) -> BandRechnung.Schlafschuld {
        BandRechnung.schlafschuld(tage: tage, bedarfMin: einstellungen.schlafbedarfMinuten, jetzt: jetzt, kalender: kalender)
    }

    /// Was Scotty aus den Nächten der letzten vier Wochen als Schlafbedarf schätzt (`minuten == nil`: lernt noch).
    public func gelernterBedarf(jetzt: Date = Zeitgeber.jetzt) -> BandRechnung.GelernterBedarf {
        BandRechnung.schlafbedarf(tage: tage, jetzt: jetzt, kalender: kalender)
    }

    /// Übernimmt den gelernten Bedarf, wenn das Lernen an ist und genug Nächte da sind.
    public func bedarfNachfuehren(jetzt: Date = Zeitgeber.jetzt) {
        guard einstellungen.schlafbedarfLernen, let m = gelernterBedarf(jetzt: jetzt).minuten,
              m != einstellungen.schlafbedarfMinuten else { return }
        einstellungen.schlafbedarfMinuten = m
    }

    /// Die jüngste Nacht mit Werten (heute oder, vor dem ersten Abgleich des Tages, gestern).
    public var letzteNacht: BandTag? {
        tage.last { $0.schlafMin != nil || $0.hrvMs != nil }
    }

    // MARK: Start und Vordergrund

    /// Beim App-Start: gespeicherte Tage laden und, falls gekoppelt, verbinden.
    public func starten(ort: Ablageort) async {
        self.ort = ort
        if tage.isEmpty {
            let datei = ort.bandDatei
            let gelesen = await Task.detached(priority: .utility) { () -> BandDatei? in
                guard let d = try? Dateien.koordiniertLesen(datei) else { return nil }
                return try? JSONFormat.dekodierer(.vertrag).decode(BandDatei.self, from: d)
            }.value
            if let gelesen, tage.isEmpty { tage = gelesen.tage }
        }
        if let id = einstellungen.bandId, zustand == .getrennt {
            treiber.verbinde(id)
        }
    }

    /// App kommt in den Vordergrund bzw. geht in den Hintergrund.
    public func setzeVordergrund(_ an: Bool, ort: Ablageort) {
        self.ort = ort
        imVordergrund = an
        guard let id = einstellungen.bandId else { return }
        if an {
            switch zustand {
            case .getrennt: treiber.verbinde(id)
            case .verbunden:
                pulsStarten()
                Task {
                    await abgleichen()
                    await schlafPruefen()
                }
            default: break
            }
        } else {
            pulsAufgabe?.cancel()
            pulsAufgabe = nil
        }
    }

    // MARK: Koppeln

    /// „Band suchen“: fragt beim ersten Mal nach Bluetooth und listet Polar-Geräte in der Nähe.
    public func suchen() {
        guard suchAufgabe == nil else { return }
        funde = []
        fehler = nil
        sucht = true
        let strom = treiber.suche()
        suchAufgabe = Task { [weak self] in
            do {
                for try await f in strom {
                    guard let self else { return }
                    if let i = self.funde.firstIndex(where: { $0.id == f.id }) {
                        self.funde[i] = f
                    } else {
                        self.funde.append(f)
                    }
                    self.funde.sort { $0.rssi > $1.rssi }
                }
            } catch {
                self?.fehler = "Die Suche hat nicht geklappt. Ist Bluetooth an und für Scotty erlaubt?"
            }
            self?.sucht = false
            self?.suchAufgabe = nil
        }
    }

    public func sucheBeenden() {
        suchAufgabe?.cancel()
        suchAufgabe = nil
        sucht = false
    }

    public func koppeln(_ fund: BandFund) {
        sucheBeenden()
        einstellungen.bandId = fund.id
        einstellungen.bandName = fund.name
        name = fund.name
        hinweis = nil
        fehler = nil
        zustand = .verbindet
        treiber.verbinde(fund.id)
    }

    /// Vergisst das Band in Scotty (die Bluetooth-Kopplung des iPhones bleibt bestehen).
    public func entkoppeln() {
        if let id = einstellungen.bandId { treiber.trenne(id) }
        pulsAufgabe?.cancel()
        pulsAufgabe = nil
        einstellungen.bandId = nil
        einstellungen.bandName = nil
        name = nil
        verlauf = []
        akku = nil
        laedt = nil
        hinweis = nil
        fehler = nil
        eingerichtet = nil
        speicherFrei = nil
        schlafLaeuft = false
        koerper = nil
        koerperMeldung = nil
        firmwareVersion = nil
        firmwareStand = nil
        updateSchritt = nil
        pulsBereit = false
        datenBereit = false
        zustand = .nichtGekoppelt
    }

    // MARK: Ereignisse

    func verarbeite(_ e: BandEreignis) {
        let meins = einstellungen.bandId
        switch e {
        case .bluetooth(let an):
            guard let meins else { return }
            if !an {
                zustand = .bluetoothAus
                getrenntAufraeumen()
            } else if zustand == .bluetoothAus {
                zustand = .getrennt
                treiber.verbinde(meins)
            }
        case .verbindet(let id):
            guard id == meins, zustand != .verbunden else { return }
            zustand = .verbindet
        case .verbunden(let id, let n):
            guard id == meins else { return }
            zustand = .verbunden
            hinweis = nil
            // Neue Verbindung (auch nach einem Update): Version neu, über Bluetooth oder nach dem Abgleich aus der Datei.
            firmwareVersion = nil
            if !n.isEmpty {
                name = n
                einstellungen.bandName = n
            }
        case .getrennt(let id, let text):
            guard id == meins else { return }
            zustand = .getrennt
            if let text { hinweis = text }
            getrenntAufraeumen()
        case .pulsBereit(let id):
            guard id == meins else { return }
            pulsBereit = true
            pulsStarten()
        case .datenBereit(let id):
            guard id == meins else { return }
            datenBereit = true
            Task { await abgleichen() }
        case .akku(let p):
            akku = p
        case .laedt(let l):
            laedt = l
        case .firmware(let v):
            firmwareVersion = v
        }
    }

    private func getrenntAufraeumen() {
        pulsBereit = false
        datenBereit = false
        pulsAufgabe?.cancel()
        pulsAufgabe = nil
    }

    // MARK: Live-Puls

    private func pulsStarten() {
        guard imVordergrund, pulsBereit, pulsAufgabe == nil, zustand == .verbunden, !updateLaeuft,
              let id = einstellungen.bandId else { return }
        let strom = treiber.pulsStrom(id)
        pulsAufgabe = Task { [weak self] in
            do {
                for try await p in strom {
                    guard let self, !Task.isCancelled else { return }
                    self.verlauf = BandRechnung.verlauf(self.verlauf, plus: p)
                }
            } catch {}
            guard let self, !Task.isCancelled else { return }
            // Strom zu Ende, obwohl wir noch verbunden sind: nach kurzer Pause neu starten.
            self.pulsAufgabe = nil
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self.pulsStarten() }
        }
    }

    // MARK: Tageskurve merken

    private struct GemerkterPuls: Codable {
        var datum: String
        var punkte: [BandPulsPunkt]
    }

    private static let pulsSchluessel = "bandPulsHeute"
    private static let nachtPulsSchluessel = "bandNachtPuls"

    /// Die Kurve überlebt den Neustart der App; vom Vortag wird sie nicht mehr gezeigt.
    private func pulsLaden(jetzt: Date = Zeitgeber.jetzt) {
        if let d = einstellungen.speicher.data(forKey: Self.nachtPulsSchluessel),
           let n = try? JSONFormat.dekodierer(.knapp).decode([String: [NachtPulsPunkt]].self, from: d) { nachtPuls = n }
        guard let d = einstellungen.speicher.data(forKey: Self.pulsSchluessel),
              let g = try? JSONFormat.dekodierer(.knapp).decode(GemerkterPuls.self, from: d),
              g.datum == VertragsZeit.tagText(jetzt, zone: kalender.timeZone) else { return }
        pulsDatum = g.datum
        pulsHeute = BandRechnung.pulsRaster(g.punkte)
    }

    private func pulsSichern() {
        guard let datum = pulsDatum, let d = try? JSONFormat.kodierer(.knapp).encode(GemerkterPuls(datum: datum, punkte: pulsHeute)) else { return }
        einstellungen.speicher.set(d, forKey: Self.pulsSchluessel)
    }

    // MARK: Abgleich

    /// Liest die gespeicherten Tage vom Band und schreibt `band.json` – höchstens alle 15 Minuten (außer `erzwingen`).
    public func abgleichen(erzwingen: Bool = false, jetzt: Date = Zeitgeber.jetzt) async {
        guard zustand == .verbunden, datenBereit, !gleichtAb, !updateLaeuft, let id = einstellungen.bandId, let ort else { return }
        guard BandRechnung.sollAbgleichen(zuletzt: abgeglichenUm, jetzt: jetzt, erzwingen: erzwingen) else { return }
        gleichtAb = true
        defer { gleichtAb = false }
        let k = kalender
        // Beim ersten Mal zwei Wochen, danach nur die letzten Tage (jeder Tag kostet mehrere Dateien über Funk).
        let zurueck = tage.count < 3 ? 13 : 3
        guard let von = k.date(byAdding: .day, value: -zurueck, to: k.startOfDay(for: jetzt)) else { return }
        do {
            try? await treiber.uhrStellen(id)
            if let fertig = try? await treiber.eingerichtet(id) {
                eingerichtet = fertig
                if !fertig {
                    hinweis = "Das Band ist noch nicht eingerichtet. Ohne Größe, Gewicht und Alter rechnet es weder Schlaf noch Aktivität. Richte es einmal in der Polar-App ein."
                }
            }
            if let laeuft = try? await treiber.schlafLaeuft(id) { setzeSchlafLaeuft(laeuft, jetzt: jetzt) }
            let roh = try await treiber.lese(id, von: von, bis: jetzt, kalender: k)
            var neu = BandRechnung.tage(aus: roh, vorhandene: tage, jetzt: jetzt, kalender: k)
            if let zeiten = trainingsQuelle?() {
                neu = BandRechnung.mitTraining(BandRechnung.teileEinheiten(neu, roh: roh, zeiten: zeiten), zeiten: zeiten)
            }
            // Tageskurve: neue Lesung ergänzt die gemerkte (ein Wert je fünf Minuten), am neuen Tag beginnt sie leer.
            let heuteText = VertragsZeit.tagText(jetzt, zone: k.timeZone)
            pulsHeute = BandRechnung.pulsErgaenzen(pulsDatum == heuteText ? pulsHeute : [], roh.puls[heuteText] ?? [])
            pulsDatum = heuteText
            pulsSichern()
            // Nachtkurven: die Lesung der letzten Tage, für heute die gemerkte (vollständigere) Tageskurve.
            var pulsTage = roh.puls
            pulsTage[heuteText] = pulsHeute
            nachtPuls = BandRechnung.nachtPulsNachfuehren(nachtPuls, tage: neu, puls: pulsTage, kalender: k)
            if let d = try? JSONFormat.kodierer(.knapp).encode(nachtPuls) { einstellungen.speicher.set(d, forKey: Self.nachtPulsSchluessel) }
            if !pulsHeute.isEmpty, let i = neu.firstIndex(where: { $0.datum == heuteText }) {
                let werte = pulsHeute.map(\.puls)
                neu[i].pulsMin = werte.min()
                neu[i].pulsMax = max(werte.max() ?? 0, neu[i].einheiten.compactMap(\.pulsMax).max() ?? 0)
                neu[i].pulsMittel = Int((Double(werte.reduce(0, +)) / Double(werte.count)).rounded())
            }
            tage = neu
            bedarfNachfuehren(jetzt: jetzt)
            fehlt = roh.fehlt
            gelesen = roh.gelesen
            // Zur Kontrolle vom Mac aus lesbar (Einstellungen der App): was die letzte Lesung an Puls brachte.
            einstellungen.speicher.set(roh.gelesen, forKey: "bandGelesen")
            let datei = BandDatei(erzeugt: jetzt, geraet: name, akkuProzent: akku,
                                  schlafbedarfMin: einstellungen.schlafbedarfMinuten, tage: neu)
            let ziel = ort.bandDatei
            try await Task.detached(priority: .utility) {
                let daten = try JSONFormat.kodierer(.vertrag).encode(datei)
                try Dateien.koordiniertSchreiben(daten, nach: ziel)
            }.value
            // Schritte in 5-Minuten-Stücken für Apple Health (`band_schritte.json`, Schlüssel = Beginn in Sekunden).
            let stueckDatei = ziel.deletingLastPathComponent().appendingPathComponent(BandRechnung.schrittDateiName)
            let neueStuecke = BandRechnung.schrittStuecke(roh.schrittAbschnitte, bis: jetzt)
            if !neueStuecke.isEmpty {
                await Task.detached(priority: .utility) {
                    let alt = BandRechnung.schrittStueckeLesen(stueckDatei)
                    let alle = BandRechnung.schrittStueckeMischen(alt, neueStuecke, jetzt: jetzt)
                    if let d = try? JSONFormat.kodierer(.knapp).encode(alle.reduce(into: [String: Int]()) { $0[String($1.key)] = $1.value }) {
                        try? Dateien.koordiniertSchreiben(d, nach: stueckDatei)
                    }
                }.value
            }
            // Sekundenkurven der Einheiten sichern (einmal je Einheit; auf dem Band sind sie nach drei Tagen weg).
            let kurven = roh.einheitSekunden
            let ordner = ziel.deletingLastPathComponent().appendingPathComponent("band_sekunden", isDirectory: true)
            let zone = k.timeZone
            await Task.detached(priority: .utility) {
                try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
                for kurve in kurven {
                    let datei = ordner.appendingPathComponent(kurve.dateiname(zone: zone))
                    guard !FileManager.default.fileExists(atPath: datei.path),
                          let daten = try? JSONFormat.kodierer(.knapp).encode(kurve) else { continue }
                    try? Dateien.koordiniertSchreiben(daten, nach: datei)
                }
            }.value
            abgeglichenUm = jetzt
            fehler = nil
            await rundenNachfuehren()
            speicherFrei = try? await treiber.speicherFrei(id)
            if koerper == nil { koerper = try? await treiber.koerperLesen(id) }
            await koerperNachfuehren(id)
            await versionNachlesen(id)
            // Speicher freigeben: nur nach einem vollständigen Abgleich (alles gelesen und abgelegt). Heute und die
            // zwei Tage davor bleiben auf dem Band.
            if einstellungen.bandAufraeumen, roh.fehlt.isEmpty,
               let grenze = k.date(byAdding: .day, value: -BandRechnung.behalteTage, to: k.startOfDay(for: jetzt)) {
                try? await treiber.loescheTage(id, bis: grenze)
                speicherFrei = try? await treiber.speicherFrei(id)
            }
        } catch {
            fehler = "Abgleich mit dem Band fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    // MARK: Puls je Runde

    /// Puls je Runde eines Trainings-Eintrags aus den gesicherten Sekundenkurven (`Gesundheit/band_sekunden`).
    /// Leer, solange das Band die Einheit noch nicht geliefert hat oder die Sätze keine Uhrzeit tragen.
    public func pulsRunden(_ training: TrainingsAngabe, beginn: Date) async -> [PulsRunde?] {
        let zeiten = BandRechnung.rundenZeiten(training)
        guard let ort, let erste = zeiten.compactMap({ $0 }).min() else { return [] }
        let ordner = ort.bandDatei.deletingLastPathComponent().appendingPathComponent("band_sekunden", isDirectory: true)
        let kurven = await Task.detached(priority: .userInitiated) { () -> [BandSekunden] in
            let dateien = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
            // Nur Einheiten, die höchstens einen Tag vor der ersten Runde begonnen haben (Dateiname = Beginn).
            return dateien.filter { $0.pathExtension == "json" }.compactMap { datei in
                guard let d = try? Dateien.koordiniertLesen(datei),
                      let k = try? JSONFormat.dekodierer(.knapp).decode(BandSekunden.self, from: d),
                      abs(k.von.timeIntervalSince(erste)) < 86_400 else { return nil }
                return k
            }
        }.value
        let runden = BandRechnung.pulsRunden(zeiten: zeiten, kurven: kurven, beginn: beginn)
        return runden.contains { $0 != nil } ? runden : []
    }

    /// Sekundenwerte des Pulses zwischen zwei Zeitpunkten aus den gesicherten Kurven (`nil`: keine Kurve dafür).
    public func pulsVerlauf(von: Date, bis: Date) async -> [Int]? {
        guard let ort, bis > von else { return nil }
        let ordner = ort.bandDatei.deletingLastPathComponent().appendingPathComponent("band_sekunden", isDirectory: true)
        return await Task.detached(priority: .userInitiated) { () -> [Int]? in
            let dateien = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
            for datei in dateien where datei.pathExtension == "json" {
                guard let d = try? Dateien.koordiniertLesen(datei), let k = try? JSONFormat.dekodierer(.knapp).decode(BandSekunden.self, from: d),
                      k.sekundenJeWert > 0 else { continue }
                let ende = k.von.addingTimeInterval(Double(k.werte.count) * k.sekundenJeWert)
                guard k.von < bis, ende > von else { continue }
                let a = max(0, Int(von.timeIntervalSince(k.von) / k.sekundenJeWert))
                let e = min(k.werte.count, Int(bis.timeIntervalSince(k.von) / k.sekundenJeWert))
                guard e - a >= 30 else { continue }
                return Array(k.werte[a..<e])
            }
            return nil
        }.value
    }

    private static let rundenSchluessel = "bandRunden"
    /// Mehr Runden hebt die App nicht auf (rund ein Jahr Training).
    static let rundenHoechstens = 4000

    /// Rechnet für alle Trainings-Einträge mit Uhrzeit je Satz die Runden und legt sie ab (einmal je Eintrag; ändert
    /// sich die Zahl der Runden, neu). Läuft nach jedem Abgleich; schreibt `Gesundheit/band_runden.json`.
    public func rundenNachfuehren() async {
        guard let eintraege = eintraegeQuelle?(), let ort else { return }
        var neu = runden
        var geaendert = false
        for e in eintraege {
            guard let t = e.training, BandRechnung.rundenZeiten(t).contains(where: { $0 != nil }) else { continue }
            let werte = await pulsRunden(t, beginn: e.aufgenommen)
            let gemessen = werte.enumerated().compactMap { i, r -> RundenWert? in
                guard let r else { return nil }
                return RundenWert(eintragId: e.id, datum: VertragsZeit.tagText(e.aufgenommen, zone: kalender.timeZone),
                                  uebung: t.uebung, nummer: i + 1, pauseSek: r.pauseSek, start: r.start, spitze: r.spitze,
                                  wiederholungen: i < t.saetze.count ? t.saetze[i].wiederholungen : nil,
                                  wiederholungenZweite: t.zweite.flatMap { i < $0.saetze.count ? $0.saetze[i].wiederholungen : nil })
            }
            guard !gemessen.isEmpty, gemessen != neu.filter({ $0.eintragId == e.id }) else { continue }
            neu = neu.filter { $0.eintragId != e.id } + gemessen
            geaendert = true
        }
        guard geaendert else { return }
        runden = Array(neu.sorted { ($0.datum, $0.eintragId, $0.nummer) < ($1.datum, $1.eintragId, $1.nummer) }.suffix(Self.rundenHoechstens))
        einstellungen.speicher.set(try? JSONFormat.kodierer(.knapp).encode(runden), forKey: Self.rundenSchluessel)
        let ziel = ort.bandDatei.deletingLastPathComponent().appendingPathComponent("band_runden.json")
        let ablage = runden
        await Task.detached(priority: .utility) {
            guard let daten = try? JSONFormat.kodierer(.knapp).encode(ablage) else { return }
            try? Dateien.koordiniertSchreiben(daten, nach: ziel)
        }.value
    }

    // MARK: Schlaf beenden

    /// Hat das Band für den heutigen Tag schon eine fertige Nacht geliefert?
    public func nachtVonHeute(jetzt: Date = Zeitgeber.jetzt) -> BandTag? {
        let d = VertragsZeit.tagText(jetzt, zone: kalender.timeZone)
        return tage.first { $0.datum == d && $0.schlafMin != nil }
    }

    /// „Ich bin wach“: beendet die Schlafaufzeichnung auf dem Band und holt die Nacht ab. Das Band braucht danach
    /// einen Moment zum Rechnen, deshalb bis zu vier Leseversuche mit Pause.
    public func schlafBeenden() async {
        guard zustand == .verbunden, !beendetSchlaf, let id = einstellungen.bandId else { return }
        beendetSchlaf = true
        wachFrageOffen = false
        defer { beendetSchlaf = false }
        // Das Band nimmt immer nur einen Auftrag an und weist einen zweiten ab, statt ihn einzureihen. Die Frage
        // „Schon wach?“ erscheint aber mitten im Abgleich – deshalb erst warten, bis er durch ist, und einen
        // abgewiesenen Auftrag noch zweimal versuchen.
        var letzter: Error?
        for versuch in 0..<3 {
            if versuch > 0 { try? await Task.sleep(for: schlafWartezeit) }
            for _ in 0..<600 where gleichtAb || schreibtKoerper { try? await Task.sleep(for: .milliseconds(200)) }
            guard zustand == .verbunden else { return }
            do {
                try await treiber.schlafBeenden(id)
                letzter = nil
                break
            } catch {
                letzter = error
            }
        }
        if let letzter {
            fehler = "Schlaf beenden hat nicht geklappt: \(letzter.localizedDescription)"
            return
        }
        schlafLaeuft = false
        for _ in 0..<4 {
            try? await Task.sleep(for: schlafWartezeit)
            guard zustand == .verbunden else { return }
            await abgleichen(erzwingen: true)
            if nachtVonHeute() != nil { return }
        }
        if fehler == nil {
            hinweis = "Das Band hat die Nacht noch nicht fertig gerechnet. Gleiche in ein paar Minuten noch einmal ab."
        }
    }

    // MARK: Software des Bandes

    /// Mindest-Akku für ein Update, wenn das Band nicht am Ladegerät hängt (eigene Vorsicht, keine Polar-Vorgabe).
    public static let updateAkku = 40

    /// Warum ein Update gerade nicht geht, sonst `nil`.
    public var updateSperre: String? {
        if zustand != .verbunden { return "Das Band muss verbunden sein." }
        if laedt != true, let akku, akku < Self.updateAkku {
            return "Akku unter \(Self.updateAkku) %. Lade das Band erst auf."
        }
        return nil
    }

    public func firmwarePruefen() async {
        guard zustand == .verbunden, !firmwarePrueft, !updateLaeuft, let id = einstellungen.bandId else { return }
        firmwarePrueft = true
        firmwareStand = await treiber.firmwarePruefen(id)
        await versionNachlesen(id)
        firmwarePrueft = false
    }

    /// F34: Kam die Version nicht über Bluetooth (Device Information Service), aus der Geräte-Datei des Bands lesen.
    private func versionNachlesen(_ id: String) async {
        guard firmwareVersion == nil, let v = await treiber.firmwareVersion(id) else { return }
        firmwareVersion = v
    }

    /// Spielt das Update ein. Vorher wird abgeglichen, weil das Update alle Tagesdaten auf dem Band löscht;
    /// schlägt der Abgleich fehl, startet das Update nicht.
    public func firmwareAktualisieren() async {
        guard updateSperre == nil, !updateLaeuft, let id = einstellungen.bandId else { return }
        // Läuft gerade ein Abgleich, erst sein Ende abwarten: Sonst würde der erzwungene Abgleich übersprungen und
        // das Update liefe ohne frisch gesicherte Daten.
        for _ in 0..<600 where gleichtAb { try? await Task.sleep(for: .milliseconds(100)) }
        await abgleichen(erzwingen: true)
        guard fehler == nil, zustand == .verbunden else {
            updateSchritt = .fehlgeschlagen("Der Abgleich vor dem Update hat nicht geklappt. Das Band bleibt, wie es ist.")
            return
        }
        updateSchritt = .laedt
        pulsAufgabe?.cancel()
        pulsAufgabe = nil
        for await schritt in treiber.firmwareAktualisieren(id) {
            updateSchritt = schritt
        }
        if updateLaeuft { updateSchritt = .fehlgeschlagen("Das Update ist ohne Ergebnis abgebrochen.") }
        if updateSchritt == .fertig || updateSchritt == .nichtNoetig { firmwareStand = .aktuell }
        // Nach dem Neustart: Uhr stellen, Puls wieder an.
        if zustand == .verbunden, let id = einstellungen.bandId { try? await treiber.uhrStellen(id) }
        pulsStarten()
    }

    // MARK: Körperdaten

    /// Schreibt Größe und Gewicht aufs Band; das Schlafziel ist der Schlafbedarf aus den Einstellungen. Alles andere
    /// (Geburtstag, Pulsgrenzen …) bleibt, wie es auf dem Band steht.
    /// -> `true`, wenn das Band die Werte danach so zurückgibt.
    @discardableResult
    public func koerperSchreiben(groesseCm: Int, gewichtKg: Double) async -> Bool {
        koerperMeldung = nil
        guard zustand == .verbunden, !schreibtKoerper, !gleichtAb, !updateLaeuft, let id = einstellungen.bandId,
              var k = koerper else {
            koerperMeldung = .koerperBesetzt
            return false
        }
        k.groesseCm = groesseCm
        k.gewichtKg = gewichtKg
        k.schlafzielMin = einstellungen.schlafbedarfMinuten
        let ok = await schreibeKoerper(id, k)
        koerperMeldung = .koerper(ok: ok, groesseCm: k.gestutzt.groesseCm)
        return ok
    }

    /// Nach dem Abgleich: echtes Gewicht (ab 1 kg Abweichung) und Schlafziel (= Schlafbedarf) aufs Band nachführen.
    private func koerperNachfuehren(_ id: String) async {
        guard var k = koerper, !schreibtKoerper else { return }
        let echtes = gewichtQuelle?().flatMap { abs($0 - k.gewichtKg) >= 1 ? ($0 * 10).rounded() / 10 : nil }
        guard echtes != nil || k.schlafzielMin != einstellungen.schlafbedarfMinuten else { return }
        if let echtes { k.gewichtKg = echtes }
        k.schlafzielMin = einstellungen.schlafbedarfMinuten
        _ = await schreibeKoerper(id, k)
    }

    private func schreibeKoerper(_ id: String, _ roh: BandKoerper) async -> Bool {
        let k = roh.gestutzt
        schreibtKoerper = true
        defer { schreibtKoerper = false }
        do {
            try await treiber.koerperSchreiben(id, k)
            let gelesen = try await treiber.koerperLesen(id)
            koerper = gelesen ?? k
            return gelesen?.groesseCm == k.groesseCm && gelesen.map { abs($0.gewichtKg - k.gewichtKg) < 0.11 } == true
        } catch {
            fehler = "Körperdaten schreiben hat nicht geklappt: \(error.localizedDescription)"
            return false
        }
    }

    // MARK: „Schon wach?“

    /// Zwischen 4 und 15 Uhr fragt Scotty nach, wenn das Band noch Schlaf aufzeichnet (davor und danach wäre die
    /// Frage Unsinn: nachts im Bett, nachmittags beim Mittagsschlaf).
    private func setzeSchlafLaeuft(_ laeuft: Bool, jetzt: Date) {
        schlafLaeuft = laeuft
        guard laeuft, imVordergrund, !beendetSchlaf else {
            if !laeuft { wachFrageOffen = false }
            return
        }
        let stunde = kalender.component(.hour, from: jetzt)
        if (4..<15).contains(stunde), wachFrageNichtVor.map({ jetzt >= $0 }) ?? true { wachFrageOffen = true }
    }

    /// „Noch nicht“: frühestens in einer halben Stunde wieder fragen.
    public func wachFrageSpaeter(jetzt: Date = Zeitgeber.jetzt) {
        wachFrageOffen = false
        wachFrageNichtVor = jetzt.addingTimeInterval(30 * 60)
    }

    /// Beim Öffnen der App, wenn nicht ohnehin gerade abgeglichen wurde: nur den Schlafzustand fragen.
    public func schlafPruefen(jetzt: Date = Zeitgeber.jetzt) async {
        guard zustand == .verbunden, datenBereit, !gleichtAb, !updateLaeuft, !beendetSchlaf, !schreibtKoerper,
              let id = einstellungen.bandId else { return }
        if let um = abgeglichenUm, jetzt.timeIntervalSince(um) < 10 { return }
        if let laeuft = try? await treiber.schlafLaeuft(id) { setzeSchlafLaeuft(laeuft, jetzt: jetzt) }
    }
}
