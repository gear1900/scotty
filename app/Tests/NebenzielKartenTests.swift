import Foundation
import Testing
@testable import Scotty

/// Karten zu „Besser schlafen“ und „Mehr Energie“ im Wochenrückblick (Woche 16. bis 22. November 2026).
@Suite("Wochenrückblick: Nebenziele")
struct NebenzielKartenTests {
    let k: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    func zeit(_ text: String, _ h: Int = 12, _ m: Int = 0) -> Date {
        let d = VertragsZeit.tag(text, zone: k.timeZone)!
        return k.date(bySettingHour: h, minute: m, second: 0, of: d)!
    }

    /// Nacht, die am Morgen von `datum` endet; eingeschlafen am Abend davor (oder nach Mitternacht am selben Tag).
    func nacht(_ datum: String, _ minuten: Int, ein: (Int, Int)? = nil) -> BandTag {
        var b = BandTag(datum: datum)
        b.schlafMin = minuten
        if let (h, m) = ein {
            let tag = h < 12 ? datum : VertragsZeit.tagText(k.date(byAdding: .day, value: -1, to: zeit(datum))!, zone: k.timeZone)
            b.schlafVon = zeit(tag, h, m)
        }
        return b
    }

    func bauen(stand: Stand? = nil, band: [BandTag] = [], ziele: Set<Profil.Nebenziel>, tagesZiele: TagesZiele = TagesZiele(),
               befinden: [BefindenMarke] = []) -> WochenRueckblick? {
        WochenKarten.bauen(stand: stand, band: band, profil: Profil(nebenziele: ziele), ziele: tagesZiele, befinden: befinden,
                           schlafbedarfMin: 480, jetzt: zeit("2026-11-25"), kalender: k)
    }

    func karte(_ r: WochenRueckblick?, _ id: String) -> WochenKarte? { r?.karten.first { $0.id == id } }

    @Test("Nicht gewählt: keine Karte; beide wählbar")
    func nichtGewaehlt() {
        let band = [nacht("2026-11-17", 400), nacht("2026-11-18", 420), nacht("2026-11-19", 380)]
        let r = bauen(band: band, ziele: [.uebung])
        #expect(r != nil && karte(r, "nebenziel-schlaf") == nil && karte(r, "nebenziel-energie") == nil)
        #expect(Profil.Nebenziel.waehlbar == [.uebung, .energie, .schlaf])
    }

    @Test("Besser schlafen: Einschlafzeiten weit auseinander → feste Zeit, Median auf die Viertelstunde")
    func schlafStreuung() throws {
        let band = [nacht("2026-11-17", 400, ein: (22, 30)), nacht("2026-11-18", 420, ein: (23, 0)),
                    nacht("2026-11-19", 380, ein: (0, 40)), nacht("2026-11-20", 500, ein: (23, 15))]
        let s = try #require(karte(bauen(band: band, ziele: [.schlaf]), "nebenziel-schlaf"))
        #expect(s.kicker == "Dein Ziel: Besser schlafen")
        #expect(s.zahl == "3 von 4" && s.satz == "Nächten unter deinem Schlafbedarf von 8 h.")
        #expect(s.text == "Eingeschlafen bist du zwischen 22:30 und 00:40, 2 h 10 min auseinander. Tipp für nächste Woche: "
                + "Geh jeden Abend zur gleichen Zeit ins Bett, auch am Wochenende, zum Beispiel um 23:15.")
    }

    @Test("Besser schlafen: Zeiten ruhig, aber zu kurz → eine halbe Stunde früher")
    func schlafSchuld() throws {
        let band = [nacht("2026-11-17", 400, ein: (23, 0)), nacht("2026-11-18", 410, ein: (23, 10)),
                    nacht("2026-11-19", 390, ein: (23, 20))]
        let s = try #require(karte(bauen(band: band, ziele: [.schlaf]), "nebenziel-schlaf"))
        #expect(s.zahl == "3 von 3")
        #expect(s.text == "Zusammen fehlten dir in dieser Woche 4 h Schlaf. Tipp für nächste Woche: Geh eine halbe Stunde "
                + "früher ins Bett als bisher, also gegen 22:45.")
    }

    @Test("Besser schlafen: zu wenige Nächte → sagt, was fehlt")
    func schlafOhneDaten() throws {
        let stand = Stand(tage: [TagesWerte(datum: "2026-11-17", kcal: 2000)])
        let s = try #require(karte(bauen(stand: stand, band: [nacht("2026-11-17", 400)], ziele: [.schlaf]), "nebenziel-schlaf"))
        #expect(s.zahl == nil && s.satz == "Für dieses Ziel fehlen noch Nächte.")
        #expect(s.text?.hasPrefix("Diese Woche kennt Scotty 1 von 3 nötigen Nächten.") == true)
    }

    @Test("Mehr Energie: müde Tage nach kürzeren Nächten")
    func energieMuede() throws {
        let band = [nacht("2026-11-17", 360), nacht("2026-11-18", 480), nacht("2026-11-19", 350),
                    nacht("2026-11-20", 470), nacht("2026-11-21", 480)]
        let marken = [BefindenMarke(zeit: zeit("2026-11-17", 15), stufe: .muede),
                      BefindenMarke(zeit: zeit("2026-11-19", 14), stufe: .muede),
                      BefindenMarke(zeit: zeit("2026-11-10", 14), stufe: .muede)]   // Woche davor zählt nicht
        let e = try #require(karte(bauen(band: band, ziele: [.energie], befinden: marken), "nebenziel-energie"))
        #expect(e.kicker == "Dein Ziel: Mehr Energie" && e.zahl == "2" && e.satz == "Tage mit „sehr müde“.")
        #expect(e.text == "Vor diesen Tagen hast du im Schnitt 5 h 55 min geschlafen, sonst 7 h 57 min. Tipp für nächste "
                + "Woche: Gib dir vor vollen Tagen eine Nacht mit mindestens 7 h 57 min.")
    }

    @Test("Mehr Energie: zu wenig getrunken")
    func energieTrinken() throws {
        let stand = Stand(tage: [TagesWerte(datum: "2026-11-17", trinkenMl: 1500), TagesWerte(datum: "2026-11-18", trinkenMl: 1800),
                                 TagesWerte(datum: "2026-11-19", kcal: 2000, trinkenMl: 2600)])
        let e = try #require(karte(bauen(stand: stand, ziele: [.energie], tagesZiele: TagesZiele(trinkenMl: 2500)), "nebenziel-energie"))
        #expect(e.zahl == "1 von 3" && e.satz == "Tagen mit genug Trinken.")
        #expect(e.text == "Dein Ziel liegt bei 2,5 l am Tag. Tipp für nächste Woche: Trink bis mittags schon die Hälfte, also 1,3 l.")
    }

    @Test("Mehr Energie: beim Abnehmen nie mehr oder weniger Essen raten; ohne Daten sagt die Karte, was fehlt")
    func energieOhneDaten() throws {
        let stand = Stand(tage: [TagesWerte(datum: "2026-11-17", kcal: 1200), TagesWerte(datum: "2026-11-18", kcal: 1100),
                                 TagesWerte(datum: "2026-11-19", kcal: 1300)])
        let abnehmen = try #require(karte(bauen(stand: stand, ziele: [.energie, .schlaf],
                                                 tagesZiele: TagesZiele(kcal: 1900, kcalArt: .hoechstens)), "nebenziel-energie"))
        #expect(abnehmen.zahl == nil && abnehmen.satz == "Für dieses Ziel fehlen noch Daten.")
        #expect(abnehmen.text?.contains("Mahlzeit") == false)
        let aufbauen = try #require(karte(bauen(stand: stand, ziele: [.energie],
                                                 tagesZiele: TagesZiele(kcal: 2600, kcalArt: .mindestens)), "nebenziel-energie"))
        #expect(aufbauen.zahl == "3 von 3" && aufbauen.text?.hasSuffix("Plane an Trainingstagen eine Mahlzeit mehr ein.") == true)
    }
}
