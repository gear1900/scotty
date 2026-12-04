import Foundation
import Testing
@testable import Scotty

/// Vertrag 1.20: Muskeln, Hinweise und typische Fehler je Katalog-Übung.
@MainActor
@Suite("Übungsinfo aus dem Katalog")
struct UebungInfoTests {
    @Test("Katalog-Übung liest die neuen Felder; fehlen sie, bleibt alles wie vor 1.20")
    func lesen() throws {
        let voll = """
        {"uebung": "Bankdrücken", "muskelgruppe": "Brust", "muskeln_haupt": ["brust"],
         "muskeln_neben": ["trizeps", "schultern"], "muskel_hinweis": "Hinweis",
         "tipps": ["Schulterblätter zusammen"], "fehler": ["Abprallen"]}
        """
        let k = try JSONDecoder().decode(KatalogUebung.self, from: Data(voll.utf8))
        #expect(k.muskelnHaupt == ["brust"] && k.muskelnNeben == ["trizeps", "schultern"])
        #expect(k.muskelHinweis == "Hinweis" && k.tipps == ["Schulterblätter zusammen"] && k.fehler == ["Abprallen"])
        // Hin und zurück bleibt gleich.
        #expect(try JSONDecoder().decode(KatalogUebung.self, from: JSONEncoder().encode(k)) == k)

        let alt = try JSONDecoder().decode(KatalogUebung.self, from: Data(#"{"uebung": "Bankdrücken"}"#.utf8))
        #expect(alt.muskelnHaupt == nil && alt.muskelnNeben == nil && alt.muskelHinweis == nil)
        #expect(alt.tipps.isEmpty && alt.fehler.isEmpty)
        // Falscher Typ wirft nicht, das Feld gilt als nicht vorhanden.
        let schief = try JSONDecoder().decode(KatalogUebung.self,
                                              from: Data(#"{"uebung": "X", "muskeln_haupt": "brust", "tipps": 3}"#.utf8))
        #expect(schief.muskelnHaupt == nil && schief.tipps.isEmpty)
    }

    @Test("Animation: der Katalog nennt den Film, die App bringt ihn hell und dunkel mit; sonst Platzhalter")
    func film() throws {
        let k = try JSONDecoder().decode(KatalogUebung.self, from: Data(#"{"uebung": "Latziehen", "film": "latzug"}"#.utf8))
        #expect(k.film == "latzug")
        #expect(try JSONDecoder().decode(KatalogUebung.self, from: JSONEncoder().encode(k)).film == "latzug")
        for name in ["bankdruecken", "klimmzug", "kniebeuge", "latzug"] {
            let dunkel = try #require(UebungsFilme.datei(name, hell: false))
            let hell = try #require(UebungsFilme.datei(name, hell: true))
            #expect(dunkel.lastPathComponent == "\(name).mp4" && hell.lastPathComponent == "\(name)-hell.mp4")
        }
        // Kein Film genannt, unbekannter Film oder ein Name mit Pfadzeichen: keine Datei, also Platzhalter.
        #expect(UebungsFilme.datei(nil, hell: false) == nil && UebungsFilme.datei("", hell: true) == nil)
        #expect(UebungsFilme.datei("gibtsnicht", hell: false) == nil)
        #expect(UebungsFilme.datei("../latzug", hell: false) == nil)
    }

    @Test("Muskel-Schlüssel des Vertrags: alle Muskeln hin und zurück, Unbekanntes fällt weg")
    func schluessel() {
        for m in Muskel.allCases { #expect(Muskel(schluessel: m.schluessel) == m) }
        #expect(Muskel(schluessel: "oberer_ruecken") == .obererRuecken)
        #expect(Muskel(schluessel: " Unterer_Ruecken ") == .untererRuecken)
        #expect(Muskel(schluessel: "hueftbeuger") == nil)
        #expect(Muskel.allCases.count == 17)
        // Vertrag 1.21: Schulter in drei Teilen; der alte Schlüssel meint alle drei.
        #expect(Muskel.aus(schluessel: "schulter_seite") == [.schulterSeite])
        #expect(Muskel.aus(schluessel: "schultern") == [.schulterVorn, .schulterSeite, .schulterHinten])
        #expect(Muskel.aus(schluessel: "adduktoren") == [.adduktoren] && Muskel.aus(schluessel: "armbeuger") == [.armbeuger])
        #expect(Muskel.aus(schluessel: "quatsch").isEmpty)
    }

    @Test("Zuordnung: der Katalog gilt vor dem Namen; ohne Angabe wird am Namen erkannt")
    func zuordnung() {
        // Bankdips: am Namen „dips“ wären Brust und Trizeps Hauptmuskeln, der Katalog sagt Trizeps.
        let dips = KatalogUebung(uebung: "Dips sitzend", muskelgruppe: "Arme", muskelnHaupt: ["trizeps"],
                                 muskelnNeben: ["schulter_vorn", "brust", "trizeps", "quatsch"])
        let z = MuskelRechnung.zuordnung(uebung: "Dips sitzend", katalog: dips)
        #expect(z == MuskelZuordnung(haupt: [.trizeps], neben: [.schulterVorn, .brust], ausKatalog: true))

        let ohne = MuskelRechnung.zuordnung(uebung: "Dips sitzend", katalog: KatalogUebung(uebung: "Dips sitzend"))
        #expect(ohne.haupt == [.brust, .trizeps] && !ohne.ausKatalog)
        // Ausdrücklich leer (Dehnen) ist eine Angabe: keine Muskeln, kein Rückfall auf die Gruppe.
        let dehnen = KatalogUebung(uebung: "Mobility", muskelgruppe: "Beine", muskelnHaupt: [], muskelnNeben: [])
        #expect(MuskelRechnung.zuordnung(uebung: "Mobility", katalog: dehnen).leer)
        // Am Namen erkannt: Seitheben trifft nur die seitliche Schulter, die Adduktoren-Maschine die Innenseite.
        #expect(MuskelRechnung.muskeln(uebung: "Seitheben Kabel", gruppe: "Schultern").haupt == [.schulterSeite])
        #expect(MuskelRechnung.muskeln(uebung: "Face Pulls", gruppe: "Schultern").haupt == [.schulterHinten, .obererRuecken])
        #expect(MuskelRechnung.muskeln(uebung: "Adduktoren", gruppe: "Beine").haupt == [.adduktoren])
        #expect(MuskelRechnung.muskeln(uebung: "Etwas Neues", gruppe: "Schultern").haupt == Muskel.schultern)
        // Ohne Katalog-Eintrag: grobe Gruppe.
        #expect(MuskelRechnung.zuordnung(uebung: "Etwas Neues", katalog: nil, gruppe: "Bauch").haupt == [.bauch])
    }

    @Test("Erholungskarte und Regelmäßigkeit rechnen mit den Muskeln des Katalogs")
    func karte() {
        let jetzt = GesundheitTests.zeit(21, 12, 0)
        let kal = GesundheitTests.berlin
        let einheit = Einheit(datum: "2026-11-21", titel: nil, uebungen: [
            EinheitsUebung(uebung: "Dips sitzend", saetze: Array(repeating: Satz(gewichtKg: 0, wiederholungen: 8), count: 4))])
        var training = TrainingsStand(einheiten: [einheit], katalog: [KatalogUebung(uebung: "Dips sitzend", muskelgruppe: "Arme")])

        // Ohne Angabe im Katalog wie bisher: Brust ist Hauptmuskel und damit frisch.
        var staende = MuskelRechnung.staende(einheiten: training.einheiten, gruppeVon: MuskelRechnung.gruppen(training),
                                             katalogMuskeln: MuskelRechnung.katalogMuskeln(training), jetzt: jetzt, kalender: kal)
        #expect(staende.first { $0.muskel == .brust }?.zustand == .frisch)

        training.katalog[0].muskelnHaupt = ["trizeps"]
        training.katalog[0].muskelnNeben = ["brust", "schulter_vorn"]
        let k = MuskelRechnung.katalogMuskeln(training)
        staende = MuskelRechnung.staende(einheiten: training.einheiten, gruppeVon: MuskelRechnung.gruppen(training),
                                         katalogMuskeln: k, jetzt: jetzt, kalender: kal)
        #expect(staende.first { $0.muskel == .trizeps }?.zustand == .frisch)
        #expect(staende.first { $0.muskel == .trizeps }?.saetzeWoche == 4)
        #expect(staende.first { $0.muskel == .brust }?.zustand == .erholtSich)   // nur mitgearbeitet
        #expect(staende.first { $0.muskel == .brust }?.saetzeWoche == 0)
        #expect(staende.first { $0.muskel == .bizeps }?.zustand == .bereit)

        let regeln = MuskelRechnung.regelmaessigkeit(einheiten: training.einheiten, gruppeVon: MuskelRechnung.gruppen(training),
                                                     katalogMuskeln: k, jetzt: jetzt, kalender: kal)
        #expect(regeln.first { $0.muskel == .trizeps }?.saetzeJeWoche == 4)
        #expect(regeln.first { $0.muskel == .brust }?.saetzeJeWoche == 2)        // mitgearbeitet zählt halb
    }
}
