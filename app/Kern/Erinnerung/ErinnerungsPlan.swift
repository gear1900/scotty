import Foundation

/// Eine Mitteilung, die für heute eingetragen werden soll.
public struct GeplanteErinnerung: Equatable, Sendable, Identifiable {
    /// Alle Kennungen der Mitteilungen beginnen so; der Planer entfernt damit seine alten.
    public static let praefix = "scotty.erinnerung."

    /// `scotty.erinnerung.<art>.<datum>`; kommt eine Art mehrfach vor (stündliches Supplement): Zähler angehängt.
    public var kennung: String
    public var art: ErinnerungsArt
    /// `JJJJ-MM-TT`
    public var datum: String
    public var zeit: Date
    public var titel: String
    public var text: String
    /// Nur bei Supplements: an welche erinnert wird.
    public var namen: [String] = []
    /// Nur bei Supplements: welche Knöpfe die Mitteilung hat, nach ihrer Uhrzeit (F16, Entscheid 4.12.).
    public var knoepfe: SupplementKnopf.Kategorie?
    public var id: String { kennung }
}

/// Die neue Idee gegenüber Python: nicht „was ist JETZT fällig“, sondern „wann wird heute noch etwas fällig, wenn
/// bis dahin nichts passiert“. Umgesetzt als Vorwärtsrechnung in Minutenschritten bis zur Ruhezeit mit denselben
/// Regeln (`ErinnerungsRegeln.pruefen`): jede Sendung wird im Probelauf verbucht, so wirken Deckel, jede Art einmal
/// pro Tag, Reihenfolge und Wiederholung genauso wie später in echt.
public enum ErinnerungsPlan {
    /// Wann der Abendbericht kommt.
    public static let abendberichtStunde = 20
    public static let abendberichtMinute = 30
    /// Was schon fällig ist, kommt nicht sofort, sondern nach diesem Vorlauf (der Nutzer hat gerade die App offen).
    public static let vorlauf: TimeInterval = 120

    /// Wie viele Mitteilungen höchstens eingetragen werden (iOS behält nur 64 ausstehende je App).
    public static let hoechstens = 56
    /// So viele kommende Tage bekommen ihre Supplement-Erinnerungen schon im Voraus.
    public static let vorausTage = 2

    /// - Parameter mitAbendbericht: `false` für die kommenden Tage (`planeVoraus`), dort nur die Supplements.
    public static func plane(lage: ErinnerungsLage, zustand: ErinnerungsZustand, jetzt: Date, kalender: Calendar,
                             vorlauf: TimeInterval = ErinnerungsPlan.vorlauf,
                             mitAbendbericht: Bool = true) -> [GeplanteErinnerung] {
        let tag = VertragsZeit.tagText(jetzt, kalender: kalender)
        var z = zustand
        var plan: [GeplanteErinnerung] = []
        var zaehler: [ErinnerungsArt: Int] = [:]

        func eintragen(_ art: ErinnerungsArt, _ zeit: Date, _ text: String, _ namen: [String] = []) {
            let n = zaehler[art, default: 0]
            zaehler[art] = n + 1
            let kennung = GeplanteErinnerung.praefix + art.rawValue + "." + tag + (n == 0 ? "" : ".\(n + 1)")
            plan.append(GeplanteErinnerung(kennung: kennung, art: art, datum: tag, zeit: zeit, titel: art.titel, text: text,
                                           namen: namen,
                                           knoepfe: art == .supplement ? SupplementKnopf.kategorie(um: zeit, kalender: kalender)
                                                                       : nil))
        }

        // Nächste volle Minute ab jetzt, dann Minute für Minute bis zum Ende des Tages bzw. zur Ruhezeit.
        var t = Date(timeIntervalSinceReferenceDate: (jetzt.timeIntervalSinceReferenceDate / 60).rounded(.up) * 60)
        let frueh = jetzt.addingTimeInterval(vorlauf)
        while kalender.isDate(t, inSameDayAs: jetzt), kalender.component(.hour, from: t) < ErinnerungsRegeln.ruheAb {
            let p = ErinnerungsRegeln.pruefen(lage: lage, zustand: z, jetzt: t, kalender: kalender)
            for f in p.faellig {
                let fire = max(t, frueh)
                guard kalender.isDate(fire, inSameDayAs: jetzt), kalender.component(.hour, from: fire) < ErinnerungsRegeln.ruheAb
                else { continue }
                eintragen(f.art, fire, f.text, f.namen)
                z.verbuchen(f.art, zeit: fire, kalender: kalender, namen: f.namen)
            }
            t = t.addingTimeInterval(60)
        }

        // „Um 21 Uhr“ (F16, Entscheid 4.12.): genau eine Supplement-Erinnerung zu der bestellten Zeit, auch wenn dann
        // schon Ruhezeit ist; danach keine mehr.
        if let um = lage.supplementPause.spaeterAb(am: jetzt, kalender: kalender), um > jetzt,
           kalender.component(.hour, from: um) >= ErinnerungsRegeln.ruheAb, !z.gesperrt(am: tag),
           let f = ErinnerungsRegeln.supplementFaellig(lage: lage, zustand: z, jetzt: um, kalender: kalender) {
            let fire = max(um, frueh)
            eintragen(.supplement, fire, f.text, f.namen)
            z.verbuchen(.supplement, zeit: fire, kalender: kalender, namen: f.namen)
        }

        if mitAbendbericht,
           let abend = kalender.date(bySettingHour: abendberichtStunde, minute: abendberichtMinute, second: 0, of: jetzt),
           abend > jetzt.addingTimeInterval(30), !z.gesendet(am: tag).contains(.abendbericht) {
            eintragen(.abendbericht, abend, abendberichtErsatztext(lage))
        }
        return plan.sorted { $0.zeit < $1.zeit }
    }

    /// Supplement-Erinnerungen der kommenden Tage, als wäre dort noch nichts genommen. So erinnert Scotty auch an
    /// einem Tag, an dem die App morgens noch nicht offen war (Entscheid 28.11.: „gestern direkt vergessen“). Beim
    /// nächsten Planen werden sie ersetzt; ist bis dahin etwas abgehakt, fallen die des Tages weg.
    public static func planeVoraus(supplements: [ErinnerungsSupplement], zustand: ErinnerungsZustand, jetzt: Date,
                                   kalender: Calendar, tage: Int = ErinnerungsPlan.vorausTage,
                                   pause: SupplementPause = SupplementPause()) -> [GeplanteErinnerung] {
        guard !supplements.isEmpty, tage > 0 else { return [] }
        var plan: [GeplanteErinnerung] = []
        for n in 1...tage {
            guard let tag = kalender.date(byAdding: .day, value: n, to: kalender.startOfDay(for: jetzt)) else { continue }
            let lage = ErinnerungsLage.nurSupplements(tag: VertragsZeit.tagText(tag, kalender: kalender),
                                                      supplements.map { SupplementLage($0) }, pause: pause)
            plan += plane(lage: lage, zustand: zustand, jetzt: tag, kalender: kalender, vorlauf: 0, mitAbendbericht: false)
        }
        return plan
    }

    /// Fester Text des vorausgeplanten Abendberichts (F31). Die Zahlen eines Tages stehen erst am Abend fest; läuft
    /// Scotty an dem Tag vor 20:30, ersetzt der nächste Durchgang ihn durch den Bericht mit Zahlen.
    public static let abendberichtVorausText = "Dein Tag in Scotty: Schau kurz rein, wie dein Tag gelaufen ist. Gute Nacht!"

    /// Abendberichte der kommenden Tage mit festem Text (F31, Gerätetest 1.12.: Der Bericht kam nur, wenn Scotty an
    /// dem Tag vor 20:30 lief). Kennung wie beim Bericht von heute, nur mit dem Datum des Tages.
    public static func abendberichteVoraus(jetzt: Date, kalender: Calendar,
                                           tage: Int = ErinnerungsPlan.vorausTage) -> [GeplanteErinnerung] {
        guard tage > 0 else { return [] }
        return (1...tage).compactMap { n in
            guard let tag = kalender.date(byAdding: .day, value: n, to: kalender.startOfDay(for: jetzt)),
                  let abend = kalender.date(bySettingHour: abendberichtStunde, minute: abendberichtMinute, second: 0, of: tag)
            else { return nil }
            let datum = VertragsZeit.tagText(tag, kalender: kalender)
            return GeplanteErinnerung(kennung: GeplanteErinnerung.praefix + ErinnerungsArt.abendbericht.rawValue + "." + datum,
                                      art: .abendbericht, datum: datum, zeit: abend, titel: ErinnerungsArt.abendbericht.titel,
                                      text: abendberichtVorausText)
        }
    }

    /// Alles, was eingetragen wird: der Rest von heute mit dem Abendbericht aus `abendbericht` (sonst dem Ersatztext
    /// aus den Zahlen), dazu für die kommenden Tage die Supplements und der Abendbericht mit festem Text.
    public static func gesamt(lage: ErinnerungsLage, zustand: ErinnerungsZustand, voraus: [ErinnerungsSupplement],
                              abendbericht: (@Sendable (ErinnerungsLage) async -> String)?, jetzt: Date,
                              kalender: Calendar) async -> [GeplanteErinnerung] {
        // Der Text der Texte-Spur gilt nur für heute; erst danach kommen die Tage mit festem Text dazu.
        let heute = await mitAbendbericht(plane(lage: lage, zustand: zustand, jetzt: jetzt, kalender: kalender),
                                          lage: lage, text: abendbericht)
        return begrenzt(heute + planeVoraus(supplements: voraus, zustand: zustand, jetzt: jetzt, kalender: kalender,
                                            pause: lage.supplementPause)
                        + abendberichteVoraus(jetzt: jetzt, kalender: kalender))
    }

    /// Heute zuerst, dann die kommenden Tage; zusammen höchstens `hoechstens` (die frühesten bleiben).
    public static func begrenzt(_ plan: [GeplanteErinnerung]) -> [GeplanteErinnerung] {
        Array(plan.sorted { $0.zeit < $1.zeit }.prefix(hoechstens))
    }

    /// Setzt für den Abendbericht den Text ein, den die Texte-Spur liefert (z. B. mit dem Gerätemodell). Alles andere
    /// bleibt. Liefert das Closure einen leeren Text, bleibt der feste Ersatztext.
    public static func mitAbendbericht(_ plan: [GeplanteErinnerung], lage: ErinnerungsLage,
                                       text: (@Sendable (ErinnerungsLage) async -> String)?) async -> [GeplanteErinnerung] {
        guard let text, plan.contains(where: { $0.art == .abendbericht }) else { return plan }
        let neu = (await text(lage)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !neu.isEmpty else { return plan }
        return plan.map { p in
            var p = p
            if p.art == .abendbericht { p.text = neu }
            return p
        }
    }

    /// Fester Text aus den Zahlen, ohne Bewertung und ohne Vorwurf. Zahlen in der einen Form (F39): „1.850 von 2.400 kcal“.
    public static func abendberichtErsatztext(_ l: ErinnerungsLage) -> String {
        var teile: [String] = []
        if l.kcal > 0 {
            if let z = l.kcalZiel, z > 0 {
                teile.append("\(Zahlformat.ganz(l.kcal)) von \(Zahlformat.ganz(z)) kcal")
            } else {
                teile.append("\(Zahlformat.ganz(l.kcal)) kcal")
            }
        }
        if l.eiweissG > 0 {
            teile.append("\(Zahlformat.ganz(l.eiweissG)) g Eiweiß")
        }
        if l.trinkenMl > 0 {
            teile.append("\(ErinnerungsRegeln.liter(l.trinkenMl)) l getrunken")
        }
        if l.trainingstag != nil {
            teile.append(l.trainingEingetragen ? "Training eingetragen" : "heute war Trainingstag")
        }
        if teile.isEmpty {
            return "Dein Tag in Scotty: Heute ist noch nichts eingetragen. Morgen ist ein neuer Tag."
        }
        return "Dein Tag in Scotty: " + teile.joined(separator: ", ") + ". Gute Nacht!"
    }
}
