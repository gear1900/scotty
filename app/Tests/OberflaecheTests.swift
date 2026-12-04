import Foundation
import Testing
@testable import Scotty

@MainActor
@Suite("Navigation und Intents", .serialized)
struct NavigationTests {
    let jetzt = Date(timeIntervalSince1970: 1_795_000_000)

    func eintrag(_ art: Art, vorMinuten: Double, geloescht: Bool = false) -> Eintrag {
        let t = jetzt.addingTimeInterval(-vorMinuten * 60)
        return Eintrag(aufgenommen: t, geaendert: t, artVermutung: art, artQuelle: .geraet, notiz: "", imStudio: nil,
                       training: nil, geloescht: geloescht)
    }

    func kern(_ tmp: TempOrdner) throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.navtest.\(UUID().uuidString)"))
        return ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: Einstellungen(speicher: d))
    }

    @Test("Kamera und Übersicht")
    func einfacheZiele() {
        #expect(Navigation.aufloesen(.kamera, eintraege: []) == .init(bildschirm: .kamera))
        let u = Navigation.aufloesen(.uebersicht(.training), eintraege: [])
        #expect(u.bildschirm == .uebersicht && u.bereich == .training && u.blatt == nil)
    }

    @Test("Letztes Foto kommentieren: neuestes Foto, sonst Hinweis")
    func letztesFoto() {
        let neu = eintrag(.essen, vorMinuten: 5)
        let alt = eintrag(.training, vorMinuten: 60)
        let a = Navigation.aufloesen(.notizZumLetztenFoto, eintraege: [neu, alt], jetzt: jetzt)
        #expect(a.bildschirm == .kamera && a.blatt == .notiz(neu.id) && a.hinweis == nil)

        let zuAlt = eintrag(.essen, vorMinuten: 13 * 60)
        let b = Navigation.aufloesen(.notizZumLetztenFoto, eintraege: [zuAlt], jetzt: jetzt)
        #expect(b.blatt == nil && b.hinweis != nil && b.bildschirm == .kamera)
    }

    @Test("Sätze eintragen: neuestes Trainingsfoto, auch wenn danach etwas anderes kam")
    func letztesTraining() {
        let getraenk = eintrag(.getraenk, vorMinuten: 2)
        let training = eintrag(.training, vorMinuten: 20)
        let a = Navigation.aufloesen(.saetzeZumLetztenTraining, eintraege: [getraenk, training], jetzt: jetzt)
        #expect(a.blatt == .saetze(training.id))

        let geloescht = eintrag(.training, vorMinuten: 1, geloescht: true)
        let b = Navigation.aufloesen(.saetzeZumLetztenTraining, eintraege: [geloescht, getraenk], jetzt: jetzt)
        #expect(b.blatt == nil && b.hinweis?.contains("Trainingsfoto") == true)
    }

    @Test("Eingabe zu einem Eintrag: Training → Sätze, sonst Notiz")
    func eingabe() {
        let t = eintrag(.training, vorMinuten: 1)
        let e = eintrag(.essen, vorMinuten: 1)
        #expect(Navigation.aufloesen(.eingabe(t.id), eintraege: [t, e]).blatt == .saetze(t.id))
        #expect(Navigation.aufloesen(.eingabe(e.id), eintraege: [t, e]).blatt == .notiz(e.id))
    }

    @Test("Kaltstart: Anfrage wartet auf den Kern; laufende App: sofort")
    func kaltstart() throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        let e = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.training), art: .training, imStudio: nil)

        let nav = Navigation()
        nav.anfordern(.saetzeZumLetztenTraining)
        #expect(nav.offeneAnfrage == .saetzeZumLetztenTraining && nav.blatt == nil)
        nav.verbinde(k)
        #expect(nav.offeneAnfrage == nil && nav.blatt == .saetze(e.id) && nav.bildschirm == .kamera)

        nav.anfordern(.uebersicht(nil))
        #expect(nav.bildschirm == .uebersicht && nav.blatt == nil && nav.uebersichtBereich == .heute)
        nav.anfordern(.notizZumLetztenFoto)
        #expect(nav.bildschirm == .kamera && nav.blatt == .notiz(e.id))
    }

    @Test("Start über das App-Symbol landet auf „Heute“; aus dem Hintergrund zurück ebenso, außer eine Eingabe läuft")
    func startAufHeute() throws {
        let tmp = TempOrdner()
        let k = try kern(tmp)
        let e = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        let nav = Navigation()
        nav.verbinde(k)
        #expect(nav.bildschirm == .uebersicht && nav.uebersichtBereich == .heute)

        nav.anfordern(.kamera)
        nav.uebersichtBereich = .koerper
        nav.inDenHintergrund()
        #expect(nav.bildschirm == .uebersicht && nav.uebersichtBereich == .heute)

        // Offene Notiz: Die Kamera mit dem Blatt bleibt stehen.
        nav.anfordern(.notiz(e.id))
        nav.inDenHintergrund()
        #expect(nav.bildschirm == .kamera && nav.blatt == .notiz(e.id))
    }

    @Test("App-Intents setzen den gemeinsamen Zustand")
    func intents() async throws {
        let nav = Navigation.shared
        let tmp = TempOrdner()
        let k = try kern(tmp)
        let e = try k.speicher.anlegen(jpeg: Beispielfotos.jpeg(.essen), art: .essen, imStudio: nil)
        nav.verbinde(k)

        _ = try await UebersichtOeffnenIntent().perform()
        #expect(nav.bildschirm == .uebersicht)
        _ = try await LetztesFotoKommentierenIntent().perform()
        #expect(nav.bildschirm == .kamera && nav.blatt == .notiz(e.id))
        _ = try await SaetzeEintragenIntent().perform()
        #expect(nav.blatt == nil && nav.hinweis != nil)
        _ = try await FotoAufnehmenIntent().perform()
        #expect(nav.bildschirm == .kamera && nav.blatt == nil && nav.hinweis == nil)

        #expect(ScottyKurzbefehle.appShortcuts.count == 7)
    }
}

@Suite("Formate (Oberfläche)")
struct FormateTests {
    @Test("Sätze in Klartext")
    func saetze() {
        #expect(Formate.saetze(Array(repeating: Satz(gewichtKg: 52.5, wiederholungen: 8), count: 5)) == "5 × 8 mit 52,5 kg")
        #expect(Formate.saetze(Array(repeating: Satz(gewichtKg: 0, wiederholungen: 10), count: 3)) == "3 × 10 mit Körpergewicht")
        #expect(Formate.saetze([Satz(gewichtKg: 55, wiederholungen: 6), Satz(gewichtKg: 50, wiederholungen: 8)])
                == "2 Sätze, bis 55 kg")
        #expect(Formate.saetze([]) == "Keine Sätze")
    }

    @Test("Zeitabstand ohne Abkürzungen")
    func vorZeit() {
        let t = Date(timeIntervalSince1970: 1_795_000_000)
        #expect(Formate.vorZeit(t, jetzt: t.addingTimeInterval(20)) == "gerade eben")
        #expect(Formate.vorZeit(t, jetzt: t.addingTimeInterval(61)) == "vor 1 Minute")
        #expect(Formate.vorZeit(t, jetzt: t.addingTimeInterval(12 * 60)) == "vor 12 Minuten")
        #expect(Formate.vorZeit(t, jetzt: t.addingTimeInterval(2 * 3600 + 5)) == "vor 2 Stunden")
    }

    @Test("Tage und Zeitpunkte: lang, kurz, Tag und Monat, mitten im Satz (B10: seit 4.2 im Kern)")
    func tage() {
        let t = Testzeit.um("2026-11-18 18:10")   // ein Mittwoch
        #expect(Formate.uhrzeit(t) == "18:10")
        #expect(Formate.tagLang(t) == "Mittwoch, 18. November")
        #expect(Formate.tagKurz(t) == "Mi. 18.11.")
        #expect(Formate.tagMonat(t) == "18. Nov.")
        #expect(Formate.imSatz(t) == "Mi. 18.11. um 18:10")
        #expect(Formate.zeitpunkt(t, jetzt: Testzeit.jetzt) == "Mi. 18.11., 18:10")
        #expect(Formate.zeitpunkt(Testzeit.um("2026-11-29 21:58"), jetzt: Testzeit.jetzt) == "Gestern, 21:58")
        // `imSatz` nimmt „heute“ von der Kern-Uhr (im Mitternachtslauf 23:59 bzw. 00:01).
        #expect(Formate.imSatz(Zeitgeber.jetzt).hasPrefix("heute um "))
        #expect(Formate.imSatz(Zeitgeber.jetzt.addingTimeInterval(-86_400)).hasPrefix("gestern um "))
    }

    @MainActor
    @Test("Knopf zum Eintrag: Notiz, Sätze eintragen, Sätze ändern")
    func knopf() {
        let t = Testzeit.jetzt
        var e = Eintrag(aufgenommen: t, geaendert: t, artVermutung: .essen, artQuelle: .geraet, notiz: "", imStudio: nil,
                        training: nil, geloescht: false)
        #expect(EingabeKnopf.titel(fuer: e) == "Notiz")
        e.notiz = "lecker"
        #expect(EingabeKnopf.titel(fuer: e) == "Notiz ändern")
        e.artVermutung = .training
        #expect(EingabeKnopf.titel(fuer: e) == "Sätze eintragen")
        // A7: weniger als 5 Sätze → „Sätze ergänzen (n)“, ab 5 „Sätze ändern“.
        e.training = TrainingsAngabe(uebung: "Dips", uebungQuelle: .nutzer, saetze: [Satz(gewichtKg: 0, wiederholungen: 10)])
        #expect(EingabeKnopf.titel(fuer: e) == "Sätze ergänzen (1)")
        e.training = TrainingsAngabe(uebung: nil, uebungQuelle: .offen,
                                     saetze: Array(repeating: Satz(gewichtKg: nil, wiederholungen: 10), count: 5))
        #expect(EingabeKnopf.titel(fuer: e) == "Sätze ändern")
    }
}
