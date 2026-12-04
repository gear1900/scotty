import Foundation
import Testing
@testable import Scotty

/// A8: Geräte-Erkennung an echten Fotos geeicht (Zahlen in docs/uebergabe/A8-erkennung-eichen.md).
@MainActor
@Suite("Geräte-Erkennung geeicht (A8)")
struct ErkennungEichenTests {
    @Test("Startdaten: 9 echte Gerätefotos (Revision 2, 768 Werte) mit Übung; Klimmzug-Maschine zweimal nah beieinander")
    func startdaten() throws {
        let s = GeraeteGedaechtnis.startdaten()
        #expect(s.count == 9)
        #expect(s.allSatisfy { $0.merkmal.werte.count == 768 && $0.eintragId.hasPrefix("start-") && $0.uebung != nil })
        #expect(Set(s.compactMap(\.uebung)) == ["Klimmzüge", "Latziehen", "Rudern am Kabel", "Kurzhantel-Curls",
                                                "Langhantel-Curls", "Klimmzüge unterstützt"])
        let km = s.filter { $0.uebung == "Klimmzüge unterstützt" }
        #expect(km.count == 2)
        #expect(Float(km[0].merkmal.abstand(zu: km[1].merkmal)) < Geraeteerkennung.geraetSchwelle)
    }

    @Test("Einspielen überschreibt keine eigenen Daten und ist wiederholbar")
    func einspielen() async {
        let tmp = TempOrdner()
        let g = GeraeteGedaechtnis(datei: tmp.url.appendingPathComponent("geraete.json"))
        let eigen = Merkmal(werte: Array(repeating: 0.1, count: 768))
        g.merke(eigen, fuer: "eigen-1", uebung: "Beinpresse")
        var start = GeraeteGedaechtnis.startdaten()
        start.append(GeraeteMerkmal(eintragId: "eigen-1", uebung: "Falsch", merkmal: eigen, datum: Testzeit.jetzt))
        #expect(g.startdatenEinspielen(start) == 9)
        #expect(g.merkmale.first { $0.eintragId == "eigen-1" }?.uebung == "Beinpresse")
        #expect(g.startdatenEinspielen(start) == 0)
        #expect(g.merkmale.count == 10)
        // übersteht Neuladen (Schreiben läuft im Hintergrund)
        await g.gespeichert()
        #expect(GeraeteGedaechtnis(datei: tmp.url.appendingPathComponent("geraete.json")).merkmale.count == 10)
    }

    @Test("Schwellen: ähnlich wie Gerät (< 0,70) → Gerät; ab 0,776 (nächstes Nicht-Gerät in den Daten) nicht; „kein Gerät“ < 0,60 sperrt")
    func schwellen() {
        #expect(Geraeteerkennung.istGeraet(visionArt: .sonstiges, trainingPunkte: 0, abstandGeraet: 0.63, abstandKeinGeraet: nil, hinweis: false))
        #expect(!Geraeteerkennung.istGeraet(visionArt: .sonstiges, trainingPunkte: 0, abstandGeraet: 0.78, abstandKeinGeraet: nil, hinweis: false))
        #expect(!Geraeteerkennung.istGeraet(visionArt: .training, trainingPunkte: 0.3, abstandGeraet: nil, abstandKeinGeraet: 0.5, hinweis: true))
        #expect(!Geraeteerkennung.istGeraet(visionArt: .getraenk, trainingPunkte: 0, abstandGeraet: 0.6, abstandKeinGeraet: nil, hinweis: true))
    }

    @Test("Echte Etiketten: Studiofotos Training, Glas vor Laptop („machine“) kein Training, Shaker Getränk")
    func etiketten() {
        let k = AufnahmeKontext(zeitpunkt: Date(timeIntervalSince1970: 1_795_154_000), imStudio: nil, trainingstage: [2, 4, 6])
        // Klimmzug-Maschine 073546
        #expect(ArtEntscheidung.entscheide(etiketten: [Etikett("health_club", 0.73), Etikett("interior_room", 0.73),
                                                       Etikett("machine", 0.34), Etikett("treadmill", 0.34)], kontext: k).art == .training)
        // Latzug-Turm 065355
        #expect(ArtEntscheidung.entscheide(etiketten: [Etikett("container", 0.42), Etikett("bucket", 0.42),
                                                       Etikett("health_club", 0.22)], kontext: k).art == .training)
        // Glas vor Laptop 092536 (ohne Glas: nur Laptop)
        #expect(ArtEntscheidung.entscheide(etiketten: [Etikett("consumer_electronics", 0.69), Etikett("machine", 0.69)], kontext: k).art == .sonstiges)
        // Shaker 065913
        #expect(ArtEntscheidung.entscheide(etiketten: [Etikett("container", 0.39), Etikett("bottle", 0.39), Etikett("drink", 0.17),
                                                       Etikett("liquid", 0.17), Etikett("soda", 0.17)], kontext: k).art == .getraenk)
    }
}
