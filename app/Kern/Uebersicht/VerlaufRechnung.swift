import Foundation

/// Alles, was die Seite „Verlauf“ zeigt, einmal je Aufbau gerechnet (Regeln wie in den Karten: Schnitt ohne heute).
struct VerlaufDaten {
    var hatInhalt: Bool
    var zeitraum: UebersichtRechnung.Zeitraum
    var messungen: [Gewichtsmessung]
    /// Körperwerte der Waage je Tag (alle, nicht nur der Zeitraum).
    var koerper: [KoerperTag]
    var kcal: [UebersichtRechnung.Punkt]
    var eiweiss: [UebersichtRechnung.Punkt]
    var schritte: [UebersichtRechnung.Punkt]
    /// Es gibt überhaupt Schritte (auch außerhalb des Zeitraums).
    var hatSchritte: Bool
    var kcalZiel: Double?
    var eiweissZiel: Double?
    var schritteZiel: Double
    /// Nächte vom Band im Zeitraum, Wert in Minuten.
    var naechte: [UebersichtRechnung.Punkt]
    /// Tag der ältesten Nacht, die das Band überhaupt geliefert hat.
    var ersteNacht: Date?
    var hrv: [UebersichtRechnung.Punkt]
    var nachtpuls: [UebersichtRechnung.Punkt]
    var bedarfMin: Int
}

/// Eine Zeile der Karte „Schnitt im Zeitraum“.
struct SchnittZeile: Identifiable, Hashable {
    var name: String
    var wert: String
    var rechts: String
    var id: String { name }
}

/// Rechnungen der Seite „Verlauf“ (`Uebersicht/VerlaufAnsicht` zeigt nur an), getestet in `UebersichtTests`.
enum VerlaufRechnung {
    /// Die Daten der Seite. `bandTage` ist leer, wenn kein Band gekoppelt ist; `schritteTage` sind die Schritte je Tag
    /// aus Stand und Apple Health (`GesundheitsRechnung.schritteJeTag`).
    static func daten(zeitraum: UebersichtRechnung.Zeitraum, stand gelesen: Stand?, schritteTage: [TagesWerte],
                      bandTage: [BandTag], messungen: [Gewichtsmessung], koerper: [KoerperTag], ziele: TagesZiele,
                      bedarfMin: Int, jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> VerlaufDaten {
        let stand = gelesen ?? Stand()
        let naechte = bandPunkte(bandTage, zeitraum: zeitraum, jetzt: jetzt, kalender: kalender) { $0.schlafMin }
        let hrv = bandPunkte(bandTage, zeitraum: zeitraum, jetzt: jetzt, kalender: kalender) { $0.hrvMs }
        let nachtpuls = bandPunkte(bandTage, zeitraum: zeitraum, jetzt: jetzt, kalender: kalender) { $0.pulsNacht }
        let hatBand = !naechte.isEmpty || !hrv.isEmpty || !nachtpuls.isEmpty
        func werte(_ tage: [TagesWerte], _ wert: (TagesWerte) -> Double?) -> [UebersichtRechnung.Punkt] {
            UebersichtRechnung.tageswerte(tage, wert: wert, zeitraum: zeitraum, jetzt: jetzt, kalender: kalender)
        }
        return VerlaufDaten(
            hatInhalt: gelesen != nil || !schritteTage.isEmpty || hatBand,
            zeitraum: zeitraum,
            messungen: messungen,
            koerper: koerper,
            kcal: werte(stand.tage) { $0.kcal },
            eiweiss: werte(stand.tage) { $0.eiweissG },
            schritte: werte(schritteTage) { $0.schritte },
            hatSchritte: !schritteTage.isEmpty,
            kcalZiel: ziele.kcal,
            eiweissZiel: ziele.eiweissG,
            schritteZiel: ziele.schritteZiel,
            naechte: naechte,
            ersteNacht: ersteNacht(bandTage),
            hrv: hrv,
            nachtpuls: nachtpuls,
            bedarfMin: bedarfMin)
    }

    /// Werte vom Band im Zeitraum (ohne fehlende und ohne 0), älteste zuerst.
    static func bandPunkte(_ tage: [BandTag], zeitraum: UebersichtRechnung.Zeitraum, jetzt: Date = Zeitgeber.jetzt,
                           kalender: Calendar = .current, wert: (BandTag) -> Int?) -> [UebersichtRechnung.Punkt] {
        let ab = UebersichtRechnung.beginn(zeitraum, jetzt: jetzt, kalender: kalender)
        return tage.compactMap { t -> UebersichtRechnung.Punkt? in
            guard let tag = t.tag, tag >= ab, let w = wert(t), w > 0 else { return nil }
            return UebersichtRechnung.Punkt(tag: tag, wert: Double(w))
        }.sorted { $0.tag < $1.tag }
    }

    /// Tag der ältesten Nacht mit Schlafdauer.
    static func ersteNacht(_ tage: [BandTag]) -> Date? {
        tage.compactMap { t -> Date? in
            guard let m = t.schlafMin, m > 0 else { return nil }
            return t.tag
        }.min()
    }

    /// Ehrliche Fußzeile, wenn das Band den Zeitraum nicht von Anfang an abdeckt.
    static func schlafFuss(ersteNacht: Date?, zeitraum: UebersichtRechnung.Zeitraum, jetzt: Date = Zeitgeber.jetzt,
                           kalender: Calendar = .current) -> String? {
        guard let ersteNacht, ersteNacht > UebersichtRechnung.beginn(zeitraum, jetzt: jetzt, kalender: kalender) else { return nil }
        return "Schlaf gibt es seit \(Formate.tagMonat(ersteNacht))"
    }

    /// „+0,4 kg“ / „−1,2 kg“ / „±0,0 kg“.
    static func mitVorzeichen(_ diff: Double, einheit: String = "kg") -> String {
        let zeichen = diff >= 0.05 ? "+" : diff <= -0.05 ? "−" : "±"
        return "\(zeichen)\(Zahlformat.fest(abs(diff))) \(einheit)"
    }

    /// Ein Körperwert der Waage als Punkte je Tag (Tage ohne den Wert fehlen), älteste zuerst.
    static func koerperPunkte(_ tage: [KoerperTag], _ wert: KeyPath<KoerperTag, Double?>) -> [UebersichtRechnung.Punkt] {
        tage.compactMap { t -> UebersichtRechnung.Punkt? in
            guard let tag = t.tag, let w = t[keyPath: wert] else { return nil }
            return UebersichtRechnung.Punkt(tag: tag, wert: w)
        }
    }

    /// Zeilen der Karte „Schnitt im Zeitraum“; Größen ohne Werte fehlen.
    static func zeilen(_ d: VerlaufDaten, jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> [SchnittZeile] {
        var zeilen: [SchnittZeile] = []
        let heute = kalender.startOfDay(for: jetzt)
        let ab = UebersichtRechnung.beginn(d.zeitraum, jetzt: jetzt, kalender: kalender)

        let gewicht = UebersichtRechnung.gewichtsPunkte(d.messungen).filter { $0.tag >= ab }
        if let erste = gewicht.first, let letzte = gewicht.last {
            if gewicht.count > 1 {
                zeilen.append(SchnittZeile(name: "Gewicht", wert: mitVorzeichen(letzte.wert - erste.wert),
                                           rechts: "seit \(Formate.tagMonat(erste.tag))"))
            } else {
                zeilen.append(SchnittZeile(name: "Gewicht", wert: "\(Zahlformat.fest(letzte.wert)) kg", rechts: "eine Messung"))
            }
        }
        for (name, wert) in [("Muskeln", \KoerperTag.muskelKg), ("Fett", \KoerperTag.fettKg)] {
            let punkte = koerperPunkte(d.koerper, wert).filter { $0.tag >= ab }
            guard let erste = punkte.first, let letzte = punkte.last, punkte.count > 1 else { continue }
            zeilen.append(SchnittZeile(name: name, wert: mitVorzeichen(letzte.wert - erste.wert),
                                       rechts: "seit \(Formate.tagMonat(erste.tag))"))
        }
        if let s = UebersichtRechnung.schnitt(d.kcal, ohne: heute, kalender: kalender) {
            zeilen.append(SchnittZeile(name: "Kalorien", wert: "\(Zahlformat.zahl(s)) kcal",
                                       rechts: d.kcalZiel.map { "Ziel \(Zahlformat.zahl($0))" } ?? "kein Ziel"))
        }
        if let s = UebersichtRechnung.schnitt(d.eiweiss, ohne: heute, kalender: kalender) {
            zeilen.append(SchnittZeile(name: "Eiweiß", wert: "\(Zahlformat.zahl(s)) g",
                                       rechts: d.eiweissZiel.map { "Ziel \(Zahlformat.zahl($0))" } ?? "kein Ziel"))
        }
        if let s = UebersichtRechnung.schnitt(d.schritte, ohne: heute, kalender: kalender) {
            zeilen.append(SchnittZeile(name: "Schritte", wert: Zahlformat.zahl(s), rechts: "Ziel \(Zahlformat.zahl(d.schritteZiel))"))
        }
        if let s = UebersichtRechnung.schnitt(d.naechte, kalender: kalender) {
            zeilen.append(SchnittZeile(name: "Schlaf", wert: UebersichtRechnung.dauerText(minuten: s),
                                       rechts: "Bedarf \(UebersichtRechnung.dauerText(minuten: Double(d.bedarfMin)))"))
        }
        return zeilen
    }
}
