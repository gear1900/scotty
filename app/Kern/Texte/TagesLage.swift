import Foundation

/// Der Stand eines Tages als fertig gerechnete Zahlen, dazu der nächste kleine Schritt. Alle Entscheidungen
/// (was fehlt, was ist der nächste Schritt, was darf gesagt werden) fallen hier im festen Code. Das Modell formuliert
/// später nur um. Rein, ohne Gerät, getestet.
public struct TagesLage: Equatable, Sendable {
    public var kcal: Double
    public var kcalZiel: Double?
    public var zielArt: TagesZiele.KcalArt
    /// Grundumsatz bzw. Mindestwert (`ZielRechnung.untergrenze`); `nil` = unbekannt.
    public var untergrenzeKcal: Double?
    public var eiweissG: Double
    public var eiweissZielG: Double?
    public var trinkenMl: Double
    public var trinkenZielMl: Double?
    public var koffeinMg: Double
    public var koffeinMaxMg: Double?
    public var stunde: Int
    public var hatEintraege: Bool

    /// Ein nächster kleiner Schritt. `befund` ist der Satzteil „was fehlt“, `tat` die Handlung ohne Zahl-Zwang.
    public struct Schritt: Equatable, Sendable {
        public var befund: String
        public var tat: String
    }

    public init(heute: Heute?, ziele: Ziele, zielArt: TagesZiele.KcalArt, untergrenzeKcal: Double? = nil,
                jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) {
        kcal = heute?.kcal ?? 0
        kcalZiel = ziele.kcal.flatMap { $0 > 0 ? $0 : nil }
        self.zielArt = zielArt
        self.untergrenzeKcal = untergrenzeKcal
        eiweissG = heute?.eiweissG ?? 0
        eiweissZielG = ziele.eiweissG.flatMap { $0 > 0 ? $0 : nil }
        trinkenMl = heute?.trinkenMl ?? 0
        trinkenZielMl = ziele.trinkenMl.flatMap { $0 > 0 ? $0 : nil }
        koffeinMg = heute?.koffeinMg ?? 0
        koffeinMaxMg = ziele.koffeinMgMax.flatMap { $0 > 0 ? $0 : nil }
        stunde = kalender.component(.hour, from: jetzt)
        hatEintraege = (heute?.kcal ?? 0) > 0 || !(heute?.mahlzeiten.isEmpty ?? true) || !(heute?.getraenke.isEmpty ?? true)
    }

    // MARK: Sicherheit (REGELN.md Abschnitt 2 und 3)

    /// Beim Abnehmen mit Limit und noch nichts Näherem über den Mindestwert: nie zu weniger Essen raten oder loben.
    /// Gilt, wenn das Limit unter dem Mindestwert läge, schon unter dem Mindestwert gegessen wurde (spätabends) oder der
    /// Mindestwert unbekannt ist.
    public var verbieteWenigerEssen: Bool {
        guard zielArt == .hoechstens else { return false }
        guard let u = untergrenzeKcal else { return true }
        if let z = kcalZiel, z < u { return true }
        return kcal < u
    }

    /// Spätabends beim Abnehmen deutlich unter dem Mindestwert: sagen, dass das (falls richtig erfasst) zu wenig ist.
    public var zuWenigErfasst: Bool {
        zielArt == .hoechstens && hatEintraege && stunde >= 18 && (untergrenzeKcal.map { kcal < $0 } ?? false)
    }

    public var kcalUeberZiel: Double? {
        guard zielArt != .mindestens, let z = kcalZiel else { return nil }
        let grenze = zielArt == .bereich ? z + ZielRechnung.halteSpanne : z
        return kcal > grenze ? kcal - z : nil
    }

    // MARK: Zahlen

    public var eiweissFehlt: Double? {
        guard let z = eiweissZielG, z > eiweissG else { return nil }
        return z - eiweissG
    }
    public var trinkenFehlt: Double? {
        guard let z = trinkenZielMl, z > trinkenMl else { return nil }
        return z - trinkenMl
    }
    public var kcalFehlt: Double? {
        guard zielArt != .hoechstens, let z = kcalZiel, z > kcal else { return nil }
        return z - kcal
    }
    /// Beim Abnehmen: „Spielraum“ bis zum Limit.
    public var kcalSpielraum: Double? {
        guard zielArt == .hoechstens, let z = kcalZiel, z > kcal else { return nil }
        return z - kcal
    }

    /// Alle Zahlen, die in einem Text vorkommen dürfen (ml auch als Liter).
    public var erlaubteZahlen: [Double] {
        var z: [Double] = [kcal, eiweissG, trinkenMl, trinkenMl / 1000]
        for w in [kcalZiel, eiweissZielG, trinkenZielMl, koffeinMg, koffeinMaxMg, eiweissFehlt, trinkenFehlt, kcalFehlt,
                  kcalSpielraum, kcalUeberZiel, untergrenzeKcal] {
            if let w { z.append(w) }
        }
        if let t = trinkenZielMl { z.append(t / 1000) }
        if let f = trinkenFehlt { z.append(f / 1000) }
        return z
    }

    // MARK: Schritte und Sätze

    /// Stand als kurzer Satzteil: „Bisher 1.850 kcal, 112 g Eiweiß und 2,1 l getrunken“.
    public var standText: String {
        var teile: [String] = []
        if kcal > 0 { teile.append("\(Zahlformat.ganz(kcal)) kcal") }
        if eiweissG > 0 { teile.append("\(Zahlformat.ganz(eiweissG)) g Eiweiß") }
        if trinkenMl > 0 { teile.append("\(Zahlformat.liter(trinkenMl)) l getrunken") }
        guard !teile.isEmpty else { return "Bisher ist nichts eingetragen" }
        let ende = teile.removeLast()
        return "Bisher " + (teile.isEmpty ? ende : teile.joined(separator: ", ") + " und " + ende)
    }

    /// Geordnete Liste möglicher nächster Schritte (höchstens vier), der erste ist „der“ nächste Schritt.
    public var schritte: [Schritt] {
        var s: [Schritt] = []
        if !hatEintraege {
            if stunde < 11 {
                s.append(Schritt(befund: "Heute ist noch nichts eingetragen", tat: "das Frühstück mit einem Foto oder ein paar Worten festhalten"))
            } else {
                s.append(Schritt(befund: "Heute ist noch nichts eingetragen", tat: "das letzte Essen kurz nachtragen"))
            }
            return s
        }
        if zuWenigErfasst {
            s.append(Schritt(befund: "Erfasst sind erst \(Zahlformat.ganz(kcal)) kcal, falls das stimmt, ist das zu wenig",
                             tat: "eine vollwertige Mahlzeit essen oder nachtragen"))
        }
        if let m = koffeinMaxMg, koffeinMg > m {
            s.append(Schritt(befund: "Das Koffein liegt über deiner Grenze von \(Zahlformat.ganz(m)) mg", tat: "ab jetzt Wasser oder koffeinfreien Tee trinken"))
        }
        let trinkenKnapp = (trinkenZielMl ?? 0) > 0 && trinkenMl < 0.4 * (trinkenZielMl ?? 0)
        let trinken = trinkenFehlt.flatMap { $0 >= 300 && stunde >= 10 ? $0 : nil }.map {
            Schritt(befund: "Beim Trinken fehlen \(Zahlformat.liter($0)) l", tat: "ein großes Glas Wasser trinken")
        }
        let eiweiss = eiweissFehlt.flatMap { $0 >= 20 && stunde >= 11 ? $0 : nil }.map {
            Schritt(befund: "Beim Eiweiß fehlen \(Zahlformat.ganz($0)) g", tat: "ein Skyr, Quark oder Eiweißshake")
        }
        if trinkenKnapp && stunde < 17 { s += [trinken, eiweiss].compactMap { $0 } } else { s += [eiweiss, trinken].compactMap { $0 } }
        if let f = kcalFehlt, f >= 200, stunde >= 15, !zuWenigErfasst {
            s.append(Schritt(befund: "Bis zum Kalorienziel fehlen \(Zahlformat.ganz(f)) kcal", tat: "einen Snack mit Eiweiß einplanen"))
        }
        if let u = kcalUeberZiel {
            s.append(Schritt(befund: "Heute sind es \(Zahlformat.ganz(u)) kcal über dem Ziel", tat: "den Rest des Tages in Ruhe weiter eintragen"))
        }
        if s.isEmpty {
            s.append(Schritt(befund: "Alles im Plan", tat: "das nächste Essen kurz eintragen"))
        }
        return Array(s.prefix(4))
    }

    /// Fester Ersatztext für „Von Scotty“: ein Satz mit Stand und genau einem nächsten Schritt.
    public var ersatzNotiz: String {
        guard let s = schritte.first else { return standText + "." }
        if !hatEintraege || zuWenigErfasst { return "\(s.befund), nächster Schritt: \(s.tat)." }
        return "\(standText), nächster Schritt: \(s.tat)."
    }

    var heuteText: String { standText.replacingOccurrences(of: "Bisher", with: "Heute:") }

    /// Fester Ersatztext für den Abendbericht (höchstens ~220 Zeichen): Stand, was fehlt, ein bis zwei Tipps.
    public var ersatzAbend: String {
        let alle = schritte
        var befunde = alle.prefix(2).map { $0.befund }.filter { $0 != "Alles im Plan" }
        if !hatEintraege { return "Heute ist nichts eingetragen. Falls du etwas gegessen hast, trag es noch kurz nach." }
        var teil = heuteText + "."
        if let sp = kcalSpielraum, !zuWenigErfasst { teil += " Noch \(Zahlformat.ganz(sp)) kcal Spielraum." }
        if befunde.isEmpty { teil += " Du bist heute gut im Plan." }
        else { teil += " " + befunde.removeFirst() + (befunde.isEmpty ? "." : ", " + befunde.removeFirst().lowercasedAnfang + ".") }
        let tipps = alle.prefix(2).map { $0.tat }.filter { !$0.hasPrefix("das nächste Essen") }
        if !tipps.isEmpty { teil += " Tipp: " + tipps.joined(separator: ", dazu ") + "." }
        // Zu lang? Dann nur der erste Befund und der erste Tipp.
        if teil.count > 220 {
            teil = heuteText + "."
            if let b = alle.first?.befund, b != "Alles im Plan" { teil += " " + b + "." }
            if let t = alle.first?.tat { teil += " Tipp: " + t + "." }
        }
        return teil
    }
}

extension String {
    /// Erster Buchstabe klein, Rest unverändert („Beim Trinken …“ → „beim Trinken …“).
    var lowercasedAnfang: String { prefix(1).lowercased() + dropFirst() }
}
