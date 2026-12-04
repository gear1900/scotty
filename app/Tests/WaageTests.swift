import Foundation
import Testing
@testable import Scotty

/// Vertrag 1.27: Waage direkt per Bluetooth. Die Bytes der ersten Tests stammen aus dem echten R-MSC01-Mitschnitt
/// (GitHub-Issue ronnnnnnnnnnnnn/renpho_fitness_scale_ble#23).
@Suite("Waage")
struct WaageTests {
    @Test("Live-Gewicht aus dem echten Mitschnitt: 77,23 kg")
    func liveGewicht() {
        var z = WaagenProtokoll.Zusammensetzer()
        let r = z.hinzu([0x00, 0x00, 0x07, 0x00, 0xA2, 0x03, 0x25, 0x89, 0x2D, 0xAE, 0x00, 0x0E])
        #expect(r.count == 1)
        #expect(WaagenProtokoll.deute(r[0]) == .live(kg: 77.23))
    }

    @Test("Falsche Prüfsumme wird verworfen")
    func pruefsumme() {
        var z = WaagenProtokoll.Zusammensetzer()
        #expect(z.hinzu([0x00, 0x00, 0x07, 0x00, 0xA2, 0x03, 0x25, 0x89, 0x2D, 0xAE, 0x00, 0x0F]).isEmpty)
    }

    @Test("Ergebnis über mehrere Pakete: Zeit, Gewicht, Widerstände, Quittung")
    func ergebnisInTeilen() {
        // Anfang wie im Mitschnitt (Zeit 0x6AE1D449, 77,23 kg), Widerstände nach der Lage der verwandten Waage.
        var p = [UInt8](repeating: 0, count: 37)
        p[0...7] = [0x6A, 0xE1, 0xD4, 0x49, 0x25, 0x89, 0x2D, 0xAE]
        let r20: [UInt16] = [3200, 3150, 2600, 2650], r100: [UInt16] = [2900, 2850, 2350, 2400]
        for (i, w) in r20.enumerated() { p[11 + 2 * i] = UInt8(w & 0xFF); p[12 + 2 * i] = UInt8(w >> 8) }
        for (i, w) in r100.enumerated() { p[21 + 2 * i] = UInt8(w & 0xFF); p[22 + 2 * i] = UInt8(w >> 8) }
        let ganz = WaagenProtokoll.rahmen(seq: 5, typ: 0xA7, p)
        #expect(Array(ganz.prefix(5)) == [0x05, 0x00, 0x26, 0x00, 0xA7])

        var z = WaagenProtokoll.Zusammensetzer()
        #expect(z.hinzu(Array(ganz[0..<20])).isEmpty)
        #expect(z.hinzu(Array(ganz[20..<40])).isEmpty)
        let r = z.hinzu(Array(ganz[40...]))
        #expect(r.count == 1 && r[0].seq == 5)
        guard case .ergebnis(let e) = WaagenProtokoll.deute(r[0]) else { Issue.record("kein Ergebnis"); return }
        #expect(e.zeit == Date(timeIntervalSince1970: 0x6AE1D449))
        #expect(e.gewichtKg == 77.23)
        #expect(e.impedanz20 == [0, 320, 315, 265, 260])
        #expect(e.impedanz100 == [0, 290, 285, 240, 235])
        #expect(e.koerperfettWaage == nil)

        let q = WaagenProtokoll.quittung(fuer: 5)
        #expect(q == [0x00, 0x00, 0x03, 0x00, 0xB0, 0x05, 0x00, UInt8((0xB0 + 5) & 0x1F)])
    }

    @Test("Wiederholte Ergebnisse zählen einmal, je Tag gilt die erste Messung")
    @MainActor
    func aufnehmen() throws {
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let speicher = try #require(UserDefaults(suiteName: "waage-test-\(UUID().uuidString)"))
        let w = Waage(ordner: ordner, speicher: speicher, mitFunk: false)
        w.koerperQuelle = { (182, true) }
        let morgen = Date(timeIntervalSince1970: 1_795_000_000)
        w.aufnehmen(WaagenErgebnis(zeit: morgen, gewichtKg: 80.2))
        w.aufnehmen(WaagenErgebnis(zeit: morgen.addingTimeInterval(2), gewichtKg: 80.2))
        // Widerstände ~16 s später ergänzen dieselbe Messung.
        let e = WaagenErgebnis(zeit: morgen.addingTimeInterval(16), gewichtKg: 80.2, impedanz20: [25, 320, 315, 265, 260],
                               impedanz100: [21, 290, 285, 240, 235], koerperfettWaage: 18.5)
        w.aufnehmen(e)
        w.aufnehmen(e)
        w.aufnehmen(WaagenErgebnis(zeit: morgen.addingTimeInterval(3600), gewichtKg: 81.0))
        #expect(w.messungen.count == 2)
        // Fett kommt nur von der Waage; die Magermasse ist Gewicht ohne diesen Anteil (80,2 kg × 81,5 %).
        #expect(w.messungen[0].impedanz20 != nil && w.messungen[0].koerperfett == 18.5 && w.messungen[0].magermasseKg == 65.4)
        #expect(w.messungen[1].koerperfett == nil && w.messungen[1].magermasseKg == nil)
        #expect(w.tageswerte().count == 1 && w.tageswerte()[0].kg == 80.2)

        // Draufsteigen zählt nur nach einer Pause von mehr als 20 s (für das Statusbild).
        w.meldung(.live(kg: 70), jetzt: morgen)
        w.meldung(.live(kg: 76), jetzt: morgen.addingTimeInterval(1))
        #expect(w.draufgestiegen == 1)
        w.meldung(.live(kg: 76), jetzt: morgen.addingTimeInterval(60))
        #expect(w.draufgestiegen == 2)

        // Je Tag gilt die volle Messung, auch wenn vorher nur gewogen wurde.
        w.aufnehmen(WaagenErgebnis(zeit: morgen.addingTimeInterval(-3600), gewichtKg: 79.0))
        #expect(w.tageswerte().count == 1 && w.tageswerte()[0].kg == 80.2)

        // Neu laden: liegt als messungen.json im Ordner.
        let neu = Waage(ordner: ordner, speicher: speicher, mitFunk: false)
        #expect(neu.messungen.count == 3)

        // Atomar geschrieben (keine Zwischendatei), Form `.datei`: lesbar, sortiert, ISO 8601 (B8).
        #expect(dateinamen(ordner) == ["messungen.json"])
        let datei = try Data(contentsOf: w.messungenDatei)
        #expect(inForm(datei, .datei, als: [WaagenMessung].self))
        #expect(String(decoding: datei, as: UTF8.self).contains("\"zeit\" : \"2026-11-18T"))
    }
}

/// Aufbau aus einem echten Mitschnitt einer R-MSC01 (24.11.2026), Gewichte erfunden: Renphos 55-AA-Protokoll.
@Suite("Waage – Renpho 55 AA")
struct RenphoProtokollTests {
    @Test("Live- und Endgewicht aus dem Mitschnitt (Gewicht erfunden)")
    func gewicht() {
        var z = RenphoProtokoll.Zusammensetzer()
        let live = z.hinzu([0x55, 0xAA, 0x21, 0x00, 0x05, 0x01, 0x00, 0x00, 0x1F, 0x4A, 0x8F])
        #expect(live.count == 1)
        #expect(RenphoProtokoll.deute(live[0]) == .live(kg: 80.10))
        let jetzt = Date(timeIntervalSince1970: 1_795_000_000)
        let ende = z.hinzu([0x55, 0xAA, 0x24, 0x00, 0x06, 0x01, 0x11, 0x00, 0x00, 0x1F, 0x4F, 0xA9])
        #expect(RenphoProtokoll.deute(ende[0], jetzt: jetzt) == .ergebnis(WaagenErgebnis(zeit: jetzt, gewichtKg: 80.15)))
        let status = z.hinzu([0x55, 0xAA, 0x20, 0x00, 0x05, 0x02, 0x04, 0x01, 0x00, 0x00, 0x2B])
        #expect(RenphoProtokoll.deute(status[0]) == .sonstiges(typ: 0x20))
        #expect(z.hinzu([0x55, 0xAA, 0x21, 0x00, 0x05, 0x01, 0x00, 0x00, 0x1F, 0x4A, 0x90]).isEmpty)
    }

    @Test("Befehle: Profil, Uhr, Quittung mit richtiger Prüfsumme; Ergebnis 0x25 mit fünf Widerständen")
    func befehleUndErgebnis() {
        let q = RenphoProtokoll.quittung(statusSeq: 0x02)
        #expect(q == [0x55, 0xAA, 0xB0, 0x00, 0x02, 0x02, 0x01, 0xB4])
        // Vergleich mit dem Beispiel aus ble-scale-sync: 55aab000020001b2.
        #expect(RenphoProtokoll.rahmen(befehl: 0xB0, [0x00, 0x01]) == [0x55, 0xAA, 0xB0, 0x00, 0x02, 0x00, 0x01, 0xB2])
        let p = RenphoProtokoll.profil(seq: 0, groesseCm: 182, gewichtKg: 80.15)
        #expect(Array(p[5...13]) == [0x00, 0x09, 0x07, 0x1C, 0x1F, 0x4F, 0xA9, 0xFF, 0x02])
        // #497: Mann 30 → 0x9E, Frau 30 → 0x1E.
        #expect(RenphoProtokoll.profil(seq: 0, groesseCm: 182, gewichtKg: 80.15, maennlich: true, alter: 30)[11] == 0x9E)
        #expect(RenphoProtokoll.profil(seq: 0, groesseCm: 182, gewichtKg: 80.15, maennlich: false, alter: 30)[11] == 0x1E)
        let u = RenphoProtokoll.uhr(seq: 1, jetzt: Date(timeIntervalSince1970: 0x6A478EB1), zone: TimeZone(secondsFromGMT: 3600)!)
        #expect(Array(u[5...15]) == [0x01, 0x07, 0x01, 0x01, 0x6A, 0x47, 0x8E, 0xB1, 0x00, 0x3C, 0x00])

        // Ergebnis 0x25: 80,15 kg, Rumpf 22,2 Ω, Arme/Beine, Fett 18,5 %, Muskel 45,0 %, Viszeral 6.
        var n = [UInt8](repeating: 0, count: 37)
        func setze(_ ganzIndex: Int, _ w: Int) { n[ganzIndex - 5] = UInt8(w >> 8); n[ganzIndex - 4] = UInt8(w & 0xFF) }
        setze(9, 8015)
        for (i, w) in [222, 3200, 3150, 2650, 2600].enumerated() { setze(12 + 2 * i, w) }
        for (i, w) in [200, 2900, 2850, 2400, 2350].enumerated() { setze(22 + 2 * i, w) }
        setze(33, 185); setze(37, 450); setze(39, 6)
        var z = RenphoProtokoll.Zusammensetzer()
        let r = z.hinzu(RenphoProtokoll.rahmen(befehl: 0x25, n))
        let jetzt = Date(timeIntervalSince1970: 1_795_000_000)
        guard case .ergebnis(let e) = RenphoProtokoll.deute(r[0], jetzt: jetzt) else { Issue.record("kein Ergebnis"); return }
        #expect(e.gewichtKg == 80.15)
        #expect(e.impedanz20 == [22.2, 320, 315, 265, 260])
        #expect(e.impedanz100 == [20, 290, 285, 240, 235])
        #expect(e.koerperfettWaage == 18.5 && e.skelettmuskelProzent == 45 && e.viszeralfett == 6)
    }

    @Test("Echtes Ergebnis (Gewicht erfunden): Stücke zusammensetzen, Gewicht 80,10 kg, ohne Widerstände")
    func echtesErgebnis() {
        let stuecke: [[UInt8]] = [
            [0x55, 0xAA, 0x25, 0x00, 0x24, 0x03, 0x11, 0x00, 0x00, 0x1F, 0x4A, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x00],
            [UInt8](repeating: 0, count: 15) + [0x09, 0x00],
            [0x00, 0x00, 0xD7, 0x00, 0x00, 0x00, 0x00, 0xAF],
        ]
        var z = RenphoProtokoll.Zusammensetzer()
        let r = z.hinzu(stuecke.flatMap { $0 })
        #expect(r.count == 1)
        guard case .ergebnis(let e) = RenphoProtokoll.deute(r[0]) else { Issue.record("kein Ergebnis"); return }
        #expect(e.gewichtKg == 80.10)
        #expect(e.impedanz20 == nil && e.koerperfettWaage == nil && e.skelettmuskelProzent == nil)
    }
}

@Suite("Waage – Körperwerte je Tag")
struct KoerperTagTests {
    private func messung(_ zeit: String, kg: Double, fett: Double? = nil, muskel: Double? = nil) -> WaagenMessung {
        var m = WaagenMessung(zeit: ISO8601DateFormatter().date(from: zeit)!, gewichtKg: kg, koerperfettWaage: fett)
        m.skelettmuskelProzent = muskel
        return m
    }

    @Test("Je Tag die erste volle Messung, Tage nur mit Gewicht fehlen, Kilogramm aus den Anteilen")
    func tage() {
        let zone = TimeZone(identifier: "Europe/Berlin")!
        let t = KoerperTag.tage([
            messung("2026-11-24T06:10:00Z", kg: 80.1),
            messung("2026-11-24T06:30:00Z", kg: 80.4, fett: 14.5, muskel: 47.0),
            messung("2026-11-24T06:45:00Z", kg: 80.6, fett: 16, muskel: 46),
            messung("2026-11-25T07:00:00Z", kg: 79.8, fett: 14.2, muskel: 47.1),
            messung("2026-11-26T07:00:00Z", kg: 79.5),
        ], zone: zone)
        #expect(t.map(\.datum) == ["2026-11-24", "2026-11-25"])
        #expect(t[0].gewichtKg == 80.4 && t[0].fettProzent == 14.5)
        #expect(abs((t[0].fettKg ?? 0) - 11.66) < 0.01)
        #expect(abs((t[0].muskelKg ?? 0) - 37.79) < 0.01)
    }
}
