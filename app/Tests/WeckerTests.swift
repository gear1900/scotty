import Foundation
import Testing
@testable import Scotty

/// Vertrag 1.24: Wecker planen und festhalten, ob man vom Wecker oder von selbst aufgewacht ist.
@MainActor
@Suite("Wecker")
struct WeckerTests {
    let k: Calendar = {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return k
    }()

    func zeit(_ tag: Int, _ stunde: Int, _ minute: Int) -> Date {
        k.date(from: DateComponents(year: 2026, month: 11, day: tag, hour: stunde, minute: minute))!
    }

    /// Mo, Mi, Fr um 06:00 (der 23.11.2026 ist ein Montag).
    let training = Wecker(minuten: 6 * 60, tage: [2, 4, 6], name: "Training")

    @Test("Der nächste Wecker: heute, wenn die Zeit noch kommt, sonst der nächste passende Tag")
    func naechster() {
        #expect(WeckerRechnung.naechster([training], jetzt: zeit(23, 5, 0), kalender: k)?.zeit == zeit(23, 6, 0))
        #expect(WeckerRechnung.naechster([training], jetzt: zeit(23, 6, 1), kalender: k)?.zeit == zeit(25, 6, 0))
        #expect(WeckerRechnung.naechster([training], jetzt: zeit(27, 20, 0), kalender: k)?.zeit == zeit(30, 6, 0))
        var aus = training
        aus.an = false
        #expect(WeckerRechnung.naechster([aus], jetzt: zeit(23, 5, 0), kalender: k) == nil)
        // Zwei Wecker: der frühere gewinnt.
        let spaet = Wecker(minuten: 9 * 60, tage: [3])
        #expect(WeckerRechnung.naechster([spaet, training], jetzt: zeit(23, 12, 0), kalender: k)?.wecker.id == spaet.id)
    }

    @Test("Beim Öffnen: Wecker nachziehen nur außerhalb der Demo; geklingelte einmalige gehen aus (B10)")
    func abgleich() {
        let einmal = Wecker(minuten: 7 * 60, tage: [])
        #expect(!WeckerRechnung.sollAbgleichen(demo: true, wecker: [training], gestellt: 1, erlaubt: true))
        #expect(WeckerRechnung.sollAbgleichen(demo: false, wecker: [training], gestellt: 0, erlaubt: false))
        #expect(WeckerRechnung.sollAbgleichen(demo: false, wecker: [], gestellt: 2, erlaubt: false))
        #expect(WeckerRechnung.sollAbgleichen(demo: false, wecker: [], gestellt: 0, erlaubt: true))
        #expect(!WeckerRechnung.sollAbgleichen(demo: false, wecker: [], gestellt: 0, erlaubt: false))
        let nachher = WeckerRechnung.nachAbgleich([training, einmal], erledigt: [einmal.id])
        #expect(nachher.map(\.id) == [training.id, einmal.id] && nachher.map(\.an) == [true, false])
        #expect(WeckerRechnung.nachAbgleich([training, einmal], erledigt: []) == [training, einmal])
    }

    @Test("Einmalig: am nächsten Morgen, an dem die Uhrzeit noch nicht vorbei ist")
    func einmalig() {
        let w = Wecker(minuten: 7 * 60, tage: [])
        #expect(WeckerRechnung.naechster([w], jetzt: zeit(23, 6, 0), kalender: k)?.zeit == zeit(23, 7, 0))
        #expect(WeckerRechnung.naechster([w], jetzt: zeit(23, 22, 0), kalender: k)?.zeit == zeit(24, 7, 0))
        #expect(w.tageText == "Einmalig")
    }

    @Test("Weckzeit eines Tages: nur eingeschaltete Wecker dieses Wochentags, der früheste zählt")
    func weckzeit() {
        #expect(WeckerRechnung.weckzeit(am: zeit(23, 12, 0), wecker: [training], kalender: k) == zeit(23, 6, 0))
        #expect(WeckerRechnung.weckzeit(am: zeit(24, 12, 0), wecker: [training], kalender: k) == nil)
        let frueher = Wecker(minuten: 5 * 60 + 30, tage: [2])
        #expect(WeckerRechnung.weckzeit(am: zeit(23, 12, 0), wecker: [training, frueher], kalender: k) == zeit(23, 5, 30))
    }

    @Test("Wecker oder von selbst")
    func aufwachart() {
        let w = zeit(23, 6, 0)
        #expect(WeckerRechnung.aufwachart(aufgewacht: zeit(23, 5, 30), weckzeit: w) == .selbst)
        #expect(WeckerRechnung.aufwachart(aufgewacht: zeit(23, 5, 57), weckzeit: w) == .wecker)   // innerhalb der Toleranz
        #expect(WeckerRechnung.aufwachart(aufgewacht: zeit(23, 6, 2), weckzeit: w) == .wecker)
        #expect(WeckerRechnung.aufwachart(aufgewacht: zeit(23, 7, 10), weckzeit: w) == .weitergeschlafen)
        #expect(WeckerRechnung.aufwachart(aufgewacht: zeit(24, 8, 0), weckzeit: nil) == .selbst)
    }

    @Test("Frische Nächte werden einmal festgehalten und später nicht neu gerechnet")
    func nachtragen() {
        let d = UserDefaults(suiteName: "wecker-test-\(UUID().uuidString)")!
        let s = WeckerSpeicher(speicher: d)
        s.wecker = [training]
        var montag = BandTag(datum: "2026-11-23")
        montag.schlafMin = 420
        montag.schlafBis = zeit(23, 6, 1)
        var alt = BandTag(datum: "2026-11-18")
        alt.schlafMin = 400
        alt.schlafBis = zeit(18, 6, 0)
        #expect(s.nachtragen(band: [alt, montag], jetzt: zeit(23, 9, 0), kalender: k))
        #expect(s.naechte.count == 1)                       // die alte Nacht bleibt ohne Eintrag
        #expect(s.nacht("2026-11-23")?.art == .wecker)
        #expect(s.nacht("2026-11-23")?.weckzeit == zeit(23, 6, 0))
        // Wecker danach geändert: die festgehaltene Nacht bleibt, wie sie war.
        s.wecker = []
        #expect(!s.nachtragen(band: [montag], jetzt: zeit(23, 10, 0), kalender: k))
        #expect(s.nacht("2026-11-23")?.art == .wecker)
        // Übersteht einen Neustart.
        #expect(WeckerSpeicher(speicher: d).naechte == s.naechte)
    }

    @Test("Texte und Hilfsrechnungen")
    func texte() {
        #expect(training.uhrzeit == "06:00" && training.tageText == "Mo, Mi, Fr")
        #expect(Wecker(minuten: 0, tage: [2, 3, 4, 5, 6]).tageText == "Werktags")
        #expect(Wecker(minuten: 0, tage: [1, 2, 3, 4, 5, 6, 7]).tageText == "Jeden Tag")
        #expect(WeckerRechnung.inText(von: zeit(23, 20, 48), bis: zeit(24, 6, 0)) == "in 9 h 12 min")
        #expect(WeckerRechnung.inText(von: zeit(23, 5, 25), bis: zeit(23, 6, 0)) == "in 35 min")
        #expect(WeckerRechnung.bettzeit(weckzeit: zeit(24, 6, 0), bedarfMin: 450) == zeit(23, 22, 30))
        #expect(WeckerPlaner.wochentage([2, 4, 6]) == [.monday, .wednesday, .friday])
    }
}
