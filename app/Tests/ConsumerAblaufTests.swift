import Foundation
import Testing
@testable import Scotty

/// Vertrag 1.28: der Gesamtablauf der Consumer-Fassung (ohne Modell im Simulator).
@MainActor
@Suite("Consumer-Ablauf")
struct ConsumerAblaufTests {
    func kern(_ tmp: TempOrdner, art: Betriebsart = .allein) throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.consumer.\(UUID().uuidString)"))
        let e = Einstellungen(speicher: d)
        e.betriebsart = art
        e.erinnerungenAn = false   // keine Mitteilungen aus Tests
        return ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: e)
    }

    @Test("Text-Einträge werden auf dem Gerät ausgewertet und in Geraet/ abgelegt")
    func textAuswertung() async throws {
        let tmp = TempOrdner(); let k = try kern(tmp)
        let befinden = try k.neuerText("total müde heute", art: nil)
        let training = try k.neuerText("Laufband 10 min", art: nil)
        await k.consumerLauf()
        let a = try #require(k.gelesenAuswertung(befinden.id))
        #expect(a.befinden?.art == "muede")
        #expect(a.revision == befinden.revision)
        let t = try #require(k.gelesenAuswertung(training.id))
        #expect(t.art == .training)
        #expect(t.trainingDauerMin == 10)
    }

    @Test("Allein: die App schreibt Stand/stand.json selbst und der Leser hat ihn")
    func standGeschrieben() async throws {
        let tmp = TempOrdner(); let k = try kern(tmp)
        _ = try k.neuerText("Cola Zero 0,5 l", art: .getraenk)
        await k.consumerLauf()
        #expect(FileManager.default.fileExists(atPath: k.ort.standDatei.path))
        #expect(k.standLeser.stand != nil)
    }

    @Test("Neue Revision ohne neue Notiz: bestätigte Menge bleibt")
    func neueRevision() async throws {
        let tmp = TempOrdner(); let k = try kern(tmp)
        let e = try k.neuerText("2 Scheiben Brot", art: .essen)
        await k.consumerLauf()
        var a = try #require(k.gelesenAuswertung(e.id))
        a.posten = [GeraetPosten(name: "Brot", menge: 100, kcal: 250, quelle: .nutzer)]
        k.mengeBestaetigen(a)
        let neu = try k.speicher.setzeImStudio(true, fuer: e.id)   // neue Revision, Notiz gleich
        await k.consumerLauf()
        let b = try #require(k.gelesenAuswertung(e.id))
        #expect(b.revision == neu.revision)
        #expect(b.mengeBestaetigt)
        #expect(b.posten.first?.kcal == 250)
    }

    @Test("F37: Alter aus dem Geburtsjahr gregorianisch, auch mit buddhistischem Gerätekalender")
    func alterGregorianisch() throws {
        var buddhistisch = Calendar(identifier: .buddhist)
        buddhistisch.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        #expect(buddhistisch.component(.year, from: Testzeit.jetzt) == 2569)
        #expect(ScottyKern.alter(geburtsjahr: 1990, jetzt: Testzeit.jetzt, kalender: buddhistisch) == 36)
        #expect(ScottyKern.alter(geburtsjahr: 1990, jetzt: Testzeit.jetzt) == 36)
    }

    @Test("F39: Ergebnis-Satz mit Tausenderpunkt („1.234 kcal“)")
    func ergebnisZahlform() {
        let a = GeraetAuswertung(eintragId: "x", revision: 1, art: .essen, weg: .text,
                                 posten: [GeraetPosten(name: "Pasta", menge: 1250, kcal: 1234, eiweissG: 40, quelle: .tabelle)],
                                 sicherheit: "mittel", beschreibung: "", modell: "ohne Modell", sekunden: 1)
        #expect(a.ergebnisText.hasPrefix("Pasta 1.250 g · 1.234 kcal · 40 g Eiweiß"))
    }

    @Test("Notiz-Signatur ändert sich mit den Zahlen, nicht mit jeder Minute")
    func signatur() {
        let jetzt = Testzeit.jetzt
        var h = Heute(datum: "2026-11-26")
        let a = ScottyKern.notizSignatur(h, jetzt: jetzt)
        #expect(a == ScottyKern.notizSignatur(h, jetzt: jetzt.addingTimeInterval(60)))
        h.kcal = 500
        #expect(a != ScottyKern.notizSignatur(h, jetzt: jetzt))
    }

    @Test("Supplement- und Befinden-Texte buchen keine Mahlzeit (Prüfer-Funde 7 und 9)")
    func keineMahlzeit() async throws {
        let tmp = TempOrdner(); let k = try kern(tmp)
        let sup = try k.neuerText("Magnesium", art: .supplement)
        let bef = try k.neuerText("Pizza gegessen, danach Bauchweh", art: nil)
        await k.consumerLauf()
        #expect(k.gelesenAuswertung(sup.id)?.posten.isEmpty == true)
        let b = try #require(k.gelesenAuswertung(bef.id))
        #expect(b.posten.isEmpty)
        #expect(b.befinden?.art == "bauchschmerzen")
    }

    @Test("Bestätigte Menge, danach neue Notiz: wird neu ausgewertet (Prüfer-Fund 8)")
    func notizGeaendert() async throws {
        let tmp = TempOrdner(); let k = try kern(tmp)
        let e = try k.neuerText("1 yfood Happy Banana", art: .getraenk)
        await k.consumerLauf()
        var a = try #require(k.gelesenAuswertung(e.id))
        a.posten = [GeraetPosten(name: "yfood", menge: 250, kcal: 250, quelle: .nutzer)]
        k.mengeBestaetigen(a)
        _ = try k.setzeNotiz("2 yfood Happy Banana", fuer: e.id)
        await k.consumerLauf()
        let b = try #require(k.gelesenAuswertung(e.id))
        #expect(b.notiz == "2 yfood Happy Banana")
        #expect(b.posten.first?.kcal != 250)
    }

    @Test("F47: Foto als Supplement vermutet, Notiz „Neue majo“: als Essen ausgewertet, zählt im Tag, geht zu Claude")
    func majoNichtAlsSupplement() async throws {
        let tmp = TempOrdner(); let k = try kern(tmp)
        k.essensModell = { MajoModell() }
        let e = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.supplement), art: .supplement, imStudio: false)
        let mitNotiz = try k.setzeNotiz("Neue majo", fuer: e.id)
        #expect(mitNotiz.art == .supplement)   // der Eintrag bleibt, wie das Gerät ihn sah
        await k.consumerLauf()
        let a = try #require(k.gelesenAuswertung(e.id))
        #expect(a.art == .essen)
        #expect(a.posten.contains { ($0.kcal ?? 0) > 100 })
        #expect(ClaudeKontrolle.braucht(a, eintrag: mitNotiz))
        #expect((k.standLeser.stand?.heute?.kcal ?? 0) > 100)
        #expect(k.standLeser.stand?.heute?.supplements.isEmpty == true)
    }

    @Test("F46: Supplement-Foto „Nur halber löffel“, nur Kreatin eingestellt: Kreatin genommen, auf „Essen“ und für die Erinnerung")
    func kreatinHalberLoeffel() async throws {
        let tmp = TempOrdner(); let k = try kern(tmp)
        k.einstellungen.supplements = [SupplementKatalog.neu("Kreatin", stuendlich: true)]
        let e = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.supplement), art: .supplement, imStudio: false)
        _ = try k.setzeNotiz("Nur halber löffel", fuer: e.id)
        await k.consumerLauf()
        let a = try #require(k.gelesenAuswertung(e.id))
        #expect(a.art == .supplement)
        #expect(a.beschreibung == "Kreatin: Nur halber löffel")
        // „Essen“ und die Erinnerungen lesen dieselbe Regel (`ErinnerungsLage.supplementStand`): Kreatin ist genommen,
        // kein zweiter Eintrag „Supplement: …“ daneben.
        #expect(k.supplementeHeute() == [SupplementStatus(name: "Kreatin", genommen: true)])
        let lage = ErinnerungsLage.supplementStand([SupplementKatalog.neu("Kreatin", stuendlich: true)],
                                                   stand: k.standLeser.stand, eintraege: k.speicher.eintraege,
                                                   jetzt: Zeitgeber.jetzt)
        #expect(lage.first?.genommen == true)
    }

    @Test("F55: Mahlzeit-Leiste nur ab zwei Fotos mit Essen; Espresso allein ist keine Mahlzeit")
    func mahlzeitErstAbZweiFotos() async throws {
        #expect(!ScottyKern.istMahlzeit([.getraenk]))
        #expect(!ScottyKern.istMahlzeit([.essen]))
        #expect(!ScottyKern.istMahlzeit([.getraenk, .getraenk]))
        #expect(ScottyKern.istMahlzeit([.getraenk, .essen]))
        #expect(ScottyKern.istMahlzeit([.essen, .essen]))

        let tmp = TempOrdner(); let k = try kern(tmp)
        k.essensModell = { MajoModell() }
        let t0 = Zeitgeber.jetzt.addingTimeInterval(-3600)
        // Fall aus dem Alltag (4.12.): ein Espresso allein.
        let espresso = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.getraenk), art: .getraenk, imStudio: false,
                                              aufgenommen: t0)
        #expect(k.kameraMahlzeit(espresso) == nil)
        // Ein zweites Getränk 5 min später: immer noch keine Mahlzeit.
        let wasser = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.getraenk, variante: 1), art: .getraenk, imStudio: false,
                                            aufgenommen: t0.addingTimeInterval(300))
        #expect(k.kameraMahlzeit(wasser) == nil)
        // Ein Teller 5 min danach: jetzt eine Mahlzeit mit allen drei Fotos.
        let teller = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: false,
                                            aufgenommen: t0.addingTimeInterval(600))
        #expect(k.kameraMahlzeit(teller)?.map(\.id) == [espresso.id, wasser.id, teller.id])
        // Ein Supplement daneben ist nie Teil der Mahlzeit.
        let kreatin = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.supplement), art: .supplement, imStudio: false,
                                             aufgenommen: t0.addingTimeInterval(700))
        #expect(k.kameraMahlzeit(kreatin) == nil)
        #expect(k.kameraMahlzeit(teller)?.contains { $0.id == kreatin.id } == false)
        // Name für „Letztes Foto“ aus der Auswertung.
        await k.consumerLauf()
        #expect(k.fotoName(teller) == "Mayonnaise")
    }

    @Test("Wechsel zwischen „Nur auf diesem iPhone“ und Tresor wirkt sofort")
    func betriebsartWechsel() throws {
        let tmp = TempOrdner()
        let allein = try kern(tmp, art: .allein)
        #expect(allein.betriebsart == .allein)
        allein.einstellungen.betriebsart = .tresor
        #expect(allein.betriebsart == .tresor)
        allein.einstellungen.betriebsart = .allein
        #expect(allein.betriebsart == .allein)
    }
}

@Suite("Einrichtungs-Hinweise")
struct EinrichtungsHinweisTests {
    @Test("Reihenfolge: Ziel, Trainingstage, Gerät; erledigte fallen weg")
    func reihenfolge() {
        #expect(EinrichtungsHinweis.offene(hatZiel: false, trainingstage: false, geraet: false).map(\.schluessel)
                == ["ziel", "training", "geraet"])
        #expect(EinrichtungsHinweis.offene(hatZiel: true, trainingstage: false, geraet: true).map(\.schluessel) == ["training"])
        #expect(EinrichtungsHinweis.offene(hatZiel: true, trainingstage: true, geraet: true).isEmpty)
    }

    @Test("Gerät-Anfrage: Mail ohne Gesundheitsdaten, mit Gerätename")
    @MainActor func mail() throws {
        let url = try #require(GeraetAnfragenKnopf.mail(geraet: "Garmin Forerunner 265"))
        #expect(url.scheme == "mailto")
        let text = url.absoluteString.removingPercentEncoding ?? ""
        #expect(text.contains("Garmin Forerunner 265"))
        #expect(!text.contains("kcal"))
    }
}

/// F30: gespieltes Gerätemodell, erst „lädt“ (kein Modell), dann „bereit“.
private final class GespielteModellLage: @unchecked Sendable {
    private let sperre = NSLock()
    private var _zustand: ModellZustand = .laedt
    var zustand: ModellZustand {
        get { sperre.withLock { _zustand } }
        set { sperre.withLock { _zustand = newValue } }
    }
    func modell() -> (any EssensModell)? { zustand == .bereit ? ReisModell() : nil }
}

/// Erkennt auf jedem Foto 200 g Reis.
private struct ReisModell: EssensModell {
    var name = "Testmodell"
    func bestandteile(jpeg: Data, notiz: String?, text: [String], art: Art) async -> ModellErkennung? {
        ModellErkennung(beschreibung: "Teller mit Reis", bestandteile: [ErkannterBestandteil(name: "Reis", menge: 200)])
    }
    func etikett(text: [String]) async -> EtikettAblesung? { nil }
}

/// Erkennt auf jedem Foto einen Becher Mayonnaise (F47).
private struct MajoModell: EssensModell {
    var name = "Testmodell"
    func bestandteile(jpeg: Data, notiz: String?, text: [String], art: Art) async -> ModellErkennung? {
        ModellErkennung(beschreibung: "Becher Mayonnaise", bestandteile: [ErkannterBestandteil(name: "Mayonnaise", menge: 40)])
    }
    func etikett(text: [String]) async -> EtikettAblesung? { nil }
}

@MainActor
@Suite("Consumer-Ablauf: Modell lädt noch (F30)")
struct ModellLaedtTests {
    @Test("Foto ausgewertet, während das Modell lud: wird neu ausgewertet, sobald es bereit ist, danach nicht mehr")
    func nachLadenNeuAuswerten() async throws {
        let tmp = TempOrdner()
        let d = try #require(UserDefaults(suiteName: "scotty.f30.\(UUID().uuidString)"))
        let einstellungen = Einstellungen(speicher: d)
        einstellungen.erinnerungenAn = false
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: einstellungen)
        let lage = GespielteModellLage()
        k.essensModell = { lage.modell() }
        let e = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: false)

        // 1. Modell lädt: „Unbekannt“, ohne Modell ausgewertet.
        await k.consumerLauf()
        let vorher = try #require(k.gelesenAuswertung(e.id))
        #expect(vorher.modell.hasPrefix(EssensAuswertung.ohneModell))
        #expect(vorher.posten.map(\.name) == ["Unbekannt"])
        #expect(vorher.beschreibung.hasPrefix("Ohne Sprachmodell nicht erkannt"))

        // 2. Lädt immer noch: nichts Neues.
        await k.consumerLauf()
        #expect(k.gelesenAuswertung(e.id) == vorher)

        // 3. Modell bereit: dasselbe Foto wird mit Modell ausgewertet (Gerätetest 1.12.: blieb „Unbekannt“).
        lage.zustand = .bereit
        await k.consumerLauf()
        let nachher = try #require(k.gelesenAuswertung(e.id))
        #expect(nachher.modell.hasPrefix("Testmodell"))
        #expect(!nachher.posten.contains { $0.name == "Unbekannt" })
        #expect(nachher.posten.contains { $0.name.contains("Reis") })
        #expect(nachher.revision == e.revision)

        // 4. Danach bleibt es (keine Schleife).
        await k.consumerLauf()
        #expect(k.gelesenAuswertung(e.id) == nachher)
    }

    @Test("Text-Einträge und bestätigte Mengen gelten nicht als „ohne Modell ausgewertet“")
    func nurFotos() throws {
        let text = Eintrag(aufgenommen: Testzeit.jetzt, artVermutung: .essen, mitFoto: false)
        let foto = Eintrag(aufgenommen: Testzeit.jetzt, artVermutung: .essen, mitFoto: true)
        let a = GeraetAuswertung(eintragId: foto.id, revision: 1, art: .essen, weg: .keiner, posten: [],
                                 sicherheit: "niedrig", beschreibung: "", modell: "ohne Modell · k10", sekunden: 3)
        #expect(ScottyKern.ohneModellAusgewertet(a, foto))
        #expect(!ScottyKern.ohneModellAusgewertet(a, text))
        var mitModell = a
        mitModell.modell = "SystemLanguageModel iOS 27.2 · k10"
        #expect(!ScottyKern.ohneModellAusgewertet(mitModell, foto))
    }
}
