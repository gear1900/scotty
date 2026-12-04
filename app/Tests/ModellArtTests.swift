import Foundation
import Testing
@testable import Scotty

/// Foto-Art vom Gerätemodell: wann die App die Art still korrigiert und wann nicht.
@MainActor
@Suite("Foto-Art vom Sprachmodell")
struct ModellArtTests {
    func kern(_ tmp: TempOrdner) throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.modellart.\(UUID().uuidString)"))
        return ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
    }

    @Test("Vision falsch, Modell richtig: Art wird korrigiert, bleibt aber „automatisch“")
    func korrigiert() throws {
        let tmp = TempOrdner(); let k = try kern(tmp)
        let e = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .sonstiges, imStudio: nil)
        #expect(k.fotokette.artVomModell(.getraenk, fuer: e.id))
        let neu = try #require(k.speicher.eintrag(e.id))
        #expect(neu.artVermutung == .getraenk)
        #expect(neu.artQuelle == .geraet)
    }

    @Test("Der Nutzer hat die Art selbst gesetzt: Modell ändert nichts")
    func joGehtVor() throws {
        let tmp = TempOrdner(); let k = try kern(tmp)
        let e = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        try k.speicher.setzeArt(.supplement, fuer: e.id)
        #expect(!k.fotokette.artVomModell(.getraenk, fuer: e.id))
        #expect(k.speicher.eintrag(e.id)?.artVermutung == .supplement)
    }

    @Test("Training entsteht nie still im Hintergrund und wird nie still weggenommen")
    func trainingBleibt() throws {
        let tmp = TempOrdner(); let k = try kern(tmp)
        let essen = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        #expect(!k.fotokette.artVomModell(.training, fuer: essen.id))
        #expect(k.speicher.eintrag(essen.id)?.artVermutung == .essen)
        let training = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.training), art: .training, imStudio: nil)
        #expect(!k.fotokette.artVomModell(.essen, fuer: training.id))
        #expect(k.speicher.eintrag(training.id)?.artVermutung == .training)
    }

    @Test("Foto einer Übung (Gruppe) bleibt unangetastet")
    func gruppeBleibt() throws {
        let tmp = TempOrdner(); let k = try kern(tmp)
        let e = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.getraenk), art: .getraenk, imStudio: nil,
                                       aufgenommen: Testzeit.jetzt, id: "m1", gruppe: "g1")
        #expect(!k.fotokette.artVomModell(.essen, fuer: e.id))
    }

    @Test("Gleiche Art: keine neue Revision")
    func gleicheArt() throws {
        let tmp = TempOrdner(); let k = try kern(tmp)
        let e = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        #expect(!k.fotokette.artVomModell(.essen, fuer: e.id))
        #expect(k.speicher.eintrag(e.id)?.revision == e.revision)
    }

    @Test("Ohne Modell (Simulator, älteres iOS) kommt nil, nichts hängt")
    func ohneModell() async {
        #expect(await ModellArt.art(fuer: Data([0xFF, 0xD8])) == nil)
    }
}
