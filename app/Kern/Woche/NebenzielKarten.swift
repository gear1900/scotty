import Foundation

// Karten zu den Nebenzielen „Besser schlafen“ und „Mehr Energie“ im Wochenrückblick (Entscheid 28.11.).
// Feste Textbausteine, nur Zahlen aus der Rechnung werden eingesetzt. Kein Modell, keine Diagnose, kein Rat zu weniger
// Essen. Jede Karte: ein Befund aus dieser Woche und genau ein Tipp für die nächste. Fehlen Daten, sagt die Karte, was.

extension WochenKarten {
    /// Eine Nacht der Woche. `datum` ist der Tag, an dem man aufwacht (wie `BandTag.datum`).
    struct Nacht: Equatable {
        var datum: String
        var minuten: Double
        var eingeschlafen: Date?
    }

    /// Ab so vielen Minuten Unterschied zwischen frühester und spätester Einschlafzeit gelten die Zeiten als unruhig.
    static let streuungGrenzeMin = 60.0
    /// Mindestens so viele Nächte braucht eine Aussage zum Schlaf.
    static let mindestNaechte = 3
    /// Ab so vielen Minuten weniger Schlaf vor „sehr müde“ als vor anderen Tagen zählt der Unterschied.
    static let muedeAbstandMin = 30.0

    // MARK: Besser schlafen

    static func schlafKarte(naechte: [Nacht], bedarfMin: Int, tage: [TagesWerte], ziele: TagesZiele,
                            kalender: Calendar) -> WochenKarte {
        let kicker = "Dein Ziel: Besser schlafen"
        guard naechte.count >= mindestNaechte else {
            return WochenKarte(id: "nebenziel-schlaf", art: .ziel, kicker: kicker, zahl: nil,
                               satz: "Für dieses Ziel fehlen noch Nächte.",
                               text: "Diese Woche kennt Scotty \(naechte.count) von \(mindestNaechte) nötigen Nächten. "
                                   + "Trag das Band nachts oder gib Scotty in Apple Health Zugriff auf deinen Schlaf, "
                                   + "dann steht hier, was deinem Schlaf hilft.")
        }
        let bedarf = Double(bedarfMin)
        let drunter = naechte.filter { $0.minuten < bedarf }
        let fehlt = naechte.reduce(0.0) { $0 + max(0, bedarf - $1.minuten) }
        let zahlText = "\(drunter.count) von \(naechte.count)"
        let satz = "Nächten unter deinem Schlafbedarf von \(dauerKurz(minuten: bedarf))."
        let befund: String
        let tipp: String
        if let s = einschlafStreuung(naechte, kalender: kalender), s.spanne >= streuungGrenzeMin {
            befund = "Eingeschlafen bist du zwischen \(uhr(s.frueh, kalender)) und \(uhr(s.spaet, kalender)), "
                + "\(dauerKurz(minuten: s.spanne)) auseinander."
            tipp = "Geh jeden Abend zur gleichen Zeit ins Bett, auch am Wochenende, zum Beispiel um \(uhr(s.mitte, kalender))."
        } else if drunter.count * 2 >= naechte.count, fehlt >= 30 {
            befund = "Zusammen fehlten dir in dieser Woche \(dauerKurz(minuten: fehlt)) Schlaf."
            if let s = einschlafStreuung(naechte, kalender: kalender) {
                tipp = "Geh eine halbe Stunde früher ins Bett als bisher, also gegen \(uhr(s.mitte.addingTimeInterval(-1800), kalender))."
            } else {
                tipp = "Geh eine halbe Stunde früher ins Bett als bisher."
            }
        } else if let k = koffeinUeberGrenze(tage, ziele: ziele), k.tage >= 2 {
            befund = "An \(k.tage) Tagen lag dein Koffein über deiner Grenze von \(Zahlformat.zahl(k.grenze)) mg."
            tipp = "Bleib jeden Tag unter \(Zahlformat.zahl(k.grenze)) mg, dann ist abends weniger davon übrig."
        } else {
            befund = "Deine Nächte waren meist lang genug und deine Zeiten ähnlich."
            tipp = "Behalte deine Zeiten bei, auch am Wochenende."
        }
        return WochenKarte(id: "nebenziel-schlaf", art: .ziel, kicker: kicker, zahl: zahlText, satz: satz,
                           text: befund + " Tipp für nächste Woche: " + tipp)
    }

    // MARK: Mehr Energie

    static func energieKarte(naechte: [Nacht], befinden: [BefindenMarke], woche: [String], tage: [TagesWerte],
                             ziele: TagesZiele, kalender: Calendar) -> WochenKarte {
        let kicker = "Dein Ziel: Mehr Energie"
        let imRahmen = Set(woche)
        let marken = befinden.filter { imRahmen.contains(VertragsZeit.tagText($0.zeit, zone: kalender.timeZone)) }
        let muedeTage = Set(marken.filter { $0.stufe == .muede }.map { VertragsZeit.tagText($0.zeit, zone: kalender.timeZone) })
        let schlafJe = Dictionary(naechte.map { ($0.datum, $0.minuten) }, uniquingKeysWith: { a, _ in a })
        let vorMuede = muedeTage.compactMap { schlafJe[$0] }
        let vorAnderen = naechte.filter { !muedeTage.contains($0.datum) }.map(\.minuten)
        let trinkTage = tage.filter { ($0.trinkenMl ?? 0) > 0 }
        let trinkZiel = (ziele.trinkenMl ?? 0) > 0 ? ziele.trinkenMl : nil
        let koffein = koffeinUeberGrenze(tage, ziele: ziele)
        let essTage = tage.filter { ($0.kcal ?? 0) > 0 }
        let kcalZiel = (ziele.kcal ?? 0) > 0 ? ziele.kcal : nil

        // Erste Aussage, die die Daten tragen, in dieser Reihenfolge.
        if vorMuede.count >= 2, vorAnderen.count >= 2 {
            let a = vorMuede.reduce(0, +) / Double(vorMuede.count), b = vorAnderen.reduce(0, +) / Double(vorAnderen.count)
            if b - a >= muedeAbstandMin {
                return WochenKarte(id: "nebenziel-energie", art: .ziel, kicker: kicker, zahl: "\(muedeTage.count)",
                                   satz: "Tage mit „sehr müde“.",
                                   text: "Vor diesen Tagen hast du im Schnitt \(dauerKurz(minuten: a)) geschlafen, sonst "
                                       + "\(dauerKurz(minuten: b)). Tipp für nächste Woche: Gib dir vor vollen Tagen eine "
                                       + "Nacht mit mindestens \(dauerKurz(minuten: b)).")
            }
        }
        if let z = trinkZiel, trinkTage.count >= mindestNaechte {
            let erreicht = trinkTage.filter { ($0.trinkenMl ?? 0) >= z }.count
            if erreicht * 2 < trinkTage.count {
                return WochenKarte(id: "nebenziel-energie", art: .ziel, kicker: kicker,
                                   zahl: "\(erreicht) von \(trinkTage.count)", satz: "Tagen mit genug Trinken.",
                                   text: "Dein Ziel liegt bei \(liter(z)) l am Tag. Tipp für nächste Woche: Trink bis "
                                       + "mittags schon die Hälfte, also \(liter(z / 2)) l.")
            }
        }
        if let k = koffein, k.tage >= 2 {
            return WochenKarte(id: "nebenziel-energie", art: .ziel, kicker: kicker, zahl: "\(k.tage)",
                               satz: "Tage über deiner Koffeingrenze von \(Zahlformat.zahl(k.grenze)) mg.",
                               text: "Viel Koffein am Tag kann den Schlaf danach kürzer machen, und der fehlt dann am "
                                   + "nächsten Tag. Tipp für nächste Woche: Bleib jeden Tag unter \(Zahlformat.zahl(k.grenze)) mg.")
        }
        // Nur bei einem Ziel, das ein Mindestmaß fürs Essen kennt: nie zu weniger Essen raten, beim Abnehmen nichts sagen.
        if let z = kcalZiel, ziele.kcalArt != .hoechstens, essTage.count >= mindestNaechte {
            let knapp = essTage.filter { ($0.kcal ?? 0) < z * 0.8 }.count
            if knapp * 2 > essTage.count {
                return WochenKarte(id: "nebenziel-energie", art: .ziel, kicker: kicker,
                                   zahl: "\(knapp) von \(essTage.count)", satz: "Tagen deutlich unter deinem Essensziel.",
                                   text: "Dein Ziel liegt bei \(Zahlformat.zahl(z)) kcal. Tipp für nächste Woche: Plane an "
                                       + "Trainingstagen eine Mahlzeit mehr ein.")
            }
        }
        if !marken.isEmpty || trinkTage.count >= mindestNaechte || naechte.count >= mindestNaechte {
            let energieTage = Set(marken.filter { $0.stufe == .energie }.map { VertragsZeit.tagText($0.zeit, zone: kalender.timeZone) })
            return WochenKarte(id: "nebenziel-energie", art: .ziel, kicker: kicker, zahl: "\(energieTage.count)",
                               satz: energieTage.count == 1 ? "Tag mit „viel Energie“." : "Tage mit „viel Energie“.",
                               text: "In Schlaf, Trinken und Koffein fiel diese Woche nichts aus der Reihe. Tipp für "
                                   + "nächste Woche: Melde „sehr müde“ und „viel Energie“, sobald es deutlich ist, dann "
                                   + "sieht Scotty, was davor anders war.")
        }
        return WochenKarte(id: "nebenziel-energie", art: .ziel, kicker: kicker, zahl: nil,
                           satz: "Für dieses Ziel fehlen noch Daten.",
                           text: "Melde auf der Seite Energie, wann du dich sehr müde oder voller Energie fühlst, und "
                               + "trag deine Getränke ein. Dann kann Scotty hier sagen, was dir Energie gibt.")
    }

    // MARK: Bausteine

    /// Früheste, späteste und mittlere Einschlafzeit (Median) der Woche; `nil` unter `mindestNaechte` Zeiten.
    /// Gerechnet in Minuten nach 18 Uhr, damit 23:30 und 00:40 nebeneinander liegen.
    static func einschlafStreuung(_ naechte: [Nacht], kalender: Calendar) -> (frueh: Date, spaet: Date, mitte: Date, spanne: Double)? {
        let zeiten = naechte.compactMap(\.eingeschlafen)
        guard zeiten.count >= mindestNaechte else { return nil }
        func nach18(_ d: Date) -> Double {
            let h = kalender.component(.hour, from: d), m = kalender.component(.minute, from: d)
            return Double(((h - 18 + 24) % 24) * 60 + m)
        }
        let sortiert = zeiten.sorted { nach18($0) < nach18($1) }
        guard let frueh = sortiert.first, let spaet = sortiert.last else { return nil }
        let mitte = sortiert[sortiert.count / 2]
        // Auf die Viertelstunde gerundet, für einen ruhigen Vorschlag.
        let start = kalender.startOfDay(for: mitte)
        let minuten = (Double(kalender.component(.hour, from: mitte) * 60 + kalender.component(.minute, from: mitte)) / 15).rounded() * 15
        return (frueh, spaet, start.addingTimeInterval(minuten * 60), nach18(spaet) - nach18(frueh))
    }

    /// Tage über der Koffeingrenze (nur Tage mit Koffein); `nil` ohne Grenze.
    static func koffeinUeberGrenze(_ tage: [TagesWerte], ziele: TagesZiele) -> (tage: Int, grenze: Double)? {
        guard let g = ziele.koffeinMgMax, g > 0 else { return nil }
        return (tage.filter { ($0.koffeinMg ?? 0) > g }.count, g)
    }

    /// „8 h“, „7 h 30 min“: ohne „0 min“.
    static func dauerKurz(minuten: Double) -> String {
        let m = Int(minuten.rounded())
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }

    static func uhr(_ d: Date, _ kalender: Calendar) -> String {
        String(format: "%02d:%02d", kalender.component(.hour, from: d), kalender.component(.minute, from: d))
    }

    static func liter(_ ml: Double) -> String { Zahlformat.liter(ml) }
}
