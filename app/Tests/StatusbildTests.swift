import Foundation
import Testing
@testable import Scotty

/// Vertrag 1.25: Statusbilder für den Zeitraffer.
@MainActor
@Suite("Statusbilder")
struct StatusbildTests {
    func ordner() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("statusbild-\(UUID().uuidString)", isDirectory: true)
    }

    func zeit(_ tag: Int, _ stunde: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: tag, hour: stunde, minute: 15, second: 2))!
    }

    @Test("Speichern, neu laden, löschen; der Dateiname trägt Datum und Uhrzeit")
    func speichern() throws {
        let o = ordner()
        let s = StatusbildSpeicher(ordner: o)
        #expect(s.bilder.isEmpty)
        let b = try s.speichern(Data([1, 2, 3]), zeit: zeit(24, 7))
        #expect(b.id == "2026-11-24_071502" && b.datum == "2026-11-24")
        _ = try s.speichern(Data([4]), zeit: zeit(23, 7))
        #expect(s.bilder.map(\.datum) == ["2026-11-24", "2026-11-23"])   // neueste zuerst
        // Ein neuer Speicher liest dieselben Dateien.
        #expect(StatusbildSpeicher(ordner: o).bilder.map(\.id) == s.bilder.map(\.id))
        s.loeschen(b)
        #expect(s.bilder.map(\.datum) == ["2026-11-23"])
    }

    @Test("Je Tag zählt für den Zeitraffer nur das letzte Bild, ältestes zuerst")
    func jeTag() throws {
        let s = StatusbildSpeicher(ordner: ordner())
        _ = try s.speichern(Data([1]), zeit: zeit(22, 7))
        _ = try s.speichern(Data([2]), zeit: zeit(23, 7))
        _ = try s.speichern(Data([3]), zeit: zeit(23, 19))
        #expect(s.bilder.count == 3)
        #expect(s.jeTag.map(\.id) == ["2026-11-22_071502", "2026-11-23_191502"])
        #expect(s.heuteAufgenommen(jetzt: zeit(23, 21)))
        #expect(!s.heuteAufgenommen(jetzt: zeit(24, 6)))
    }

    @Test("Speichern läuft über Dateien.schreibeAtomar: genau die Bytes, keine Zwischendatei (B8)")
    func atomar() throws {
        let o = ordner()
        let s = StatusbildSpeicher(ordner: o)
        let b = try s.speichern(Data([7, 8, 9]), zeit: zeit(24, 7))
        #expect(try Data(contentsOf: b.datei) == Data([7, 8, 9]))
        #expect(dateinamen(o) == ["2026-11-24_071502.jpg"])
    }

    @Test("Fremde Dateien im Ordner stören nicht")
    func fremdes() throws {
        let o = ordner()
        try FileManager.default.createDirectory(at: o, withIntermediateDirectories: true)
        try Data([0]).write(to: o.appendingPathComponent("notiz.txt"))
        try Data([0]).write(to: o.appendingPathComponent("irgendwas.jpg"))
        #expect(StatusbildSpeicher(ordner: o).bilder.isEmpty)
    }

    @Test("Abstand zum ersten Bild im Klartext")
    func abstand() {
        #expect(StatusbilderAnsicht.abstand(von: zeit(1, 7), bis: zeit(1, 19)) == "erstes Bild")
        #expect(StatusbilderAnsicht.abstand(von: zeit(1, 7), bis: zeit(2, 7)) == "nach 1 Tag")
        #expect(StatusbilderAnsicht.abstand(von: zeit(1, 7), bis: zeit(10, 7)) == "nach 9 Tagen")
        #expect(StatusbilderAnsicht.abstand(von: zeit(1, 7), bis: zeit(22, 7)) == "nach 3 Wochen")
    }
}
