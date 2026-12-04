import Foundation
import HealthKit
import Testing
@testable import Scotty

/// F12 (Entscheid 2.12.): Workouts einer Uhr ändern das Muskelbild nur bei eindeutigen Arten (Laufen, Radfahren, Rudern,
/// Schwimmen); Krafttraining ohne Sätze bleibt ohne Muskeln. Feste Uhr: Montag, 30.11.2026, 14:30, Berlin.
@Suite("Muskeln aus Uhr-Workouts")
struct UhrMuskelTests {
    let k = Testzeit.kalender
    let jetzt = Testzeit.jetzt

    func uhr(_ art: String, um uhrzeit: String = "18:00", minuten: Int = 45, quelle: String? = "Apple Watch")
        -> EinheitsUebung {
        EinheitsUebung(uebung: art, saetze: [], uhrzeit: uhrzeit, dauerMin: minuten, quelle: quelle)
    }

    func staende(_ uebungen: [EinheitsUebung], tag: String = "2026-11-29") -> [Muskel: MuskelStand] {
        let s = MuskelRechnung.staende(einheiten: [Einheit(datum: tag, titel: "Uhr", uebungen: uebungen)], gruppeVon: [:],
                                       jetzt: jetzt, kalender: k)
        return Dictionary(uniqueKeysWithValues: s.map { ($0.muskel, $0) })
    }

    func veraendert(_ s: [Muskel: MuskelStand]) -> Set<Muskel> {
        Set(s.values.filter { $0.zustand != .bereit }.map(\.muskel))
    }

    @Test("Laufen gestern: Oberschenkel vorn und Waden frisch, hinten und Po erholen sich; Sätze zählen keine")
    func laufen() {
        let s = staende([uhr("Laufen")])
        #expect(s[.quadrizeps]?.zustand == .frisch && s[.waden]?.zustand == .frisch)
        #expect(s[.beinbeuger]?.zustand == .erholtSich && s[.gesaess]?.zustand == .erholtSich)
        #expect(veraendert(s) == [.quadrizeps, .waden, .beinbeuger, .gesaess])
        // Ab dem Ende des Laufs (18:45), nicht ab dem eigenen Trainingsbeginn am Morgen.
        #expect(s[.quadrizeps]?.zuletzt == Testzeit.um("2026-11-29 18:45"))
        #expect(s.values.allSatisfy { $0.saetzeWoche == 0 })
        // Nach 72 Stunden (Lauf vor vier Tagen) ist alles wieder bereit.
        #expect(staende([uhr("Laufen")], tag: "2026-11-27")[.quadrizeps]?.zustand == .erholtSich)
        #expect(veraendert(staende([uhr("Laufen")], tag: "2026-11-26")).isEmpty)
    }

    @Test("Radfahren, Rudern, Schwimmen haben feste Muskeln; ein zweiter Lauf am Tag zählt auch")
    func andereArten() {
        #expect(veraendert(staende([uhr("Radfahren")])) == [.quadrizeps, .gesaess, .beinbeuger, .waden])
        #expect(staende([uhr("Rudern")])[.lat]?.zustand == .frisch)
        #expect(staende([uhr("Schwimmen")])[.schulterSeite]?.zustand == .frisch)
        #expect(staende([uhr("Laufen (2)")])[.waden]?.zustand == .frisch)
    }

    @Test("Ohne Muskeln: Krafttraining, unklare Arten, kurze Workouts, Übungen ohne Uhr, Workouts erst später heute")
    func ohneMuskeln() {
        for art in ["Krafttraining", "HIIT", "Zirkeltraining", "Yoga", "Gehen", "Wandern", "Ausdauer", "Tanzen"] {
            #expect(veraendert(staende([uhr(art)])).isEmpty, "\(art)")
        }
        #expect(veraendert(staende([uhr("Radfahren", minuten: 15)])).isEmpty)
        #expect(veraendert(staende([uhr("Laufen", minuten: 0)])).isEmpty)
        // „Laufen“ als eigene Übung in Scotty ohne Sätze (keine Uhr): unverändert ohne Muskeln.
        #expect(veraendert(staende([uhr("Laufen", quelle: nil)])).isEmpty)
        // Heute um 17 Uhr ist noch nicht passiert (jetzt 14:30).
        #expect(veraendert(staende([uhr("Laufen", um: "17:00")], tag: "2026-11-30")).isEmpty)
        #expect(veraendert(staende([uhr("Laufen", um: "12:00", minuten: 30)], tag: "2026-11-30")) == [.quadrizeps, .waden,
                                                                                                        .beinbeuger, .gesaess])
    }

    @Test("Grenze 20 Minuten mit der genauen Dauer: 19:59 zählt nicht, 20:00 schon (Entscheid 4.12.)")
    func grenze() throws {
        func ueber(_ sekunden: TimeInterval) -> [Muskel: MuskelStand] {
            let von = Testzeit.um("2026-11-29 18:00")
            let w = UhrTraining(von: von, bis: von.addingTimeInterval(sekunden), art: "Radfahren", quelle: "Apple Watch",
                                quelleKennung: "com.apple.health")
            let e = UhrRechnung.einheiten([], mit: [w], ab: "2026-11-01", tag: { VertragsZeit.tagText($0, kalender: k) },
                                          uhrzeit: { Formate.uhrzeit($0) })
            let s = MuskelRechnung.staende(einheiten: e, gruppeVon: [:], jetzt: jetzt, kalender: k)
            return Dictionary(uniqueKeysWithValues: s.map { ($0.muskel, $0) })
        }
        // 19:59 steht gerundet als 20 min im Tagebuch, zählt fürs Muskelbild aber nicht.
        let knapp = UhrTraining(von: jetzt, bis: jetzt.addingTimeInterval(19 * 60 + 59), art: "Radfahren", quelle: "",
                                quelleKennung: "")
        #expect(knapp.dauerMin == 20 && knapp.dauerSek == 1199)
        #expect(veraendert(ueber(19 * 60 + 59)).isEmpty)
        #expect(ueber(20 * 60)[.quadrizeps]?.zustand == .frisch)
        // Ältere Stände ohne `dauer_sek`: die Minuten zählen.
        #expect(MuskelRechnung.uhrMuskeln(uhr("Radfahren", minuten: 20)) != nil)
        #expect(MuskelRechnung.uhrMuskeln(uhr("Radfahren", minuten: 19)) == nil)
        // `dauer_sek` steht im Stand (Vertrag 1.32) und wird gelesen; fehlt es, bleibt es leer.
        let u = EinheitsUebung(uebung: "Radfahren", saetze: [], uhrzeit: "18:00", dauerMin: 20, quelle: "Apple Watch",
                               dauerSek: 1199)
        let json = try JSONFormat.kodierer(.vertrag).encode(u)
        #expect(String(decoding: json, as: UTF8.self).contains("\"dauer_sek\" : 1199"))
        #expect(try JSONFormat.dekodierer(.vertrag).decode(EinheitsUebung.self, from: json) == u)
        let alt = Data(#"{"uebung":"Radfahren","saetze":[],"dauer_min":20,"quelle":"Apple Watch"}"#.utf8)
        #expect(try JSONFormat.dekodierer(.vertrag).decode(EinheitsUebung.self, from: alt).dauerSek == nil)
    }

    @Test("Die Tabelle passt zu den Namen, die Scotty aus Apple Health liest")
    func namen() {
        let eindeutig: [HKWorkoutActivityType] = [.running, .cycling, .rowing, .swimming]
        #expect(Set(eindeutig.map(HealthKitQuelle.artText)) == Set(MuskelRechnung.uhrArten.keys))
        #expect(MuskelRechnung.uhrArten[HealthKitQuelle.artText(.traditionalStrengthTraining)] == nil)
        #expect(MuskelRechnung.uhrArten[HealthKitQuelle.artText(.functionalStrengthTraining)] == nil)
    }

    @Test("Regelmäßigkeit zählt weiter nur Sätze")
    func regelmaessigkeit() {
        let r = MuskelRechnung.regelmaessigkeit(einheiten: [Einheit(datum: "2026-11-29", titel: "Uhr", uebungen: [uhr("Laufen")])],
                                                gruppeVon: [:], jetzt: jetzt, kalender: k)
        #expect(r.allSatisfy { $0.stufe == .garNicht })
    }
}
