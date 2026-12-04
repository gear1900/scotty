import Foundation
import Testing
@testable import Scotty

/// Vertrag 1.23: Tageswerte aus dem Profil. Wer kein Hauptziel wählt, behält die Werte aus dem Stand.
@Suite("Tageswerte aus dem Profil")
struct ZielRechnungTests {
    let stand = Ziele(kcal: 2300, eiweissG: 125, trinkenMl: 2500, koffeinMgMax: 400, schritte: 8000)

    @Test("Ohne Hauptziel gilt unverändert, was im Stand steht")
    func ohneZielWieBisher() {
        let z = ZielRechnung.wirksam(profil: Profil(), stand: stand, gewichtKg: 77, verbrauchGemessen: 2600, trainingstage: 3,
                                     jahr: 2026)
        #expect(z.herkunft == .standard)
        #expect(z.kcal == 2300 && z.eiweissG == 125 && z.trinkenMl == 2500 && z.koffeinMgMax == 400)
        #expect(z.kcalArt == .mindestens)
        #expect(ZielRechnung.kcalKurz(wert: 1470, ziele: z) == "noch 830 kcal")
    }

    @Test("Aufbauen: gemessener Verbrauch plus Überschuss, als Mindestwert")
    func aufbauen() throws {
        let p = Profil(hauptziel: .aufbauen, groesseCm: 182, geburtsjahr: 1990, geschlecht: .maennlich)
        let z = try #require(ZielRechnung.ableiten(profil: p, gewichtKg: 80, verbrauchGemessen: 2600, trainingstage: 3, jahr: 2026))
        #expect(z.herkunft == .profil && z.verbrauchGemessen)
        #expect(z.kcal == 2900)          // 2.600 + 275, auf 50 gerundet
        #expect(z.kcalArt == .mindestens)
        #expect(z.eiweissG == 145)       // 1,8 g × 80 kg = 144, auf 5 gerundet
        #expect(z.trinkenMl == 2750)     // 35 ml × 80 kg = 2.800, auf 250 gerundet
        #expect(z.koffeinMgMax == 400)
    }

    @Test("Abnehmen: Verbrauch minus Defizit, als Obergrenze; sanft ist die Hälfte")
    func abnehmen() throws {
        var p = Profil(hauptziel: .abnehmen, groesseCm: 168, geburtsjahr: 1996, geschlecht: .weiblich)
        let normal = try #require(ZielRechnung.ableiten(profil: p, gewichtKg: 68, verbrauchGemessen: 2200, trainingstage: 2, jahr: 2026))
        #expect(normal.kcal == 1650 && normal.kcalArt == .hoechstens && !normal.untergrenzeGreift)
        #expect(normal.eiweissG == 135)  // 2,0 g × 68 kg
        p.tempo = .sanft
        let sanft = try #require(ZielRechnung.ableiten(profil: p, gewichtKg: 68, verbrauchGemessen: 2200, trainingstage: 2, jahr: 2026))
        #expect(sanft.kcal == 1950)      // 2.200 − 275 = 1.925, auf 50 gerundet (halbe werden aufgerundet)
    }

    @Test("Abnehmen geht nie unter den Grundumsatz")
    func untergrenze() throws {
        let p = Profil(hauptziel: .abnehmen, groesseCm: 160, geburtsjahr: 1990, geschlecht: .weiblich)
        // Grundumsatz: 10×55 + 6,25×160 − 5×36 − 161 = 1.209 kcal. Verbrauch 1.500 − 375 (ein Viertel) läge darunter.
        let z = try #require(ZielRechnung.ableiten(profil: p, gewichtKg: 55, verbrauchGemessen: 1500, trainingstage: 0, jahr: 2026))
        #expect(z.untergrenzeGreift)
        #expect((z.kcal ?? 0) >= 1200)
        #expect(z.kcal == 1250)          // Grundumsatz 1.209, auf volle 50 aufgerundet
    }

    @Test("Das Defizit ist höchstens ein Viertel des Verbrauchs")
    func defizitGedeckelt() throws {
        let p = Profil(hauptziel: .abnehmen, groesseCm: 150, geburtsjahr: 1960, geschlecht: .weiblich)
        let z = try #require(ZielRechnung.ableiten(profil: p, gewichtKg: 50, verbrauchGemessen: 2000, trainingstage: 0, jahr: 2026))
        #expect(z.kcal == 1500)          // 2.000 − 500 statt − 550
    }

    @Test("Ohne Messung schätzt die Formel den Verbrauch")
    func geschaetzt() throws {
        let p = Profil(hauptziel: .halten, groesseCm: 182, geburtsjahr: 1990, geschlecht: .maennlich)
        let z = try #require(ZielRechnung.ableiten(profil: p, gewichtKg: 80, verbrauchGemessen: nil, trainingstage: 3, jahr: 2026))
        // Grundumsatz 800 + 1.137,5 − 180 + 5 = 1.762,5; × 1,55 = 2.732 → 2.750.
        #expect(!z.verbrauchGemessen && z.verbrauchKcal == 2750)
        #expect(z.kcal == 2750 && z.kcalArt == .bereich)
    }

    @Test("Ohne Gewicht bleibt es bei den Werten aus dem Stand")
    func ohneGewicht() {
        let z = ZielRechnung.wirksam(profil: Profil(hauptziel: .abnehmen), stand: stand, gewichtKg: nil, verbrauchGemessen: nil,
                                     trainingstage: 3, jahr: 2026)
        #expect(z.herkunft == .standard && z.kcal == 2300)
    }

    @Test("Eigene Werte gehen vor")
    func eigeneWerte() throws {
        let p = Profil(hauptziel: .aufbauen, eigeneWerte: Ziele(kcal: 3000, trinkenMl: 3000))
        let z = try #require(ZielRechnung.ableiten(profil: p, gewichtKg: 80, verbrauchGemessen: 2500, trainingstage: 3, jahr: 2026))
        #expect(z.kcal == 3000 && z.trinkenMl == 3000 && z.eiweissG == 145)
    }

    @Test("Auch ein eigener Wert geht beim Abnehmen nicht unter die Untergrenze")
    func eigenerWertGedeckelt() throws {
        let p = Profil(hauptziel: .abnehmen, groesseCm: 168, geburtsjahr: 1996, geschlecht: .weiblich, eigeneWerte: Ziele(kcal: 900))
        let z = try #require(ZielRechnung.ableiten(profil: p, gewichtKg: 68, verbrauchGemessen: 2200, trainingstage: 2, jahr: 2026))
        #expect(z.untergrenzeGreift)
        #expect((z.kcal ?? 0) >= 1200)
    }

    @Test("Texte folgen der Art des Kalorienziels")
    func texte() {
        let limit = TagesZiele(kcal: 1900, kcalArt: .hoechstens)
        #expect(ZielRechnung.kcalZielZeile(limit) == "höchstens 1.900")
        #expect(ZielRechnung.kcalKurz(wert: 1480, ziele: limit) == "noch 420 kcal übrig")
        #expect(ZielRechnung.kcalKurz(wert: 2020, ziele: limit) == "120 kcal drüber")
        #expect(ZielRechnung.kcalLage(wert: 1700, ziele: limit) == .gut)
        // Weit unter dem Limit ist kein Erfolg, sondern offen.
        #expect(ZielRechnung.kcalLage(wert: 600, ziele: limit) == .offen)
        #expect(ZielRechnung.kcalLage(wert: 2020, ziele: limit) == .drueber)

        let halten = TagesZiele(kcal: 2300, kcalArt: .bereich)
        #expect(ZielRechnung.kcalKurz(wert: 2250, ziele: halten) == "im Zielbereich")
        #expect(ZielRechnung.kcalLage(wert: 2600, ziele: halten) == .drueber)
        #expect(ZielRechnung.kcalLage(wert: 1500, ziele: halten) == .offen)

        let mehr = TagesZiele(kcal: 2300, kcalArt: .mindestens)
        #expect(ZielRechnung.kcalLage(wert: 2400, ziele: mehr) == .gut)
        #expect(ZielRechnung.kcalKurz(wert: 2400, ziele: mehr) == "100 kcal über dem Ziel")
        #expect(ZielRechnung.kcalKurz(wert: 2300, ziele: mehr) == "Ziel erreicht")
    }

    @Test("Profil übersteht Speichern und Lesen; alte Daten ohne Felder lesen sich leer")
    func kodierung() throws {
        let p = Profil(name: "Mia", hauptziel: .abnehmen, nebenziele: [.uebung, .schlaf], zieluebung: "Klimmzug", tempo: .sanft,
                       groesseCm: 168, gewichtKg: 68.5, geburtsjahr: 1996, geschlecht: .weiblich)
        let daten = try JSONEncoder().encode(p)
        #expect(try JSONDecoder().decode(Profil.self, from: daten) == p)
        let leer = try JSONDecoder().decode(Profil.self, from: Data("{}".utf8))
        #expect(leer == Profil())
        #expect(p.zielTitel == ["Fett verlieren", "Klimmzug schaffen", "Besser schlafen"])
    }

    @MainActor
    @Test("Eine Trinkmahlzeit steht als Mahlzeit und als Getränk in der Auswertung, in der Liste aber nur einmal")
    func trinkmahlzeitEinmal() {
        let zeit = Date(timeIntervalSince1970: 1_795_000_000)
        let heute = Heute(datum: "2026-11-24", mahlzeiten: [
            Mahlzeit(zeit: zeit, titel: "yfood Cold Brew Coffee", kcal: 500, eiweissG: 30, eintragId: "a"),
            Mahlzeit(zeit: zeit, titel: "Haferflocken", kcal: 430, eiweissG: 38),
        ], getraenke: [
            GetraenkPosten(zeit: zeit, titel: "Wasser still", mengeMl: 500, kcal: 0, koffeinMg: 0, eintragId: "b"),
            GetraenkPosten(zeit: zeit, titel: "yfood Cold Brew Coffee (Flasche 500 ml)", mengeMl: 500, kcal: 500, koffeinMg: 80, eintragId: "a"),
        ])
        let liste = HeuteAnsicht.essenUndTrinken(heute)
        #expect(liste.map(\.titel) == ["yfood Cold Brew Coffee", "Haferflocken", "Wasser still"])
        #expect(liste[0].details == "500 kcal · 30 g Eiweiß · 500 ml · 80 mg Koffein")
        #expect(liste[2].details == "500 ml")
    }
}
