import Foundation

/// Eine Erinnerung, die nach den Regeln gerade fällig ist.
public struct FaelligeErinnerung: Equatable, Sendable {
    public var art: ErinnerungsArt
    public var grund: String
    public var text: String
    /// Nur bei Supplements: an welche erinnert wird.
    public var namen: [String] = []
}

/// Ergebnis von `ErinnerungsRegeln.pruefen` (entspricht dem JSON von `erinnerung.py pruefen`).
public struct ErinnerungsPruefung: Equatable, Sendable {
    public var ruhezeit: Bool
    public var gesendetHeute: [ErinnerungsArt]
    public var nochMoeglich: Int
    public var faellig: [FaelligeErinnerung]
    public var warnung: String?
}

/// Die Regeln aus `zentrale/erinnerung.py`, 1:1:
/// - Supplement: je Supplement ab seiner Uhrzeit, solange nicht genommen; zählt nicht zum Deckel; einmal am Tag
///   oder stündlich. Was gleichzeitig fällig ist, kommt in einer Mitteilung; ein stündliches, das noch offen ist,
///   hängt sich an (damit abends nicht zwei Takte nebeneinander laufen). Neu (F16): an ausgesetzten Tagen und bis
///   „heute Abend“ keine; am Abend kommt sie dann einmal neu, auch wenn sie morgens schon kam.
/// - Hinweis: ab 08:00, wenn der Plan einen hat; einmal am Tag, zählt nicht zum Deckel.
/// - Trinken: 15:00–18:59 unter 40 % des Ziels (bei 2500 ml: 1000), ab 19:00 unter 72 % (1800).
/// - Essen: nie, wenn das Kalorienziel „höchstens“ ist; 08:00–19:59, seit 5 h kein Essen und kcal < 60 % des anteiligen Ziels.
/// - Training: Trainingstag, ab 10:00, noch kein Training eingetragen.
/// - Nichts heute: ab 14:00 gar kein Eintrag; dann entfallen Essen und Trinken.
/// - Deckel 3 pro Tag, jede Art höchstens einmal pro Tag, Ruhezeit 21:00–07:00,
///   Reihenfolge bei Platzmangel: Training, Nichts heute, Essen, Trinken.
public enum ErinnerungsRegeln {
    public static let maxProTag = 3
    public static let ruheAb = 21
    public static let ruheBis = 7
    public static let hinweisAb = 8
    public static let wiederholenNach: TimeInterval = 50 * 60
    public static let reihenfolge: [ErinnerungsArt] = [.training, .nichtsHeute, .essen, .trinken]

    static let supplementTexte = [
        "{name}: {dosis} nehmen, danach in Scotty abhaken oder fotografieren.",
        "{name} fehlt heute noch ({dosis}).",
        "Erinnerung: {name} {dosis}.",
    ]

    private static func bei(_ jetzt: Date, _ stunde: Int, _ kalender: Calendar) -> Date {
        kalender.date(bySettingHour: stunde, minute: 0, second: 0, of: jetzt) ?? jetzt
    }

    /// Alle Arten, deren Bedingung gerade erfüllt ist (ohne Deckel und Ruhezeit).
    public static func bedingungen(jetzt: Date, lage l: ErinnerungsLage, supplementErinnert: Int = 0,
                                   kalender: Calendar) -> [ErinnerungsArt: (grund: String, text: String)] {
        var f: [ErinnerungsArt: (grund: String, text: String)] = [:]
        let h = kalender.component(.hour, from: jetzt)
        let offen = l.supplementPause.ruht(jetzt: jetzt, kalender: kalender) ? []
            : l.supplements.filter { !$0.genommen && h >= l.supplementPause.ab(fuer: $0.supplement, am: jetzt, kalender: kalender) }
                .map(\.supplement)
        if let erstes = offen.first {
            let ab = offen.map { l.supplementPause.ab(fuer: $0, am: jetzt, kalender: kalender) }.min() ?? erstes.ab
            let grund = "seit \(ab):00 kein \(offen.map(\.name).joined(separator: ", ")) eingetragen"
            f[.supplement] = (grund, supplementText(offen, erinnert: supplementErinnert))
        }
        if !l.hinweis.isEmpty, h >= hinweisAb {
            f[.hinweis] = ("Scottys Hinweis für heute", "Scotty: " + l.hinweis)
        }
        let ziel = l.trinkenZiel
        let grenze: Double? = h >= 19 ? Double(Int(0.72 * ziel)) : (h >= 15 ? Double(Int(0.4 * ziel)) : nil)
        if let g = grenze, l.trinkenMl < g {
            f[.trinken] = ("\(Int(l.trinkenMl)) ml getrunken, Schwelle \(Int(g)) ml",
                           "Erst \(liter(l.trinkenMl)) l getrunken. Ein großes Glas Wasser?")
        }
        // Beim Abnehmen (höchstens) nie ans Essen erinnern: kein Druck, keine Bewertung.
        if (8..<20).contains(h), let kz = l.kcalZiel, kz > 0, l.kcalArt != .hoechstens {
            let start = bei(jetzt, 8, kalender)
            let seit = l.letztesEssen.flatMap { $0 > start ? $0 : nil } ?? start
            let anteil = min(max(jetzt.timeIntervalSince(start) / (12 * 3600), 0), 1)
            let soll = 0.6 * kz * anteil
            if jetzt.timeIntervalSince(seit) >= 5 * 3600, l.kcal < soll {
                let stunden = Int(jetzt.timeIntervalSince(seit) / 3600)
                f[.essen] = ("seit \(stunden) h nichts gegessen, \(Int(l.kcal)) kcal < \(Int(soll)) kcal",
                             "Seit \(stunden) Stunden nichts eingetragen. Zeit für eine Mahlzeit oder einen Snack?")
            }
        }
        if let titel = l.trainingstag, h >= 10, !l.trainingEingetragen {
            f[.training] = ("Trainingstag, bis 10:00 kein Training eingetragen",
                            "Heute ist \(titel) dran, noch kein Training gesehen. Ein Foto vom ersten Gerät genügt.")
        }
        if h >= 14, !l.irgendeinEintrag {
            f[.nichtsHeute] = ("bis 14:00 kein Eintrag",
                               "Heute noch nichts eingetragen. Ein Foto vom Essen oder Trinken genügt.")
        }
        return f
    }

    /// Entspricht `faellige` in Python: Was ist JETZT fällig, unter Beachtung von Deckel, Ruhezeit und Wiederholung?
    public static func pruefen(lage: ErinnerungsLage, zustand: ErinnerungsZustand, jetzt: Date,
                               kalender: Calendar) -> ErinnerungsPruefung {
        let tag = VertragsZeit.tagText(jetzt, kalender: kalender)
        let h = kalender.component(.hour, from: jetzt)
        let schon = zustand.gesendet(am: tag)
        var erg = ErinnerungsPruefung(
            ruhezeit: h >= ruheAb || h < ruheBis, gesendetHeute: schon,
            nochMoeglich: max(0, maxProTag - schon.filter { !$0.ohneDeckel }.count), faellig: [])
        if zustand.gesperrt(am: tag) {
            erg.nochMoeglich = 0
            erg.warnung = zustand.warnung ?? "Erinnerungen heute gesperrt"
            return erg
        }
        if erg.ruhezeit { return erg }

        var k = bedingungen(jetzt: jetzt, lage: lage, kalender: kalender)
        if let s = supplementFaellig(lage: lage, zustand: zustand, jetzt: jetzt, kalender: kalender) {
            erg.faellig.append(s)
        }
        k[.supplement] = nil
        if let s = k[.hinweis], !schon.contains(.hinweis) {
            erg.faellig.append(FaelligeErinnerung(art: .hinweis, grund: s.grund, text: s.text))
        }
        k[.hinweis] = nil
        // Heute gar nichts erfasst und „nichts heute“ fällig oder schon gekommen: das deckt Essen und Trinken ab.
        if !lage.irgendeinEintrag, k[.nichtsHeute] != nil || schon.contains(.nichtsHeute) {
            k[.essen] = nil
            k[.trinken] = nil
        }
        var frei = erg.nochMoeglich
        for art in reihenfolge {
            if frei <= 0 { break }
            if let s = k[art], !schon.contains(art) {
                erg.faellig.append(FaelligeErinnerung(art: art, grund: s.grund, text: s.text))
                frei -= 1
            }
        }
        return erg
    }

    /// Text für ein oder mehrere offene Supplements. `erinnert` = wie oft heute schon (wählt den Wortlaut).
    static func supplementText(_ offen: [ErinnerungsSupplement], erinnert: Int) -> String {
        guard offen.count > 1 else {
            let s = offen.first ?? .kreatin
            let nr = min(max(erinnert, 0), supplementTexte.count - 1)
            return supplementTexte[nr]
                .replacingOccurrences(of: "{name}", with: s.name)
                .replacingOccurrences(of: "{dosis}", with: s.dosis.isEmpty ? "Tagesmenge" : s.dosis)
        }
        let liste = offen.map(\.mitDosis).joined(separator: ", ")
        return erinnert <= 0 ? "Heute noch offen: \(liste). Danach in Scotty abhaken oder fotografieren."
                             : "Fehlt heute noch: \(liste)."
    }

    /// Die Supplement-Erinnerung, die JETZT fällig ist (ohne Ruhezeit und Sperre, das prüft `pruefen`).
    /// Fällig ist ein offenes Supplement ab seiner Uhrzeit, wenn es heute noch nicht kam oder (stündlich) vor
    /// mindestens 50 Minuten. Ist eins fällig, kommen alle offenen stündlichen mit in dieselbe Mitteilung.
    /// F16: Während der Pause ist nichts fällig; nach „Heute Abend“ bzw. „Um 21 Uhr“ ist dann jedes offene einmal neu
    /// fällig.
    static func supplementFaellig(lage: ErinnerungsLage, zustand: ErinnerungsZustand, jetzt: Date,
                                  kalender: Calendar) -> FaelligeErinnerung? {
        guard !lage.supplementPause.ruht(jetzt: jetzt, kalender: kalender) else { return nil }
        let tag = VertragsZeit.tagText(jetzt, kalender: kalender)
        let h = kalender.component(.hour, from: jetzt)
        let abends = lage.supplementPause.spaeterAb(am: jetzt, kalender: kalender)
        // „Morgen früh“ (F16): an dem Tag ab 8 Uhr, auch wenn das Supplement sonst abends dran ist.
        func ab(_ s: ErinnerungsSupplement) -> Int { lage.supplementPause.ab(fuer: s, am: jetzt, kalender: kalender) }
        let offen = lage.supplements.filter { !$0.genommen && h >= ab($0.supplement) }.map(\.supplement)
        let faellig = offen.filter { s in
            guard let z = zustand.letzteSupplement(s.name, am: tag).zeit else { return true }
            if let abends, z < abends { return true }
            return s.stuendlich && jetzt.timeIntervalSince(z) >= wiederholenNach
        }
        guard !faellig.isEmpty else { return nil }
        let dabei = offen.filter { s in faellig.contains(s) || s.stuendlich }
        let erinnert = dabei.map { zustand.letzteSupplement($0.name, am: tag).anzahl }.max() ?? 0
        let start = dabei.map(ab).min() ?? 0
        return FaelligeErinnerung(art: .supplement,
                                  grund: "seit \(start):00 kein \(dabei.map(\.name).joined(separator: ", ")) eingetragen",
                                  text: supplementText(dabei, erinnert: erinnert), namen: dabei.map(\.name))
    }

    /// Liter in der einen Form (F39): „0,3“, ganze Liter ohne „,0“ („2“).
    static func liter(_ ml: Double) -> String {
        Zahlformat.liter(ml)
    }
}
