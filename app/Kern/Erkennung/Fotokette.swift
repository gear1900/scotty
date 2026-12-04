import Foundation
import Observation

/// Die Foto-Kette: Ein neues Foto wird erst roh gesichert (überlebt ein sofortiges Beenden der App), dann verkleinert,
/// von Vision eingeordnet (Art, Merkmal), mit Studio-Ort und Trainingstagen abgewogen, als Trainingsgerät erkannt oder
/// der offenen Übung zugeordnet (`Trainingssitzung`) und als Eintrag angelegt. Im Hintergrund schärft das Gerätemodell
/// die Art nach. Die Oberfläche erreicht sie über `kern.fotokette`.
@MainActor
@Observable
public final class Fotokette {
    let speicher: EintragsSpeicher
    let gedaechtnis: GeraeteGedaechtnis
    let einstellungen: Einstellungen
    let ortung: StudioOrtung
    let training: Trainingssitzung
    let gesundheit: Gesundheit
    let ort: Ablageort
    /// Ordner für Rohaufnahmen, die noch nicht als Eintrag gespeichert sind (Schutz gegen Datenverlust).
    let aufnahmenOrdner: URL
    /// „Rest fotografieren“: Das nächste Foto (bis `bis`) ist der Rest der Mahlzeit, deren erstes Foto `zu` ist.
    public internal(set) var restVorgemerkt: (zu: String, bis: Date)?
    @ObservationIgnored private var vorgewaermtImStudio: (wert: Bool?, zeit: Date)?
    @ObservationIgnored private var vorwaermAufgabe: Task<Void, Never>?
    /// Rohaufnahmen, die gerade verarbeitet werden (werden beim Nachholen übersprungen).
    @ObservationIgnored private var inArbeit: Set<String> = []

    init(speicher: EintragsSpeicher, gedaechtnis: GeraeteGedaechtnis, einstellungen: Einstellungen, ortung: StudioOrtung,
         training: Trainingssitzung, gesundheit: Gesundheit, ort: Ablageort, aufnahmenOrdner: URL) {
        self.speicher = speicher
        self.gedaechtnis = gedaechtnis
        self.einstellungen = einstellungen
        self.ortung = ortung
        self.training = training
        self.gesundheit = gesundheit
        self.ort = ort
        self.aufnahmenOrdner = aufnahmenOrdner
    }

    /// Vor „Alle Daten löschen“: das Vorwärmen des Standorts beenden.
    func anhalten() {
        vorwaermAufgabe?.cancel()
    }

    /// Schnellkamera geöffnet: Standort schon einmal bestimmen, damit `neuesFoto` nicht warten muss.
    public func aufnahmeVorbereiten() {
        guard einstellungen.studio != nil, ortung.berechtigung == .erlaubt, vorwaermAufgabe == nil else { return }
        vorwaermAufgabe = Task {
            let wert = await ortung.imStudio(einstellungen: einstellungen, zeitlimit: 6)
            vorgewaermtImStudio = (wert, Zeitgeber.jetzt)
            vorwaermAufgabe = nil
        }
    }

    /// Neues Foto: erst die Rohdaten sichern (überlebt ein sofortiges Beenden der App), dann verkleinern,
    /// Art erkennen (Vision + Uhrzeit + Studio + Trainingstage), Eintrag anlegen, bei Training den Merkmalsvektor
    /// fürs Geräte-Gedächtnis merken und die Rohdaten wieder entfernen. Dauert typischerweise unter 1 s
    /// (höchstens ~1,5 s, wenn der Standort noch nicht vorgewärmt ist).
    /// - Parameter artErsatz: gilt, wenn die Bilderkennung gar nichts liefert (z. B. Beispielfoto im Simulator).
    @discardableResult
    /// - Parameter id: feste Eintrags-id (Sperrbildschirm-Fotos: gleiche id → nie eine Dublette).
    /// - Parameter standortMessen: `false`, wenn das Foto nicht jetzt aufgenommen wurde (`im_studio` bleibt `null`).
    public func neuesFoto(_ daten: Data, zeitpunkt: Date = Zeitgeber.jetzt, artErsatz: Art? = nil, id: String? = nil,
                          standortMessen: Bool = true) async throws -> Eintrag {
        let roh = Rohaufnahme(id: id ?? UUID().uuidString.lowercased(), zeitpunkt: zeitpunkt, artErsatz: artErsatz)
        if let vorhanden = speicher.eintrag(roh.id) { return vorhanden }
        let datei = aufnahmenOrdner.appendingPathComponent(roh.dateiname)
        inArbeit.insert(roh.dateiname)
        defer { inArbeit.remove(roh.dateiname) }
        // Sichern läuft parallel zur Verkleinerung; erst danach gilt das Foto als „aufgenommen“.
        async let gesichert: Bool = Task.detached(priority: .userInitiated) {
            (try? Dateien.schreibeAtomar(daten, nach: datei)) != nil
        }.value
        do {
            var e = try await verarbeite(daten, roh: roh, standortMessen: standortMessen)
            if let rest = restVorgemerkt, zeitpunkt <= rest.bis {
                restVorgemerkt = nil
                if let r = try? speicher.aendere(e.id, { $0.restZu = rest.zu; $0.artVermutung = .essen; $0.artQuelle = .nutzer }) {
                    e = r
                }
            }
            _ = await gesichert
            try? FileManager.default.removeItem(at: datei)
            // Vertrag 1.1: nach jedem Foto (höchstens alle 15 min) gesundheit.json auffrischen.
            Task { await gesundheit.aktualisieren(ort: ort) }
            return e
        } catch {
            _ = await gesichert
            // Ein unlesbares Foto gelingt nie – weg damit. Andere Fehler (z. B. Speicher voll): Rohdaten bleiben
            // liegen und werden beim nächsten Start nachgeholt.
            if error is Bildverkleinerung.Fehler { try? FileManager.default.removeItem(at: datei) }
            throw error
        }
    }

    /// Rohaufnahmen, die beim letzten Lauf nicht mehr als Eintrag gespeichert wurden (App beendet, Absturz),
    /// jetzt nachholen. Gibt die Zahl der geretteten Fotos zurück.
    @discardableResult
    public func rohaufnahmenNachholen() async -> Int {
        let dateien = (try? FileManager.default.contentsOfDirectory(at: aufnahmenOrdner, includingPropertiesForKeys: nil)) ?? []
        var gerettet = 0
        for datei in dateien.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = datei.lastPathComponent
            guard !inArbeit.contains(name), let roh = Rohaufnahme(dateiname: name) else { continue }
            inArbeit.insert(name)
            defer { inArbeit.remove(name) }
            if speicher.eintrag(roh.id) == nil {
                let daten = try? await Task.detached(priority: .utility) { try Data(contentsOf: datei) }.value
                do {
                    guard let daten else { throw Bildverkleinerung.Fehler.unlesbar }
                    // Der Ort von jetzt sagt nichts über die Aufnahme: im_studio bleibt unbekannt.
                    try await verarbeite(daten, roh: roh, standortMessen: false)
                    gerettet += 1
                } catch is Bildverkleinerung.Fehler {
                    // Unlesbar: nicht endlos wiederholen (Datei wird unten entfernt).
                } catch {
                    continue // z. B. Speicher voll: beim nächsten Start erneut
                }
            }
            try? FileManager.default.removeItem(at: datei)
        }
        return gerettet
    }

    @discardableResult
    private func verarbeite(_ daten: Data, roh: Rohaufnahme, standortMessen: Bool = true) async throws -> Eintrag {
        let jpeg = try await Bildverkleinerung.jpegImHintergrund(aus: daten)
        async let analyse = BildAnalyse.analysiere(jpeg)
        let imStudio = standortMessen ? await studioFuerAufnahme() : nil
        let (etiketten, merkmal) = await analyse
        let kontext = AufnahmeKontext(zeitpunkt: roh.zeitpunkt, imStudio: imStudio, trainingstage: einstellungen.trainingstage)
        let ergebnis = ArtEntscheidung.entscheide(etiketten: etiketten, kontext: kontext)
        var art = ergebnis.art
        if etiketten.isEmpty, let artErsatz = roh.artErsatz { art = artErsatz }
        if let vorhanden = speicher.eintrag(roh.id) { return vorhanden }
        // Je Foto entscheiden (kein Trainingsmodus): Trainingsgerät? Vision, Ähnlichkeit mit gemerkten Gerätefotos
        // bzw. „kein Gerät“-Fotos; Studio und Trainingszeit nur für Zweifelsfälle.
        let abstand = merkmal.map { gedaechtnis.abstaende(von: $0) }
        let hinweis = imStudio == true || kontext.istTrainingstag
        let geraet = standortMessen && Geraeteerkennung.istGeraet(
            visionArt: art, trainingPunkte: ergebnis.punkte[.training] ?? 0,
            abstandGeraet: abstand?.geraet, abstandKeinGeraet: abstand?.keinGeraet, hinweis: hinweis)
        let klarAndere = Self.klarKeinTraining(art: art, ergebnis: ergebnis, ohneVision: etiketten.isEmpty)
        var gruppe: String?
        var neueUebung = false
        let jetzt = roh.zeitpunkt
        let offen = training.offeneUebung(jetzt: jetzt)
        // Gehört das Foto zur offenen Übung? Über „Kamera“ aus den Sätzen (Stapel, Hantel-Beschriftung) bzw. noch ohne
        // bestätigten Satz kurz nach dem letzten Foto – außer es ist klar etwas anderes (Glas, Essen, Waage).
        // Supersatz getippt: Dieses Foto zeigt die zweite Übung, egal was die Erkennung meint.
        let zweiteArt = standortMessen ? offen?.wartetAufZweitesFoto(jetzt: jetzt) : nil
        let zurUebung = zweiteArt == nil && standortMessen && !klarAndere && offen.map { o in
            (o.fortsetzenBis.map { jetzt <= $0 } ?? false)
                || (o.bestaetigteSaetze.isEmpty && jetzt.timeIntervalSince(o.geaendert) <= OffeneUebung.fortsetzenFenster)
        } == true
        if zweiteArt != nil {
            if art != .training { training.ersetzteArt[roh.id] = art }
            art = .training
            gruppe = training.trainingsmodus.regelAendern { r -> String in
                r.offen?.fortsetzenBis = nil
                r.offen?.wartetAufZweite = nil
                return r.gruppeFuerFoto()
            }
        } else if zurUebung {
            if art != .training { training.ersetzteArt[roh.id] = art }
            art = .training
            gruppe = training.trainingsmodus.regelAendern { r -> String in
                r.offen?.fortsetzenBis = nil
                return r.gruppeFuerFoto()
            }
        } else if geraet {
            // Gerätefoto ohne offene Übung (bzw. nächstes Gerät): neue Übung.
            art = .training
            gruppe = training.trainingsmodus.regelAendern { r -> String in
                r.fertig()
                return r.gruppeFuerFoto()
            }
            neueUebung = true
        } else if art == .training {
            // Weder Gerät noch Übung: nicht automatisch Training (z. B. Studio allein).
            art = .sonstiges
        }
        let eintrag = try speicher.anlegen(jpeg: jpeg, art: art, imStudio: imStudio, aufgenommen: roh.zeitpunkt,
                                           id: roh.id, gruppe: gruppe)
        if art == .training, let merkmal {
            gedaechtnis.merke(merkmal, fuer: eintrag.id, datum: roh.zeitpunkt,
                              geraetetyp: Geraetetyp.aus([etiketten]))
        }
        if neueUebung { training.starteUebung(fuer: eintrag.id, jetzt: roh.zeitpunkt, klarTraining: true) }
        if let zweiteArt { training.zweiteAusFoto(eintrag.id, art: zweiteArt, jetzt: roh.zeitpunkt) }
        if art == .training { training.textLesen(jpeg, fuer: eintrag.id) } else if gruppe == nil { artMitModell(jpeg, fuer: eintrag.id) }
        return eintrag
    }

    // MARK: Foto-Art mit dem Sprachmodell nachschärfen

    /// Das Foto ist mit der Vision-Art schon angelegt (kein Warten an der Kamera). Das Gerätemodell prüft im
    /// Hintergrund nach (Probe 25.11.: 97 statt 74 % richtig) und korrigiert die Art, siehe `artVomModell`.
    func artMitModell(_ jpeg: Data, fuer id: String) {
        Task {
            let text = await BildAnalyse.text(fuer: jpeg)
            guard let neu = await ModellArt.art(fuer: jpeg, text: text) else { return }
            artVomModell(neu, fuer: id)
        }
    }

    /// Art vom Modell übernehmen, aber nur, wenn niemand sonst entschieden hat: Der Nutzer hat die Art nicht selbst gesetzt,
    /// das Foto gehört zu keiner Übung, und weder alte noch neue Art ist Training (Training entsteht nur über
    /// Geräteerkennung, offene Übung oder eigener Tipp, nie nachträglich still im Hintergrund).
    /// Gibt zurück, ob sich die Art geändert hat.
    @discardableResult
    public func artVomModell(_ neu: Art, fuer id: String) -> Bool {
        guard let e = speicher.eintrag(id), !e.geloescht, e.artQuelle == .geraet, e.gruppe == nil,
              e.artVermutung != .training, neu != .training, e.artVermutung != neu else { return false }
        return (try? speicher.setzeArtVermutung(neu, fuer: id)) != nil
    }

    // MARK: Gerät oder nicht (je Foto)

    /// Ist das Foto deutlich etwas anderes als Training? (Vision-Punkte; im Simulator die gewählte Beispiel-Art.)
    static func klarKeinTraining(art: Art, ergebnis: ArtErgebnis, ohneVision: Bool) -> Bool {
        let andere: Set<Art> = [.essen, .getraenk, .waage, .supplement]
        guard andere.contains(art) else { return false }
        if ohneVision { return true }
        return (ergebnis.punkte[art] ?? 0) >= 0.3 && (ergebnis.punkte[art] ?? 0) > (ergebnis.punkte[.training] ?? 0)
    }

    private func studioFuerAufnahme() async -> Bool? {
        if let v = vorgewaermtImStudio, Zeitgeber.jetzt.timeIntervalSince(v.zeit) < 120 { return v.wert }
        guard einstellungen.studio != nil, ortung.berechtigung == .erlaubt else { return nil }
        let wert = await ortung.imStudio(einstellungen: einstellungen, zeitlimit: 1.5)
        vorgewaermtImStudio = (wert, Zeitgeber.jetzt)
        return wert
    }
}

/// Rohaufnahme auf der Platte: `<millisekunden>_<art|->_<id>.roh`. Der Name trägt alles, was zum
/// Nachholen nötig ist (Aufnahmezeit, Ersatz-Art, künftige Eintrags-id).
struct Rohaufnahme: Equatable {
    var id: String
    var zeitpunkt: Date
    var artErsatz: Art?

    init(id: String, zeitpunkt: Date, artErsatz: Art?) {
        self.id = id.lowercased()
        self.zeitpunkt = zeitpunkt
        self.artErsatz = artErsatz
    }

    init?(dateiname: String) {
        guard dateiname.hasSuffix(".roh") else { return nil }
        let teile = dateiname.dropLast(4).split(separator: "_", maxSplits: 2).map(String.init)
        guard teile.count == 3, let ms = Int64(teile[0]), UUID(uuidString: teile[2]) != nil else { return nil }
        id = teile[2].lowercased()
        zeitpunkt = Date(timeIntervalSince1970: Double(ms) / 1000)
        artErsatz = teile[1] == "-" ? nil : Art(rawValue: teile[1])
    }

    var dateiname: String {
        "\(Int64((zeitpunkt.timeIntervalSince1970 * 1000).rounded()))_\(artErsatz?.rawValue ?? "-")_\(id).roh"
    }
}
