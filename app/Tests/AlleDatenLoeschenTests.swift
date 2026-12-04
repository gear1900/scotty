import Foundation
import Testing
@testable import Scotty

/// „Alle Daten löschen“: nur mit eigenen Ordnern und Einstellungs-Domänen, nie mit denen der App.
@Suite("Alle Daten löschen")
@MainActor
struct AlleDatenLoeschenTests {
    private struct Probe {
        let wurzel = FileManager.default.temporaryDirectory.appendingPathComponent("loeschen-\(UUID().uuidString)", isDirectory: true)
        let domaene = "scotty.test.loeschen.\(UUID().uuidString)"
        let merker = "scotty.test.merker.\(UUID().uuidString)"
        var appSupport: URL { wurzel.appendingPathComponent("AppSupport", isDirectory: true) }
        var caches: URL { wurzel.appendingPathComponent("Caches", isDirectory: true) }
        var gruppe: URL { wurzel.appendingPathComponent("Gruppe", isDirectory: true) }
        var tresor: URL { wurzel.appendingPathComponent("Tresor", isDirectory: true) }
        var orte: AlleDatenLoeschen.Orte {
            .init(ordner: [appSupport, caches], gruppenOrdner: gruppe, domaenen: [domaene, merker], merkerDomaene: merker)
        }

        func schreibe(_ url: URL, _ text: String = "x") throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }

        func befuellen() throws {
            try schreibe(appSupport.appendingPathComponent("Scotty/Eintraege/a.json"))
            try schreibe(appSupport.appendingPathComponent("Scotty/Ablage/Documents/Stand/stand.json"))
            try schreibe(caches.appendingPathComponent("airpods.log"))
            try schreibe(gruppe.appendingPathComponent("widget-stand.json"))
            try schreibe(gruppe.appendingPathComponent("Library/Caches/x.bin"))
            try schreibe(gruppe.appendingPathComponent("Library/Preferences/gruppe.plist"))
            UserDefaults(suiteName: domaene)?.set("Mia", forKey: "profilName")
        }

        func existiert(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
        func aufraeumen() {
            try? FileManager.default.removeItem(at: wurzel)
            UserDefaults.standard.removePersistentDomain(forName: domaene)
            UserDefaults.standard.removePersistentDomain(forName: merker)
        }
    }

    @Test("Löscht Dateien, Gruppen-Ordner, Einstellungen und Schlüssel; Ordner selbst bleiben")
    func allesWeg() async throws {
        let p = Probe()
        defer { p.aufraeumen() }
        try p.befuellen()
        var systemLief = false
        var schluesselLief = false
        let b = await AlleDatenLoeschen.ausfuehren(orte: p.orte, system: { systemLief = true },
                                                   schluessel: { schluesselLief = true; return true })
        #expect(systemLief)
        #expect(schluesselLief)
        #expect(b.schluesselGeloescht)
        #expect(b.fehler.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: p.appSupport.path).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: p.caches.path).isEmpty)
        #expect(p.existiert(p.appSupport))
        #expect(!p.existiert(p.gruppe.appendingPathComponent("widget-stand.json")))
        #expect(!p.existiert(p.gruppe.appendingPathComponent("Library/Caches")))
        // Einstellungen der Gruppe gehen über die Domäne, nicht übers Dateilöschen.
        #expect(p.existiert(p.gruppe.appendingPathComponent("Library/Preferences/gruppe.plist")))
        #expect(UserDefaults.standard.persistentDomain(forName: p.domaene)?["profilName"] == nil)
        // Merker für den zweiten Durchgang steht.
        #expect(UserDefaults.standard.persistentDomain(forName: p.merker)?[AlleDatenLoeschen.nachholenSchluessel] as? Bool == true)
    }

    @Test("Ohne zweite Wahl bleibt der Tresor-Ordner unberührt")
    func tresorBleibt() async throws {
        let p = Probe()
        defer { p.aufraeumen() }
        try p.schreibe(p.tresor.appendingPathComponent("tresor.json"))
        try p.schreibe(p.tresor.appendingPathComponent("Stand/stand.json.tresor"))
        let b = await AlleDatenLoeschen.ausfuehren(orte: p.orte, schluessel: { true })
        #expect(b.tresorDateien == 0)
        #expect(p.existiert(p.tresor.appendingPathComponent("tresor.json")))
        #expect(p.existiert(p.tresor.appendingPathComponent("Stand/stand.json.tresor")))
    }

    @Test("Tresor-Ordner auf Wunsch: nur Scottys Dateien, fremde bleiben")
    func tresorLeeren() async throws {
        let p = Probe()
        defer { p.aufraeumen() }
        try p.schreibe(p.tresor.appendingPathComponent("tresor.json"))
        try p.schreibe(p.tresor.appendingPathComponent("Stand/stand.json.tresor"))
        try p.schreibe(p.tresor.appendingPathComponent("Gesundheit/band.json.tresor"))
        try p.schreibe(p.tresor.appendingPathComponent("Rueckmeldung/2026-11-26.json.tresor"))
        try p.schreibe(p.tresor.appendingPathComponent("Rueckmeldung/notizen.txt"))
        try p.schreibe(p.tresor.appendingPathComponent("eigenes.pdf"))
        let b = await AlleDatenLoeschen.ausfuehren(orte: p.orte, tresorOrdner: p.tresor, schluessel: { true })
        #expect(b.tresorDateien == 4)
        #expect(!p.existiert(p.tresor.appendingPathComponent("tresor.json")))
        #expect(!p.existiert(p.tresor.appendingPathComponent("Stand")))        // leer geworden, entfernt
        #expect(!p.existiert(p.tresor.appendingPathComponent("Gesundheit")))
        #expect(p.existiert(p.tresor.appendingPathComponent("Rueckmeldung/notizen.txt")))
        #expect(p.existiert(p.tresor.appendingPathComponent("eigenes.pdf")))
        #expect(p.existiert(p.tresor))
    }

    @Test("Zweiter Durchgang beim Start: räumt Nachgeschriebenes ab, läuft nur einmal")
    func nachholen() async throws {
        let p = Probe()
        defer { p.aufraeumen() }
        #expect(!AlleDatenLoeschen.nachholenFallsNoetig(orte: p.orte, schluessel: { true }))
        _ = await AlleDatenLoeschen.ausfuehren(orte: p.orte, schluessel: { true })
        // Die alte Sitzung schreibt nach dem Löschen noch etwas.
        try p.schreibe(p.appSupport.appendingPathComponent("Scotty/Gesundheit/band.json"))
        UserDefaults(suiteName: p.domaene)?.set("01:00", forKey: "trainingsbeginn")
        var schluessel = 0
        #expect(AlleDatenLoeschen.nachholenFallsNoetig(orte: p.orte, schluessel: { schluessel += 1; return true }))
        #expect(schluessel == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: p.appSupport.path).isEmpty)
        #expect(UserDefaults.standard.persistentDomain(forName: p.domaene)?["trainingsbeginn"] == nil)
        #expect(!AlleDatenLoeschen.nachholenFallsNoetig(orte: p.orte, schluessel: { true }))
    }

    @Test("Schlüsselbund verweigert: Fehler wird gemeldet, Dateien sind trotzdem weg")
    func schluesselFehler() async throws {
        let p = Probe()
        defer { p.aufraeumen() }
        try p.befuellen()
        let b = await AlleDatenLoeschen.ausfuehren(orte: p.orte, schluessel: { false })
        #expect(!b.schluesselGeloescht)
        #expect(b.fehler.contains { $0.contains("Schlüssel") })
        #expect(try FileManager.default.contentsOfDirectory(atPath: p.appSupport.path).isEmpty)
    }

    @Test("Die App-Orte decken Application Support, Caches, Documents, tmp und alle drei Domänen ab")
    func appOrte() {
        let o = AlleDatenLoeschen.Orte.app(bundleId: "de.jopfattheicher.scotty")
        let namen = o.ordner.map(\.lastPathComponent)
        #expect(namen.contains("Application Support"))
        #expect(namen.contains("Caches"))
        #expect(namen.contains("Documents"))
        #expect(o.ordner.contains { $0.standardizedFileURL == FileManager.default.temporaryDirectory.standardizedFileURL })
        #expect(Set(o.domaenen) == ["de.jopfattheicher.scotty", "group.de.jopfattheicher.scotty", "scotty.demo"])
        #expect(o.merkerDomaene == "de.jopfattheicher.scotty")
    }
}
