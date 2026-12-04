import Foundation
import Observation

/// Lokale Kopie aller Einträge in der App-Sandbox: `<ordner>/<id>.json` + `<id>.jpg`.
/// Jede Änderung erhöht `revision`, setzt `geaendert`, schreibt die JSON atomar und meldet sich über `beiAenderung`
/// (daran hängt die Ablage, die nach `Eingang/` spiegelt).
@MainActor
@Observable
public final class EintragsSpeicher {
    public enum Fehler: Error, LocalizedError {
        case unbekannt(String)
        case leererText

        public var errorDescription: String? {
            switch self {
            case .unbekannt: "Der Eintrag wurde nicht gefunden."
            case .leererText: "Ein Eintrag ohne Foto braucht einen Text."
            }
        }
    }

    public let ordner: URL

    /// Alle Einträge inkl. gelöschter (Löschmarke), neueste zuerst.
    public private(set) var alle: [Eintrag] = []

    /// Wird nach jeder gespeicherten Änderung aufgerufen (auch nach Anlegen und Löschen).
    @ObservationIgnored public var beiAenderung: (@MainActor (Eintrag) -> Void)?

    /// Uhr (für Tests austauschbar).
    @ObservationIgnored public var uhr: @Sendable () -> Date = { Zeitgeber.jetzt }

    public init(ordner: URL) {
        self.ordner = ordner
        try? Dateien.ordnerAnlegen(ordner)
        neuLaden()
    }

    // MARK: Lesen

    /// Sichtbare Einträge (ohne Löschmarke), neueste zuerst.
    public var eintraege: [Eintrag] { alle.filter { !$0.geloescht } }

    /// Neuester sichtbarer Eintrag.
    public var letzter: Eintrag? { eintraege.first }

    public func eintrag(_ id: String) -> Eintrag? {
        let id = id.lowercased()
        return alle.first { $0.id == id }
    }

    public func fotoURL(fuer id: String) -> URL { ordner.appendingPathComponent("\(id.lowercased()).jpg") }
    public func jsonURL(fuer id: String) -> URL { ordner.appendingPathComponent("\(id.lowercased()).json") }

    /// Sichtbare Einträge eines Tages (Gerätekalender).
    public func eintraege(am tag: Date, kalender: Calendar = .current) -> [Eintrag] {
        eintraege.filter { kalender.isDate($0.aufgenommen, inSameDayAs: tag) }
    }

    /// Liest alle JSON-Dateien neu von der Platte.
    public func neuLaden() {
        let dateien = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONFormat.dekodierer(.vertrag)
        alle = dateien
            .filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(Eintrag.self, from: Data(contentsOf: $0)) }
            .sorted { $0.aufgenommen > $1.aufgenommen }
    }

    // MARK: Anlegen

    /// Legt einen Eintrag aus fertigen JPEG-Daten an (bereits verkleinert).
    @discardableResult
    public func anlegen(jpeg: Data, art: Art, artQuelle: ArtQuelle = .geraet, imStudio: Bool?,
                        aufgenommen: Date? = nil, id: String = UUID().uuidString.lowercased(),
                        gruppe: String? = nil) throws -> Eintrag {
        let zeit = aufgenommen ?? uhr()
        let eintrag = Eintrag(id: id, revision: 1, aufgenommen: zeit, geaendert: zeit, artVermutung: art,
                              artQuelle: artQuelle, imStudio: imStudio, gruppe: gruppe)
        try Dateien.schreibeAtomar(jpeg, nach: fotoURL(fuer: eintrag.id))
        try schreibe(eintrag)
        return eintrag
    }

    /// Legt einen Eintrag aus beliebigen Fotodaten an; verkleinert vorher im Hintergrund (2048 px, JPEG 0,8).
    @discardableResult
    public func anlegen(foto: Data, art: Art, artQuelle: ArtQuelle = .geraet, imStudio: Bool?,
                        aufgenommen: Date? = nil) async throws -> Eintrag {
        let jpeg = try await Bildverkleinerung.jpegImHintergrund(aus: foto)
        return try anlegen(jpeg: jpeg, art: art, artQuelle: artQuelle, imStudio: imStudio, aufgenommen: aufgenommen)
    }

    /// Legt einen Text-Eintrag ohne Foto an (Vertrag 1.1: `foto: null`, nicht leere `notiz`).
    /// - Parameter art: vom Nutzer gewählt (`art_quelle: nutzer`); `nil` = automatisch (`sonstiges`/`geraet`, die
    ///   Zentrale entscheidet aus dem Text).
    /// - Parameter aufgenommen: der Zeitpunkt, den der Nutzer meint (Standard: jetzt).
    @discardableResult
    public func anlegenText(_ text: String, art: Art?, aufgenommen: Date? = nil,
                            id: String = UUID().uuidString.lowercased()) throws -> Eintrag {
        let notiz = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !notiz.isEmpty else { throw Fehler.leererText }
        let jetzt = uhr()
        let eintrag = Eintrag(id: id, revision: 1, aufgenommen: aufgenommen ?? jetzt, geaendert: jetzt,
                              // Ohne Wahl: Texte zu Laufband, Dehnen und Ähnlichem sind Training, auch ohne Foto und Sätze.
                              artVermutung: art ?? (BandRechnung.istTrainingsText(notiz) ? .training : .sonstiges),
                              artQuelle: art == nil ? .geraet : .nutzer,
                              notiz: notiz, imStudio: nil, mitFoto: false)
        try schreibe(eintrag)
        return eintrag
    }

    /// Übernimmt einen fertigen Eintrag unverändert (Revision bleibt). Für Demo-Daten und spätere Übernahmen.
    public func uebernehme(_ eintrag: Eintrag, jpeg: Data) throws {
        try Dateien.schreibeAtomar(jpeg, nach: fotoURL(fuer: eintrag.id))
        try schreibe(eintrag)
    }

    /// Übernimmt einen fertigen Text-Eintrag (ohne Foto) unverändert. Für Demo-Daten.
    public func uebernehmeText(_ eintrag: Eintrag) throws {
        try schreibe(eintrag)
    }

    // MARK: Ändern

    /// Bei Text-Einträgen darf die Notiz nicht leer werden (Vertrag 1.1).
    @discardableResult
    public func setzeNotiz(_ notiz: String, fuer id: String) throws -> Eintrag {
        if eintrag(id)?.istNurText == true, notiz.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw Fehler.leererText
        }
        return try aendere(id) { $0.notiz = notiz }
    }

    /// Der Nutzer setzt die Art: `art_quelle` wird `nutzer`.
    @discardableResult
    public func setzeArt(_ art: Art, fuer id: String) throws -> Eintrag {
        try aendere(id) {
            $0.artVermutung = art
            $0.artQuelle = .nutzer
        }
    }

    /// Setzt bzw. entfernt (`nil`) die Trainingsangaben.
    @discardableResult
    public func setzeTraining(_ training: TrainingsAngabe?, fuer id: String) throws -> Eintrag {
        try aendere(id) { $0.training = training }
    }

    /// Ändert die Erkennung des Geräts nachträglich (z. B. wenn die Erkennung erst nach dem Anlegen fertig ist).
    /// Wirkt nicht, wenn der Nutzer die Art schon selbst gesetzt hat.
    @discardableResult
    public func setzeArtVermutung(_ art: Art, fuer id: String) throws -> Eintrag {
        guard let e = eintrag(id), e.artQuelle == .geraet else {
            guard let e = eintrag(id) else { throw Fehler.unbekannt(id) }
            return e
        }
        return try aendere(id) { $0.artVermutung = art }
    }

    @discardableResult
    public func setzeImStudio(_ imStudio: Bool?, fuer id: String) throws -> Eintrag {
        try aendere(id) { $0.imStudio = imStudio }
    }

    /// Löschen = Löschmarke setzen (`geloescht: true`, Revision +1). Die Zentrale entfernt daraufhin alles zur id.
    @discardableResult
    public func loesche(_ id: String) throws -> Eintrag {
        try aendere(id) { $0.geloescht = true }
    }

    /// Dreht das Foto um 90° im Uhrzeigersinn (× `vierteldrehungen`), schreibt es neu und erhöht die Revision,
    /// damit die Ablage das neue Foto in den Eingang bringt.
    @discardableResult
    public func dreheFoto(_ id: String, vierteldrehungen: Int = 1) async throws -> Eintrag {
        guard let e = eintrag(id), !e.istNurText else { throw Fehler.unbekannt(id) }
        let url = fotoURL(fuer: id)
        let neu = try await Task.detached(priority: .userInitiated) {
            try Bildverkleinerung.drehe(Data(contentsOf: url), vierteldrehungen: vierteldrehungen)
        }.value
        try Dateien.schreibeAtomar(neu, nach: url)
        return try aendere(id, erzwingen: true) { _ in }
    }

    /// Nimmt einen Eintrag nur aus der Liste (die Dateien hat die Ablage schon entfernt). Für „Neu aufnehmen“.
    func vergiss(_ id: String) {
        alle.removeAll { $0.id == id.lowercased() }
    }

    /// Allgemeine Änderung. Ändert sich nichts, bleibt die Revision gleich und es wird nichts geschrieben.
    @discardableResult
    public func aendere(_ id: String, erzwingen: Bool = false, _ aenderung: (inout Eintrag) -> Void) throws -> Eintrag {
        guard var e = eintrag(id) else { throw Fehler.unbekannt(id) }
        let vorher = e
        aenderung(&e)
        e.id = vorher.id
        e.foto = vorher.foto
        e.revision = vorher.revision
        e.geaendert = vorher.geaendert
        guard e != vorher || erzwingen else { return vorher }
        e.revision = vorher.revision + 1
        e.geaendert = max(uhr(), vorher.geaendert)
        try schreibe(e)
        return e
    }

    // MARK: Intern

    private func schreibe(_ eintrag: Eintrag) throws {
        let daten = try JSONFormat.kodierer(.vertrag).encode(eintrag)
        try Dateien.schreibeAtomar(daten, nach: jsonURL(fuer: eintrag.id))
        if let i = alle.firstIndex(where: { $0.id == eintrag.id }) {
            alle[i] = eintrag
        } else {
            alle.append(eintrag)
        }
        alle.sort { $0.aufgenommen > $1.aufgenommen }
        beiAenderung?(eintrag)
    }
}
