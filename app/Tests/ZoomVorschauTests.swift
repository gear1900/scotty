import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import AVFoundation
@testable import Scotty

/// A6: Zoom-Stufen, Aufnahme-Lage, Drehen, „Neu aufnehmen“, Schalter „Vorschau nach jedem Foto“.
@MainActor
@Suite("Zoom, Vorschau und Drehung (A6)")
struct ZoomVorschauTests {
    func kern(_ tmp: TempOrdner) throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.a6.\(UUID().uuidString)"))
        return ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
    }

    func warte(_ bedingung: () async -> Bool) async -> Bool {
        for _ in 0..<100 {
            if await bedingung() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    // MARK: Zoom

    @Test("Zoom-Stufen: Dreifach-Kamera 0,5 · 1 · 2 · 5, Doppel-Weitwinkel 0,5 · 1 · 2, ein Objektiv 1 · 2")
    func stufen() {
        let triple = ZoomStufen.berechne(ZoomInfo(min: 1, max: 123.75, umschaltpunkte: [2, 10], anzeigeFaktor: 0.5))
        #expect(triple.map(\.text) == ["0,5", "1", "2", "5"])
        #expect(triple.map(\.faktor) == [1, 2, 4, 10])
        let dualWide = ZoomStufen.berechne(ZoomInfo(min: 1, max: 30, umschaltpunkte: [2], anzeigeFaktor: 0.5))
        #expect(dualWide.map(\.text) == ["0,5", "1", "2"])
        let einzeln = ZoomStufen.berechne(ZoomInfo(min: 1, max: 10, umschaltpunkte: [], anzeigeFaktor: 1))
        #expect(einzeln.map(\.text) == ["1", "2"])
        let dualTele = ZoomStufen.berechne(ZoomInfo(min: 1, max: 16, umschaltpunkte: [2], anzeigeFaktor: 1))
        #expect(dualTele.map(\.text) == ["1", "2"])
        // Pinch-Bereich: höchstens 15× Anzeige; aktive Stufe = größte nicht über dem Faktor
        #expect(ZoomStufen.bereich(ZoomInfo(min: 1, max: 123.75, umschaltpunkte: [2, 10], anzeigeFaktor: 0.5)) == 1...30)
        #expect(ZoomStufen.aktiv(triple, faktor: 2.8)?.text == "1")
        #expect(ZoomStufen.aktiv(triple, faktor: 4)?.text == "2")
        #expect(ZoomStufen.aktiv(triple, faktor: 0.9)?.text == "0,5")
        #expect(ZoomStufen.text(1.4) == "1,4" && ZoomStufen.text(2) == "2")
    }

    // MARK: Lage

    @Test("Aufnahme-Lage aus der Schwerkraft; flach = letzte eindeutige Lage; Hysterese")
    func lage() {
        #expect(Aufnahmelage.aus(x: 0, y: -1, z: 0) == .hochformat)
        #expect(Aufnahmelage.aus(x: 0, y: 1, z: 0) == .kopfueber)
        #expect(Aufnahmelage.aus(x: -1, y: 0, z: 0) == .querLinks)
        #expect(Aufnahmelage.aus(x: 1, y: 0, z: 0) == .querRechts)
        // schräg über den Tisch (Glas von der Seite/oben) bleibt Hochformat
        #expect(Aufnahmelage.aus(x: 0.05, y: -0.6, z: -0.75, letzte: .hochformat) == .hochformat)
        // flach (Teller von oben, Waage am Boden): letzte Lage bleibt, Standard Hochformat
        #expect(Aufnahmelage.aus(x: 0.4, y: 0.1, z: -0.95, letzte: .querLinks) == .querLinks)
        #expect(Aufnahmelage.aus(x: 0.5, y: 0.0, z: -0.9) == .hochformat)
        // knapp diagonal: bisherige Lage bleibt (kein Flattern)
        #expect(Aufnahmelage.aus(x: -0.6, y: -0.55, z: 0, letzte: .hochformat) == .hochformat)
        #expect(Aufnahmelage.aus(x: -0.6, y: -0.55, z: 0, letzte: .querLinks) == .querLinks)
        #expect(Aufnahmelage.aus(x: -0.8, y: -0.4, z: 0, letzte: .hochformat) == .querLinks)
        // Winkel der Rückkamera
        #expect(Aufnahmelage.hochformat.winkelRueckkamera == 90 && Aufnahmelage.querLinks.winkelRueckkamera == 0)
        #expect(Aufnahmelage.kopfueber.winkelRueckkamera == 270 && Aufnahmelage.querRechts.winkelRueckkamera == 180)
    }

    // MARK: Drehen

    /// 40 × 20: links rot, rechts blau.
    static func testbild() throws -> Data {
        let ctx = try #require(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1); ctx.fill(CGRect(x: 20, y: 0, width: 20, height: 20))
        return try Bildverkleinerung.jpeg(aus: try #require(ctx.makeImage()), qualitaet: 1)
    }

    /// Farbe eines Pixels (x, y von oben links): (r, b).
    static func farbe(_ daten: Data, x: Int, y: Int) throws -> (r: Int, b: Int) {
        let q = try #require(CGImageSourceCreateWithData(daten as CFData, nil))
        let bild = try #require(CGImageSourceCreateImageAtIndex(q, 0, nil))
        var puffer = [UInt8](repeating: 0, count: bild.width * bild.height * 4)
        let ctx = try #require(CGContext(data: &puffer, width: bild.width, height: bild.height, bitsPerComponent: 8,
                                         bytesPerRow: bild.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.draw(bild, in: CGRect(x: 0, y: 0, width: bild.width, height: bild.height))
        let i = (y * bild.width + x) * 4   // Puffer beginnt oben links
        return (Int(puffer[i]), Int(puffer[i + 2]))
    }

    @Test("Drehen: 90° im Uhrzeigersinn, Maße getauscht, links (rot) wird oben")
    func drehenPixel() throws {
        let gedreht = try Bildverkleinerung.drehe(Self.testbild(), vierteldrehungen: 1)
        let g = try #require(Bildverkleinerung.groesse(von: gedreht))
        #expect(g.breite == 20 && g.hoehe == 40)
        let oben = try Self.farbe(gedreht, x: 10, y: 5), unten = try Self.farbe(gedreht, x: 10, y: 35)
        #expect(oben.r > 200 && oben.b < 60, "oben rot: \(oben)")
        #expect(unten.b > 200 && unten.r < 60, "unten blau: \(unten)")
        let zurueck = try Bildverkleinerung.drehe(gedreht, vierteldrehungen: 3)
        #expect(Bildverkleinerung.groesse(von: zurueck)?.breite == 40)
        #expect(try Self.farbe(zurueck, x: 5, y: 10).r > 200)
    }

    @Test("Verkleinern rechnet die EXIF-Ausrichtung ein (aufrecht gespeichert)")
    func exifAusrichtung() throws {
        // Querformat-Pixel mit EXIF-Ausrichtung 6 (= 90° im Uhrzeigersinn anzeigen), wie es die Kamera liefert.
        let q = try #require(CGImageSourceCreateWithData(try Self.testbild() as CFData, nil))
        let bild = try #require(CGImageSourceCreateImageAtIndex(q, 0, nil))
        let daten = NSMutableData()
        let ziel = try #require(CGImageDestinationCreateWithData(daten, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(ziel, bild, [kCGImagePropertyOrientation: 6] as CFDictionary)
        #expect(CGImageDestinationFinalize(ziel))
        let jpeg = try Bildverkleinerung.jpeg(aus: daten as Data)
        let g = try #require(Bildverkleinerung.groesse(von: jpeg))
        #expect(g.breite == 20 && g.hoehe == 40)
        #expect(try Self.farbe(jpeg, x: 10, y: 5).r > 200)
    }

    @Test("Drehen im Kern: Revision +1, neues Foto im Eingang", .timeLimit(.minutes(1)))
    func drehenKern() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        let e = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.essen), artErsatz: .essen)
        let eingangFoto = k.ort.eingang.appendingPathComponent("\(e.id).jpg")
        #expect(await warte { Dateien.existiert(eingangFoto) })
        let vorher = try #require(Bildverkleinerung.groesse(von: Data(contentsOf: eingangFoto)))
        try await Task.sleep(for: .milliseconds(1100))   // Dateidatum soll sich sichtbar unterscheiden
        let d = try await k.dreheFoto(e.id)
        #expect(d.revision == 2)
        #expect(await warte {
            (try? JSONDecoder().decode(Eintrag.self, from: Data(contentsOf: k.ort.eingang.appendingPathComponent("\(e.id).json"))))?.revision == 2
        })
        let nachher = try #require(Bildverkleinerung.groesse(von: Data(contentsOf: eingangFoto)))
        #expect(nachher.breite == vorher.hoehe && nachher.hoehe == vorher.breite)
    }

    // MARK: Neu aufnehmen

    @Test("„Neu aufnehmen“: noch nicht abgelegt → ganz weg; schon im Eingang → Löschmarke", .timeLimit(.minutes(1)))
    func verwerfen() async throws {
        // Ablage allein: nicht abgelegt → Dateien weg; abgelegt → nein.
        let tmp = TempOrdner()
        let ort = Ablageort(documents: tmp.unter("Ersatz/Documents"))
        let s = EintragsSpeicher(ordner: tmp.unter("Eintraege"))
        let a = Ablage(lokalerOrdner: tmp.unter("Eintraege"), protokollDatei: tmp.url.appendingPathComponent("p.json"), ort: ort)
        let roh = try s.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        #expect(await a.verwerfeWennNichtAbgelegt(id: roh.id))
        #expect(dateinamen(tmp.unter("Eintraege")).isEmpty && dateinamen(ort.eingang).isEmpty)
        #expect(await a.nachholen().geschrieben == 0)
        let zwei = try s.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        #expect(await a.ablegen(id: zwei.id))
        #expect(await a.verwerfeWennNichtAbgelegt(id: zwei.id) == false)

        // Kern: schon im Eingang → Löschmarke, Eintrag verschwindet aus der Liste.
        let tmp2 = TempOrdner()
        let k = try kern(tmp2)
        await k.hochfahren()
        let e = try await k.fotokette.neuesFoto(Beispielfotos.jpeg(.essen), artErsatz: .essen)
        #expect(await warte { dateinamen(k.ort.eingang).contains("\(e.id).json") })
        #expect(try await k.verwerfen(e.id) == false)
        #expect(await warte {
            (try? JSONDecoder().decode(Eintrag.self, from: Data(contentsOf: k.ort.eingang.appendingPathComponent("\(e.id).json"))))?.geloescht == true
        })
        #expect(k.speicher.eintraege.isEmpty)
    }

    @Test("Schalter „Vorschau nach jedem Foto“: Standard an, wird gemerkt")
    func schalter() throws {
        let name = "scotty.a6.schalter.\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: name))
        let e = Einstellungen(speicher: d)
        #expect(e.vorschauNachFoto)
        e.vorschauNachFoto = false
        #expect(Einstellungen(speicher: d).vorschauNachFoto == false)
    }
}

@MainActor
@Suite("Kamera-Qualität (A7-Zusatz)")
struct KameraQualitaetTests {
    @Test("Verkleinern behält Belichtungswerte (Zeit, ISO, Blende), entfernt GPS und Zeitstempel")
    func exifAufnahmewerte() throws {
        let q = try #require(CGImageSourceCreateWithData(try ZoomVorschauTests.testbild() as CFData, nil))
        let bild = try #require(CGImageSourceCreateImageAtIndex(q, 0, nil))
        let daten = NSMutableData()
        let ziel = try #require(CGImageDestinationCreateWithData(daten, UTType.jpeg.identifier as CFString, 1, nil))
        let exif: [CFString: Any] = [kCGImagePropertyExifExposureTime: 0.125, kCGImagePropertyExifISOSpeedRatings: [2000],
                                     kCGImagePropertyExifFNumber: 1.78, kCGImagePropertyExifDateTimeOriginal: "2026:11:20 06:54:15"]
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 48.14, kCGImagePropertyGPSLongitude: 11.58]
        CGImageDestinationAddImage(ziel, bild, [kCGImagePropertyExifDictionary: exif, kCGImagePropertyGPSDictionary: gps] as CFDictionary)
        #expect(CGImageDestinationFinalize(ziel))
        let jpeg = try Bildverkleinerung.jpeg(aus: daten as Data)
        let quelle = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let p = try #require(CGImageSourceCopyPropertiesAtIndex(quelle, 0, nil) as? [CFString: Any])
        let e = try #require(p[kCGImagePropertyExifDictionary] as? [CFString: Any])
        #expect((e[kCGImagePropertyExifExposureTime] as? Double) == 0.125)
        #expect((e[kCGImagePropertyExifISOSpeedRatings] as? [Int]) == [2000])
        #expect(e[kCGImagePropertyExifDateTimeOriginal] == nil)
        #expect(p[kCGImagePropertyGPSDictionary] == nil)
    }

    @Test("Auslösen: sofort bei Ruhe, sonst höchstens 0,3 s (frisch gestartet 0,8 s) warten")
    func ruhe() {
        #expect(KameraRuhe.bereit(justiert: false, bewegung: 0.01, seitStart: 0, frischGestartet: false))
        #expect(!KameraRuhe.bereit(justiert: true, bewegung: 0.01, seitStart: 0.1, frischGestartet: false))
        #expect(!KameraRuhe.bereit(justiert: false, bewegung: 0.2, seitStart: 0.1, frischGestartet: false))
        #expect(KameraRuhe.bereit(justiert: true, bewegung: 0.2, seitStart: 0.3, frischGestartet: false))
        #expect(!KameraRuhe.bereit(justiert: true, bewegung: 0.2, seitStart: 0.5, frischGestartet: true))
        #expect(KameraRuhe.bereit(justiert: true, bewegung: 0.2, seitStart: 0.8, frischGestartet: true))
    }

    @Test("Blitz: Standard Automatik, Auswahl wird gemerkt")
    func blitz() throws {
        let d = try #require(UserDefaults(suiteName: "scotty.blitz.\(UUID().uuidString)"))
        let e = Einstellungen(speicher: d)
        #expect(e.blitz == "auto")
        e.blitz = "aus"
        #expect(Einstellungen(speicher: d).blitz == "aus")
        #expect(KameraAnsicht.blitzModus("an") == .on && KameraAnsicht.blitzModus("auto") == .auto)
    }
}
