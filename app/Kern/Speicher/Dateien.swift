import Foundation

/// Datei-Hilfen: atomar schreiben, koordiniert (NSFileCoordinator) lesen/schreiben/löschen.
/// Koordination ist für Ordner in iCloud Drive (Tresor) nötig, schadet in normalen Ordnern nicht.
enum Dateien {
    static func ordnerAnlegen(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    /// Schreibt atomar (temporäre Datei + Umbenennen) und legt den Ordner bei Bedarf an.
    static func schreibeAtomar(_ daten: Data, nach url: URL) throws {
        try ordnerAnlegen(url.deletingLastPathComponent())
        try daten.write(to: url, options: [.atomic])
    }

    /// Hängt `daten` hinten an (Protokolle mit einer Zeile je Wert). Fehlt die Datei, wird sie atomar angelegt.
    static func anhaengen(_ daten: Data, an url: URL) throws {
        guard let h = try? FileHandle(forWritingTo: url) else { return try schreibeAtomar(daten, nach: url) }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        try h.write(contentsOf: daten)
    }

    static func koordiniertSchreiben(_ daten: Data, nach url: URL) throws {
        try ordnerAnlegen(url.deletingLastPathComponent())
        var koordFehler: NSError?
        var schreibFehler: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: [.forReplacing], error: &koordFehler) { ziel in
            do { try daten.write(to: ziel, options: [.atomic]) } catch { schreibFehler = error }
        }
        if let f = koordFehler { throw f }
        if let f = schreibFehler { throw f }
    }

    static func koordiniertLesen(_ url: URL) throws -> Data {
        var koordFehler: NSError?
        var ergebnis: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &koordFehler) { quelle in
            ergebnis = Result { try Data(contentsOf: quelle) }
        }
        if let f = koordFehler { throw f }
        return try ergebnis.get()
    }

    static func koordiniertLoeschen(_ url: URL) throws {
        var koordFehler: NSError?
        var loeschFehler: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: [.forDeleting], error: &koordFehler) { ziel in
            do {
                if FileManager.default.fileExists(atPath: ziel.path) { try FileManager.default.removeItem(at: ziel) }
            } catch { loeschFehler = error }
        }
        if let f = koordFehler { throw f }
        if let f = loeschFehler { throw f }
    }

    static func existiert(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    static func aenderungsdatum(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// Standardorte in der App-Sandbox.
    static var appSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
}
