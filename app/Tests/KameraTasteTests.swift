import Foundation
import Testing
@testable import Scotty

@MainActor
@Suite("Kamerataste und Sperrbildschirm-Kamera")
struct KameraTasteTests {
    func kern(_ tmp: TempOrdner) throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.kamerataste.\(UUID().uuidString)"))
        return ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
    }

    @Test("Dateiname der Sperrfotos: Zeit und id hin und zurück, Fremdes wird übergangen")
    func dateiname() {
        let zeit = Date(timeIntervalSince1970: 1_763_450_000.123)
        let f = Sperrfoto(id: "3F0C1C2E-6A53-4A0E-9D0B-0F6F0A4F2B11", zeitpunkt: zeit)
        #expect(f.dateiname == "1763450000123_3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11.jpg")
        let zurueck = Sperrfoto(dateiname: f.dateiname)
        #expect(zurueck?.id == f.id)
        #expect(abs((zurueck?.zeitpunkt.timeIntervalSince1970 ?? 0) - zeit.timeIntervalSince1970) < 0.001)
        #expect(Sperrfoto(dateiname: "bild.jpg") == nil)
        #expect(Sperrfoto(dateiname: "123_kaputt.jpg") == nil)
        #expect(Sperrfoto(dateiname: "1763450000123_3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11.png") == nil)
    }

    @Test("Sperrfotos werden mit Aufnahmezeit und fester id übernommen, ein zweiter Lauf legt nichts doppelt an",
          .timeLimit(.minutes(1)))
    func uebernahme() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        let sitzung = tmp.url.appendingPathComponent("Sitzung", isDirectory: true)
        try FileManager.default.createDirectory(at: sitzung, withIntermediateDirectories: true)
        let frueh = Sperrfoto(zeitpunkt: Zeitgeber.jetzt.addingTimeInterval(-600))
        let spaet = Sperrfoto(zeitpunkt: Zeitgeber.jetzt.addingTimeInterval(-60))
        try Beispielfotos.jpeg(.essen).write(to: sitzung.appendingPathComponent(spaet.dateiname))
        try Beispielfotos.jpeg(.getraenk).write(to: sitzung.appendingPathComponent(frueh.dateiname))
        try Data("kein Bild".utf8).write(to: sitzung.appendingPathComponent("notiz.txt"))

        let erster = await SperrfotoUebernahme.uebernehme(ordner: sitzung, kern: k)
        #expect(erster.neu == 2 && erster.vollstaendig)
        let e = try #require(k.speicher.eintrag(frueh.id))
        #expect(abs(e.aufgenommen.timeIntervalSince(frueh.zeitpunkt)) < 0.01)
        #expect(e.imStudio == nil)
        #expect(e.foto == "\(frueh.id).jpg")
        #expect(Dateien.existiert(k.fotoURL(fuer: frueh.id)))

        let zweiter = await SperrfotoUebernahme.uebernehme(ordner: sitzung, kern: k)
        #expect(zweiter.neu == 0 && zweiter.vollstaendig)
        #expect(k.speicher.eintraege.count == 2)
    }

    @Test("Kamerataste-Intent öffnet die Schnellkamera")
    func intent() async throws {
        let n = Navigation.shared
        n.bildschirm = .uebersicht
        _ = try await KameraTasteIntent().perform()
        // Ohne verbundenen Kern wird die Anfrage vorgemerkt, sonst sofort angewandt.
        #expect(n.bildschirm == .kamera || n.offeneAnfrage == .kamera)
    }

    // MARK: Nachtrag: Notiz und „Nur Text“ aus dem Sperrbildschirm

    @Test("Sitzungsordner: Foto mit Notiz und „Nur Text“ werden übernommen; zweiter Lauf ändert nichts",
          .timeLimit(.minutes(1)))
    func notizUndText() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        await k.hochfahren()
        let sitzung = tmp.url.appendingPathComponent("Sitzung", isDirectory: true)
        try FileManager.default.createDirectory(at: sitzung, withIntermediateDirectories: true)
        let foto = Sperrfoto(zeitpunkt: Zeitgeber.jetzt.addingTimeInterval(-300))
        let text = Sperrfoto(zeitpunkt: Zeitgeber.jetzt.addingTimeInterval(-120))
        try Beispielfotos.jpeg(.essen).write(to: sitzung.appendingPathComponent(foto.dateiname))
        try Data("  halbe Portion\n".utf8).write(to: sitzung.appendingPathComponent(Sperrfoto.notizDateiname(id: foto.id)))
        try Data("Proteinriegel vergessen".utf8).write(to: sitzung.appendingPathComponent(text.textDateiname))
        try Data("   ".utf8).write(to: sitzung.appendingPathComponent(Sperrfoto(zeitpunkt: Zeitgeber.jetzt).textDateiname)) // leer → übergangen

        let inhalt = SperrInhalt(ordner: sitzung)
        #expect(inhalt.fotos.count == 1 && inhalt.texte.count == 1 && inhalt.notizen == [foto.id: "halbe Portion"])

        let erster = await SperrfotoUebernahme.uebernehme(ordner: sitzung, kern: k)
        #expect(erster.neu == 2 && erster.vollstaendig)
        let f = try #require(k.speicher.eintrag(foto.id))
        #expect(f.notiz == "halbe Portion" && f.revision == 2 && !f.istNurText)
        let t = try #require(k.speicher.eintrag(text.id))
        #expect(t.istNurText && t.notiz == "Proteinriegel vergessen" && t.revision == 1)
        #expect(t.artVermutung == .sonstiges && t.artQuelle == .geraet)
        #expect(abs(t.aufgenommen.timeIntervalSince(text.zeitpunkt)) < 0.01)

        // Eingang: Foto-Eintrag mit Notiz, Text ohne Foto
        let eingang = k.ort.eingang
        for _ in 0..<60 where !dateinamen(eingang).contains("\(text.id).json") { try? await Task.sleep(for: .milliseconds(50)) }
        #expect(dateinamen(eingang).isSuperset(of: ["\(foto.id).jpg", "\(foto.id).json", "\(text.id).json"]))
        #expect(!dateinamen(eingang).contains("\(text.id).jpg"))

        // Der Nutzer ändert die Notiz in der App; ein erneuter Lauf (Ordner noch nicht freigegeben) überschreibt sie nicht.
        try k.setzeNotiz("ganze Portion", fuer: foto.id)
        let zweiter = await SperrfotoUebernahme.uebernehme(ordner: sitzung, kern: k)
        #expect(zweiter.neu == 0 && zweiter.vollstaendig)
        #expect(k.speicher.eintrag(foto.id)?.notiz == "ganze Portion" && k.speicher.eintrag(foto.id)?.revision == 3)
        #expect(k.speicher.eintraege.count == 2)
    }

    @Test("„In Scotty öffnen“: Aktion über userInfo; Notiz öffnet sofort oder nach der Übernahme")
    func aktion() throws {
        let id = UUID().uuidString.lowercased()
        #expect(SperrAktion(userInfo: SperrAktion.notiz(id).userInfo) == .notiz(id))
        #expect(SperrAktion(userInfo: SperrAktion.text.userInfo) == .text)
        #expect(SperrAktion(userInfo: nil) == .kamera)
        #expect(SperrAktion(userInfo: ["aktion": "notiz", "id": "kaputt"]) == .kamera)

        SperrfotoUebernahme.zuruecksetzen()
        defer { SperrfotoUebernahme.zuruecksetzen() }
        let tmp = TempOrdner()
        let k = try kern(tmp)
        let nav = Navigation()
        nav.verbinde(k)
        SperrfotoUebernahme.oeffnen(.text, kern: k, navigation: nav)
        #expect(nav.blatt == .text && nav.bildschirm == .kamera)
        let e = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        SperrfotoUebernahme.oeffnen(.notiz(e.id), kern: k, navigation: nav)
        #expect(nav.blatt == .notiz(e.id))
        nav.blatt = nil
        SperrfotoUebernahme.oeffnen(.notiz(id), kern: k, navigation: nav)   // Foto noch nicht da
        #expect(nav.blatt == nil && nav.bildschirm == .kamera)
    }

    // MARK: Zweiter Nachtrag: „Letztes Foto kommentieren“ und aktion.json

    @Test("„Letztes Foto kommentieren“: Training → Sätze, sonst Notiz, Text-Einträge zählen nicht, ohne Foto → Kamera")
    func letztesFotoKommentieren() throws {
        SperrfotoUebernahme.zuruecksetzen()
        defer { SperrfotoUebernahme.zuruecksetzen() }
        let tmp = TempOrdner()
        let k = try kern(tmp)
        let nav = Navigation()
        nav.verbinde(k)
        let jetzt = Testzeit.jetzt
        SperrfotoUebernahme.oeffnen(.letztesFoto, kern: k, navigation: nav, jetzt: jetzt)
        #expect(nav.blatt == nil && nav.bildschirm == .kamera)

        let training = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.training), art: .training, imStudio: nil,
                                              aufgenommen: jetzt.addingTimeInterval(-3600))
        _ = try k.speicher.anlegenText("Riegel", art: .essen, aufgenommen: jetzt.addingTimeInterval(-60))
        SperrfotoUebernahme.oeffnen(.letztesFoto, kern: k, navigation: nav, jetzt: jetzt)
        #expect(nav.blatt == .saetze(training.id))

        // Gleich danach kommt ein Sperr-Foto (Essen) an → Sheet wechselt zum neuesten, einmal.
        let essen = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil,
                                           aufgenommen: jetzt.addingTimeInterval(-30))
        SperrfotoUebernahme.nachUebernahme(aktionAusDatei: nil, kern: k, navigation: nav, jetzt: jetzt.addingTimeInterval(5))
        #expect(nav.blatt == .notiz(essen.id))
        nav.blatt = nil
        SperrfotoUebernahme.nachUebernahme(aktionAusDatei: nil, kern: k, navigation: nav, jetzt: jetzt.addingTimeInterval(6))
        #expect(nav.blatt == nil)
        // Zu alt (über 12 Stunden) → kein „letztes Foto“
        #expect(SperrfotoUebernahme.letztesFoto(k.speicher.eintraege, jetzt: jetzt.addingTimeInterval(13 * 3600)) == nil)
    }

    @Test("aktion.json: hin und zurück, höchstens 2 Minuten alt; Ersatz nur, wenn kein userInfo ankam")
    func aktionsDatei() throws {
        SperrfotoUebernahme.zuruecksetzen()
        defer { SperrfotoUebernahme.zuruecksetzen() }
        let jetzt = Testzeit.jetzt
        let id = UUID().uuidString.lowercased()
        #expect(SperrAktion.ausDatei(SperrAktion.notiz(id).datei(zeit: jetzt), jetzt: jetzt.addingTimeInterval(60)) == .notiz(id))
        #expect(SperrAktion.ausDatei(SperrAktion.letztesFoto.datei(zeit: jetzt), jetzt: jetzt) == .letztesFoto)
        #expect(SperrAktion.ausDatei(SperrAktion.text.datei(zeit: jetzt), jetzt: jetzt.addingTimeInterval(121)) == nil)
        #expect(SperrAktion.ausDatei(SperrAktion.kamera.datei(zeit: jetzt), jetzt: jetzt) == nil)
        #expect(SperrAktion.ausDatei(Data("kaputt".utf8), jetzt: jetzt) == nil)

        let tmp = TempOrdner()
        let sitzung = tmp.url.appendingPathComponent("Sitzung", isDirectory: true)
        try FileManager.default.createDirectory(at: sitzung, withIntermediateDirectories: true)
        try SperrAktion.text.datei(zeit: jetzt).write(to: sitzung.appendingPathComponent(SperrAktion.dateiname))
        #expect(SperrfotoUebernahme.aktionAusOrdner(sitzung, jetzt: jetzt) == .text)
        #expect(SperrInhalt(ordner: sitzung).fotos.isEmpty && SperrInhalt(ordner: sitzung).texte.isEmpty)

        let k = try kern(tmp)
        let nav = Navigation()
        nav.verbinde(k)
        // userInfo fehlte → Datei wirkt
        SperrfotoUebernahme.nachUebernahme(aktionAusDatei: .text, kern: k, navigation: nav, jetzt: jetzt)
        #expect(nav.blatt == .text)
        // userInfo kam gerade an → Datei wird nicht doppelt ausgeführt
        nav.blatt = nil
        SperrfotoUebernahme.oeffnen(.kamera, kern: k, navigation: nav, jetzt: jetzt)
        SperrfotoUebernahme.zuruecksetzen()
        SperrfotoUebernahme.oeffnen(.text, kern: k, navigation: nav, jetzt: jetzt)
        nav.blatt = nil
        SperrfotoUebernahme.nachUebernahme(aktionAusDatei: .text, kern: k, navigation: nav, jetzt: jetzt.addingTimeInterval(10))
        #expect(nav.blatt == nil)
    }
}
