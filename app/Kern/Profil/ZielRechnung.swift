import Foundation

/// Die Tageswerte, die gerade gelten – entweder aus dem Profil abgeleitet oder aus dem Stand (Standardwerte).
public struct TagesZiele: Hashable, Sendable {
    /// Wie das Kalorienziel gemeint ist.
    public enum KcalArt: String, Codable, Sendable {
        /// Aufbauen: mindestens so viel essen.
        case mindestens
        /// Abnehmen: höchstens so viel essen.
        case hoechstens
        /// Halten: ungefähr so viel essen.
        case bereich
    }

    public enum Herkunft: String, Sendable {
        /// Aus dem Profil abgeleitet.
        case profil
        /// Aus `stand.json` übernommen, also Standardwerte (kein Hauptziel gewählt oder Gewicht unbekannt).
        case standard
    }

    public var kcal: Double?
    public var kcalArt: KcalArt
    public var eiweissG: Double?
    public var trinkenMl: Double?
    public var koffeinMgMax: Double?
    public var schritte: Double?
    public var herkunft: Herkunft
    /// Verbrauch, mit dem gerechnet wurde (nur bei `herkunft == .profil`).
    public var verbrauchKcal: Double?
    /// `true`: Verbrauch stammt aus Essen und Gewichtsverlauf, `false`: aus der Formel geschätzt.
    public var verbrauchGemessen: Bool
    /// Beim Abnehmen: Das Ziel wurde auf die Untergrenze angehoben.
    public var untergrenzeGreift: Bool

    public init(kcal: Double? = nil, kcalArt: KcalArt = .mindestens, eiweissG: Double? = nil, trinkenMl: Double? = nil,
                koffeinMgMax: Double? = nil, schritte: Double? = nil, herkunft: Herkunft = .standard,
                verbrauchKcal: Double? = nil, verbrauchGemessen: Bool = false, untergrenzeGreift: Bool = false) {
        self.kcal = kcal; self.kcalArt = kcalArt; self.eiweissG = eiweissG; self.trinkenMl = trinkenMl
        self.koffeinMgMax = koffeinMgMax; self.schritte = schritte; self.herkunft = herkunft
        self.verbrauchKcal = verbrauchKcal; self.verbrauchGemessen = verbrauchGemessen
        self.untergrenzeGreift = untergrenzeGreift
    }

    /// Dieselben Werte in der Form des Vertrags.
    /// Geltendes Schrittziel: eingestellt bzw. abgeleitet, sonst `ZielRechnung.schritteStandard`.
    public var schritteZiel: Double { schritte ?? ZielRechnung.schritteStandard }

    public var alsZiele: Ziele {
        Ziele(kcal: kcal, eiweissG: eiweissG, trinkenMl: trinkenMl, koffeinMgMax: koffeinMgMax, schritte: schritte)
    }
}

/// Leitet aus Profil, Gewicht und Verbrauch die Tageswerte ab. Alles Faustwerte, bewusst einfach und nachrechenbar;
/// die Erklärung dazu steht in der App unter „So rechnet Scotty“.
public enum ZielRechnung {
    /// Schrittziel, solange keines eingestellt ist (B3: die eine Stelle für 8000).
    public static let schritteStandard: Double = 8000

    /// Zuschlag fürs Aufbauen in kcal am Tag (normal ≈ ein Viertelkilo je Woche).
    public static let aufbauKcal = 275.0
    /// Abzug fürs Abnehmen in kcal am Tag (normal ≈ ein halbes Kilo je Woche).
    public static let abnehmKcal = 550.0
    /// Größter Abzug als Anteil des Verbrauchs.
    public static let abnehmAnteilMax = 0.25
    /// Breite des Zielbereichs beim Halten (± kcal).
    public static let halteSpanne = 150.0

    /// Grundumsatz nach Mifflin-St Jeor. Ohne Größe ein grober Wert je Kilo.
    public static func grundumsatz(gewichtKg: Double, groesseCm: Int?, alter: Int?, geschlecht: Profil.Geschlecht?) -> Double {
        let zusatz: Double = switch geschlecht {
        case .maennlich: 5
        case .weiblich: -161
        default: -78
        }
        guard let groesseCm else {
            let jeKilo: Double = switch geschlecht {
            case .maennlich: 24
            case .weiblich: 22
            default: 23
            }
            return jeKilo * gewichtKg
        }
        return 10 * gewichtKg + 6.25 * Double(groesseCm) - 5 * Double(alter ?? 30) + zusatz
    }

    /// Verbrauch aus Grundumsatz und Bewegung: 1,4 für den Alltag plus 0,05 je Trainingstag (höchstens 1,7).
    public static func verbrauchGeschaetzt(grundumsatz: Double, trainingstage: Int) -> Double {
        grundumsatz * min(1.7, 1.4 + 0.05 * Double(max(0, trainingstage)))
    }

    /// Kleinstes Kalorienziel, das Scotty beim Abnehmen setzt: der Grundumsatz, mindestens 1.200 bzw. 1.500 kcal.
    /// Auf volle 50 aufgerundet, damit das gerundete Ziel nie unter dem Grundumsatz landet.
    public static func untergrenze(grundumsatz: Double, geschlecht: Profil.Geschlecht?) -> Double {
        (max(grundumsatz, geschlecht == .weiblich ? 1200 : 1500) / 50).rounded(.up) * 50
    }

    /// Tageswerte aus dem Profil. `nil`, wenn kein Hauptziel gewählt oder kein Gewicht bekannt ist.
    public static func ableiten(profil: Profil, gewichtKg: Double?, verbrauchGemessen: Double?, trainingstage: Int,
                                jahr: Int) -> TagesZiele? {
        guard let ziel = profil.hauptziel, let kg = gewichtKg ?? profil.gewichtKg, kg > 30 else { return nil }
        let alter = profil.geburtsjahr.map { max(14, jahr - $0) }
        let grund = grundumsatz(gewichtKg: kg, groesseCm: profil.groesseCm, alter: alter, geschlecht: profil.geschlecht)
        let verbrauch = verbrauchGemessen ?? verbrauchGeschaetzt(grundumsatz: grund, trainingstage: trainingstage)
        let halb = profil.tempo == .sanft ? 0.5 : 1.0

        var kcal: Double
        var art: TagesZiele.KcalArt
        var greift = false
        var eiweissJeKg: Double
        switch ziel {
        case .aufbauen:
            kcal = verbrauch + aufbauKcal * halb
            art = .mindestens
            eiweissJeKg = 1.8
        case .abnehmen:
            kcal = verbrauch - min(abnehmKcal * halb, verbrauch * abnehmAnteilMax)
            art = .hoechstens
            eiweissJeKg = 2.0
            let unten = untergrenze(grundumsatz: grund, geschlecht: profil.geschlecht)
            if kcal < unten { kcal = unten; greift = true }
        case .halten:
            kcal = verbrauch
            art = .bereich
            eiweissJeKg = 1.6
        }

        var z = TagesZiele(
            kcal: runde(kcal, auf: 50), kcalArt: art,
            eiweissG: runde(eiweissJeKg * kg, auf: 5),
            trinkenMl: min(4000, max(2000, runde(35 * kg, auf: 250))),
            koffeinMgMax: min(400, runde(5.7 * kg, auf: 25)),
            schritte: schritteStandard,
            herkunft: .profil, verbrauchKcal: runde(verbrauch, auf: 50), verbrauchGemessen: verbrauchGemessen != nil,
            untergrenzeGreift: greift)
        if let e = profil.eigeneWerte {
            if let w = e.kcal {
                // Auch ein von Hand gesetzter Wert geht beim Abnehmen nie unter die Untergrenze.
                let unten = ziel == .abnehmen ? runde(untergrenze(grundumsatz: grund, geschlecht: profil.geschlecht), auf: 50) : 0
                z.kcal = max(w, unten)
                z.untergrenzeGreift = w < unten
            }
            if let w = e.eiweissG { z.eiweissG = w }
            if let w = e.trinkenMl { z.trinkenMl = w }
            if let w = e.koffeinMgMax { z.koffeinMgMax = w }
            if let w = e.schritte { z.schritte = w }
        }
        return z
    }

    /// Was gilt: die abgeleiteten Werte, sonst die aus dem Stand (Kalorien als „mindestens“).
    public static func wirksam(profil: Profil, stand: Ziele?, gewichtKg: Double?, verbrauchGemessen: Double?,
                               trainingstage: Int, jahr: Int) -> TagesZiele {
        if let z = ableiten(profil: profil, gewichtKg: gewichtKg, verbrauchGemessen: verbrauchGemessen,
                            trainingstage: trainingstage, jahr: jahr) {
            return z
        }
        let m = stand ?? Ziele()
        return TagesZiele(kcal: m.kcal, kcalArt: .mindestens, eiweissG: m.eiweissG, trinkenMl: m.trinkenMl,
                          koffeinMgMax: m.koffeinMgMax, schritte: m.schritte, herkunft: .standard)
    }

    static func runde(_ x: Double, auf schritt: Double) -> Double { (x / schritt).rounded() * schritt }

    // MARK: Texte und Anteile (je nach Art des Kalorienziels)

    /// Zeile neben der Zahl: „von 2.300“, „höchstens 1.900“, „um 2.300“.
    public static func kcalZielZeile(_ z: TagesZiele) -> String? {
        guard let ziel = z.kcal, ziel > 0 else { return nil }
        let zahl = Zahlformat.ganz(ziel)
        switch z.kcalArt {
        case .mindestens: return "von \(zahl)"
        case .hoechstens: return "höchstens \(zahl)"
        case .bereich: return "um \(zahl)"
        }
    }

    /// Kurzer Stand: „noch 830 kcal“, „noch 420 kcal übrig“, „120 kcal drüber“, „im Zielbereich“.
    public static func kcalKurz(wert: Double?, ziele z: TagesZiele) -> String {
        guard let ziel = z.kcal, ziel > 0 else { return "kein Ziel" }
        let rest = ziel - (wert ?? 0)
        switch z.kcalArt {
        case .mindestens:
            if rest >= 0.5 { return "noch \(Zahlformat.ganz(rest)) kcal" }
            return -rest < 0.5 ? "Ziel erreicht" : "\(Zahlformat.ganz(-rest)) kcal über dem Ziel"
        case .hoechstens:
            return rest >= 0 ? "noch \(Zahlformat.ganz(rest)) kcal übrig" : "\(Zahlformat.ganz(-rest)) kcal drüber"
        case .bereich:
            if abs(rest) <= halteSpanne { return "im Zielbereich" }
            return rest > 0 ? "noch \(Zahlformat.ganz(rest)) kcal" : "\(Zahlformat.ganz(-rest)) kcal drüber"
        }
    }

    public enum Lage: Sendable { case offen, gut, drueber }

    /// Wie der Stand zu werten ist: noch offen, gut, oder über dem, was gewollt ist.
    public static func kcalLage(wert: Double?, ziele z: TagesZiele) -> Lage {
        guard let ziel = z.kcal, ziel > 0 else { return .offen }
        let w = wert ?? 0
        switch z.kcalArt {
        case .mindestens: return w >= ziel - 0.5 ? .gut : .offen
        case .hoechstens:
            // Beim Abnehmen ist „sehr wenig“ kein Erfolg: gut ist nur die Nähe zum Limit, weit darunter bleibt offen.
            if w > ziel { return .drueber }
            return w >= ziel * 0.8 ? .gut : .offen
        case .bereich:
            if w > ziel + halteSpanne { return .drueber }
            return w >= ziel - halteSpanne ? .gut : .offen
        }
    }

    /// Füllung von Ring und Balken (0 … 1).
    public static func anteil(_ wert: Double?, ziel: Double?) -> Double {
        guard let ziel, ziel > 0 else { return 0 }
        return min(1, max(0, (wert ?? 0) / ziel))
    }
}
