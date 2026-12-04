import Foundation

/// Wie belastbar eine Analyse schon ist: gezählt wird, was sie braucht (Nächte, Wiegetage, Runden …).
public struct AnalyseReife: Sendable, Equatable {
    public var vorhanden: Int
    public var noetig: Int
    /// Wovon, im Plural: „Nächte“, „Wiegetage“, „Runden“, „Rückmeldungen“.
    public var einheit: String

    public init(vorhanden: Int, noetig: Int, einheit: String) {
        self.vorhanden = max(0, vorhanden); self.noetig = max(1, noetig); self.einheit = einheit
    }

    public var reif: Bool { vorhanden >= noetig }
    public var anteil: Double { min(1, Double(vorhanden) / Double(noetig)) }
    /// „3 von 14 Nächten“
    public var text: String { "\(min(vorhanden, noetig)) von \(noetig) \(einheit)" }
}

/// Eine Analyse, wie die Seite „Analysen“ sie zeigt. Sie rechnet von Anfang an mit allem, was da ist. Solange
/// `reife.reif` falsch ist, trägt sie einen deutlichen Hinweis und fließt nirgends ein; mit genug Daten fällt der
/// Hinweis von selbst weg. `tipps` nennen, welche Angaben sie genauer machen – auch für jemanden, der die App neu
/// bekommt.
public struct Analyse: Sendable, Equatable, Identifiable {
    public var id: String
    public var titel: String
    public var symbol: String
    public var reife: AnalyseReife
    /// Das Ergebnis im Klartext, wichtigste Zeile zuerst. Leer: noch gar nichts zu sagen.
    public var zeilen: [String]
    /// Warum das Ergebnis noch nicht trägt bzw. was es grundsätzlich nicht kann.
    public var grenze: String?
    public var tipps: [String]

    public init(id: String, titel: String, symbol: String, reife: AnalyseReife, zeilen: [String] = [],
                grenze: String? = nil, tipps: [String] = []) {
        self.id = id; self.titel = titel; self.symbol = symbol; self.reife = reife
        self.zeilen = zeilen; self.grenze = grenze; self.tipps = tipps
    }

    /// Der große Hinweis über einem vorläufigen Ergebnis.
    public var vorlaeufigText: String? {
        reife.reif ? nil : "Noch zu ungenau: \(reife.text). Wird von selbst genauer und fließt erst dann ein."
    }
}

/// Eine Runde, wie Scotty sie nach dem Training ablegt (Verlauf über Wochen für die Pausen-Analyse).
public struct RundenWert: Codable, Sendable, Hashable {
    public var eintragId: String
    public var datum: String
    public var uebung: String?
    public var nummer: Int
    public var pauseSek: Int?
    public var start: Int
    public var spitze: Int
    /// Wiederholungen der ersten bzw. zweiten Übung in dieser Runde.
    public var wiederholungen: Int?
    public var wiederholungenZweite: Int?

    public init(eintragId: String, datum: String, uebung: String?, nummer: Int, pauseSek: Int?, start: Int, spitze: Int,
                wiederholungen: Int?, wiederholungenZweite: Int?) {
        self.eintragId = eintragId; self.datum = datum; self.uebung = uebung; self.nummer = nummer
        self.pauseSek = pauseSek; self.start = start; self.spitze = spitze
        self.wiederholungen = wiederholungen; self.wiederholungenZweite = wiederholungenZweite
    }

    enum CodingKeys: String, CodingKey {
        case eintragId = "eintrag_id", datum, uebung, nummer, pauseSek = "pause_sek", start, spitze
        case wiederholungen, wiederholungenZweite = "wiederholungen_zweite"
    }
}

public enum Analysen {
    static func median(_ werte: [Double]) -> Double? {
        let s = werte.sorted()
        guard !s.isEmpty else { return nil }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    static func mittel(_ werte: [Double]) -> Double? {
        werte.isEmpty ? nil : werte.reduce(0, +) / Double(werte.count)
    }


    static func dauer(_ sekunden: Double) -> String {
        let s = Int(sekunden.rounded())
        return "\(s / 60):\(String(format: "%02d", s % 60))"
    }

    // MARK: - Verbrauch

    /// Energie in einem Kilo Körpergewicht (Annahme, üblicher Rechenwert).
    public static let kcalJeKg = 7700.0
    /// Angenommene Schwankung des Morgengewichts von Tag zu Tag (Wasser, Darm), in kg.
    public static let tagesSchwankungKg = 0.5
    /// Betrachtet werden die letzten so vielen Tage.
    public static let verbrauchFensterTage = 28
    /// Ab so vielen Wiegetagen im Fenster trägt das Ergebnis (Spanne bei täglichem Wiegen dann etwa ±260 kcal, mit 28 Tagen ±90).
    public static let verbrauchWiegetage = 14

    public struct Verbrauch: Sendable, Equatable {
        public var kcal: Double
        /// Halbe Breite der Spanne (kcal je Tag), aus der angenommenen Tagesschwankung des Gewichts.
        public var spanne: Double
        public var gegessen: Double
        /// Trend des Gewichts in kg je Woche.
        public var trendKgJeWoche: Double
        public var wiegetage: Int
        public var esstage: Int
        public var spanneTage: Int
    }

    /// Halbe Spanne des Verbrauchs (kcal/Tag), wenn an den Tagen `tage` (Tagesnummern) gewogen wurde.
    public static func verbrauchSpanne(wiegeTage tage: [Double]) -> Double? {
        guard tage.count >= 2, let m = mittel(tage) else { return nil }
        let quadrate = tage.reduce(0) { $0 + ($1 - m) * ($1 - m) }
        guard quadrate > 0 else { return nil }
        return tagesSchwankungKg / quadrate.squareRoot() * kcalJeKg
    }

    /// Verbrauch = gegessene kcal − Gewichtsänderung · 7.700 kcal/kg. Die Gewichtsänderung ist die Steigung einer
    /// Ausgleichsgeraden durch die Wiegungen des Fensters (nicht erster gegen letzten Wert).
    public static func verbrauch(tage: [TagesWerte], gewicht: [Gewichtsmessung], jetzt: Date, kalender: Calendar) -> Verbrauch? {
        let heute = kalender.startOfDay(for: jetzt)
        func nummer(_ datum: String) -> Double? {
            guard let d = VertragsZeit.tag(datum, zone: kalender.timeZone) else { return nil }
            let n = kalender.dateComponents([.day], from: kalender.startOfDay(for: d), to: heute).day ?? 0
            return n >= 0 && n < verbrauchFensterTage ? Double(-n) : nil
        }
        let w: [(t: Double, kg: Double)] = gewicht.compactMap { g in
            guard let kg = g.kg, kg > 20, let t = nummer(g.datum) else { return nil }
            return (t, kg)
        }
        guard w.count >= 2, let tm = mittel(w.map(\.t)), let km = mittel(w.map(\.kg)) else { return nil }
        let quadrate = w.reduce(0) { $0 + ($1.t - tm) * ($1.t - tm) }
        guard quadrate > 0, let erster = w.map(\.t).min(), let letzter = w.map(\.t).max(), letzter - erster >= 3 else { return nil }
        let steigung = w.reduce(0) { $0 + ($1.t - tm) * ($1.kg - km) } / quadrate
        // Gegessen: nur Tage im selben Zeitraum, an denen etwas eingetragen ist (heute läuft noch).
        let essen = tage.compactMap { t -> Double? in
            guard let k = t.kcal, k > 500, let n = nummer(t.datum), n >= erster, n <= letzter, n < 0 else { return nil }
            return k
        }
        guard essen.count >= 3, let gegessen = mittel(essen) else { return nil }
        return Verbrauch(kcal: gegessen - steigung * kcalJeKg, spanne: verbrauchSpanne(wiegeTage: w.map(\.t)) ?? 9999,
                         gegessen: gegessen, trendKgJeWoche: steigung * 7, wiegetage: w.count, esstage: essen.count,
                         spanneTage: Int(letzter - erster) + 1)
    }

    /// - Parameter richtung: Hauptziel aus dem Profil. `nil` = wie bisher (Vorschlag fürs Zunehmen).
    public static func verbrauchAnalyse(tage: [TagesWerte], gewicht: [Gewichtsmessung], zielKcal: Double?,
                                        bandKcal: Double?, richtung: Profil.Hauptziel? = nil, jetzt: Date,
                                        kalender: Calendar) -> Analyse {
        let v = verbrauch(tage: tage, gewicht: gewicht, jetzt: jetzt, kalender: kalender)
        let reife = AnalyseReife(vorhanden: v?.wiegetage ?? gewicht.filter { $0.kg != nil }.suffix(verbrauchFensterTage).count,
                                 noetig: verbrauchWiegetage, einheit: "Wiegetagen")
        var zeilen: [String] = []
        if let v {
            let unten = (v.kcal - v.spanne) / 50, oben = (v.kcal + v.spanne) / 50
            zeilen.append("Du verbrauchst etwa \(Zahlformat.fest((v.kcal / 50).rounded() * 50, stellen: 0)) kcal am Tag "
                          + "(zwischen \(Zahlformat.fest(unten.rounded() * 50, stellen: 0)) und \(Zahlformat.fest(oben.rounded() * 50, stellen: 0))).")
            let trend = v.trendKgJeWoche >= 0 ? "zu" : "ab"
            zeilen.append("Gegessen im Schnitt \(Zahlformat.fest((v.gegessen / 10).rounded() * 10, stellen: 0)) kcal, dabei nimmst du rund "
                          + "\(Zahlformat.fest(abs(v.trendKgJeWoche), stellen: 2)) kg je Woche \(trend).")
            if reife.reif {
                var text: String
                switch richtung {
                case .abnehmen:
                    // Beim Abnehmen nennt die Analyse keine eigene Zahl: Das Limit kommt aus der Zielrechnung, die die
                    // Untergrenze (Grundumsatz) kennt.
                    text = "Daraus leitet Scotty dein Limit ab."
                case .halten:
                    text = "Zum Halten sind das rund \(Zahlformat.fest((v.kcal / 50).rounded() * 50, stellen: 0)) kcal am Tag."
                default:
                    // Zunehmen: ein Viertelkilo je Woche kostet rund 275 kcal am Tag über dem Verbrauch.
                    let vorschlag = ((v.kcal + 0.25 * kcalJeKg / 7) / 50).rounded() * 50
                    text = "Für ein Viertelkilo mehr je Woche wären das rund \(Zahlformat.fest(vorschlag, stellen: 0)) kcal am Tag."
                }
                if let zielKcal { text += " Dein Ziel steht auf \(Zahlformat.fest(zielKcal, stellen: 0))." }
                zeilen.append(text)
            }
        } else {
            zeilen.append("Dafür braucht Scotty Gewicht an mindestens zwei Tagen mit vier Tagen Abstand und das Essen dazwischen.")
        }
        if !reife.reif, let zielKcal {
            zeilen.append("Dein Ziel von \(Zahlformat.fest(zielKcal, stellen: 0)) kcal ist bisher ein Startwert ohne Messung. Sobald der Verbrauch steht, "
                          + "schlägt Scotty hier ein Ziel vor, das aus deinen eigenen Zahlen kommt.")
        }
        if let bandKcal, bandKcal > 800 {
            zeilen.append("Zum Vergleich: Das Band schätzt deinen Verbrauch auf rund \(Zahlformat.fest((bandKcal / 50).rounded() * 50, stellen: 0)) kcal am Tag (Formelwert aus Puls und Bewegung).")
        }
        // Was bringt es? Spanne bei täglichem Wiegen über 14 und 28 Tage.
        let s14 = verbrauchSpanne(wiegeTage: (0..<14).map(Double.init)) ?? 0
        let s28 = verbrauchSpanne(wiegeTage: (0..<28).map(Double.init)) ?? 0
        return Analyse(
            id: "verbrauch", titel: "Verbrauch", symbol: "flame", reife: reife, zeilen: zeilen,
            grenze: "Gerechnet aus Essen und Gewichtsverlauf, ein Kilo zählt als \(Zahlformat.fest(kcalJeKg, stellen: 0)) kcal. Wasser verfälscht das: "
                + "Wer gerade mit Kreatin angefangen hat, lagert ein und sieht den Verbrauch eine Zeit lang zu niedrig.",
            tipps: ["Jeden Morgen nach dem Aufstehen wiegen: nach 14 Tagen stimmt der Verbrauch auf etwa ±\(Zahlformat.fest((s14 / 10).rounded() * 10, stellen: 0)) kcal, "
                        + "nach 28 Tagen auf ±\(Zahlformat.fest((s28 / 10).rounded() * 10, stellen: 0)) kcal.",
                    "Alles eintragen, was du isst und trinkst. Ein vergessener Tag zieht den Verbrauch nach unten."])
    }

    // MARK: - Beste Nacht

    public static let nachtNoetig = 14
    /// Darunter gibt es nichts zu vergleichen, nur die beste Nacht bisher.
    public static let nachtVergleichAb = 6

    struct Nacht {
        var tag: BandTag
        var guete: Double
        var einschlafMin: Double?
        var koffeinMg: Double?
        var kcal: Double?
        var trainiert: Bool?
        var schritte: Double?
    }

    /// Güte einer Nacht: HRV und Schlafdauer hoch, Nachtpuls niedrig – jeweils gegen die eigenen Nächte gemessen.
    static func naechte(band: [BandTag], tage: [TagesWerte], kalender: Calendar) -> [Nacht] {
        let roh = band.filter { $0.schlafMin != nil && ($0.hrvMs != nil || $0.pulsNacht != nil) }
        func z(_ werte: [Double?], _ w: Double?) -> Double {
            let alle = werte.compactMap { $0 }
            guard let w, alle.count >= 2, let m = mittel(alle) else { return 0 }
            let streu = (alle.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(alle.count)).squareRoot()
            return streu > 0 ? (w - m) / streu : 0
        }
        let hrv = roh.map { $0.hrvMs.map(Double.init) }, schlaf = roh.map { $0.schlafMin.map(Double.init) }
        let puls = roh.map { $0.pulsNacht.map(Double.init) }
        let nachDatum = Dictionary(tage.map { ($0.datum, $0) }, uniquingKeysWith: { a, _ in a })
        let bandNachDatum = Dictionary(band.map { ($0.datum, $0) }, uniquingKeysWith: { a, _ in a })
        return roh.enumerated().map { i, t in
            // Was davor war, steht am Vortag (die Nacht gehört zum Tag des Aufwachens).
            var vortag: String?
            if let d = VertragsZeit.tag(t.datum, zone: kalender.timeZone), let v = kalender.date(byAdding: .day, value: -1, to: d) {
                vortag = VertragsZeit.tagText(v, zone: kalender.timeZone)
            }
            let davor = vortag.flatMap { nachDatum[$0] }
            var einschlaf: Double?
            if let von = t.schlafVon {
                let c = kalender.dateComponents([.hour, .minute], from: von)
                let m = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
                einschlaf = m >= 18 * 60 ? m - 18 * 60 : m + 6 * 60   // Minuten nach 18 Uhr
            }
            return Nacht(tag: t, guete: z(hrv, hrv[i]) + z(schlaf, schlaf[i]) - z(puls, puls[i]), einschlafMin: einschlaf,
                         koffeinMg: davor?.koffeinMg, kcal: davor?.kcal, trainiert: davor?.trainiert,
                         schritte: vortag.flatMap { bandNachDatum[$0]?.schritte }.map(Double.init) ?? davor?.schritte)
        }
    }

    static func uhrzeit(nach18 minuten: Double) -> String {
        let m = (Int(minuten.rounded()) + 18 * 60) % (24 * 60)
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    public static func nachtAnalyse(band: [BandTag], tage: [TagesWerte], kalender: Calendar) -> Analyse {
        let alle = naechte(band: band, tage: tage, kalender: kalender)
        let reife = AnalyseReife(vorhanden: alle.count, noetig: nachtNoetig, einheit: "Nächten")
        var zeilen: [String] = []
        if let beste = alle.max(by: { $0.guete < $1.guete }), let min = beste.tag.schlafMin {
            var text = "Beste Nacht bisher: auf den \(beste.tag.datum.suffix(5).split(separator: "-").reversed().joined(separator: ".")). "
                + "mit \(min / 60) h \(min % 60) min Schlaf"
            if let h = beste.tag.hrvMs { text += ", HRV \(h) ms" }
            if let p = beste.tag.pulsNacht { text += ", Nachtpuls \(p)" }
            zeilen.append(text + ".")
        }
        if alle.count >= nachtVergleichAb {
            let sortiert = alle.sorted { $0.guete > $1.guete }
            let n = max(2, sortiert.count / 3)
            let gut = Array(sortiert.prefix(n)), schlecht = Array(sortiert.suffix(n))
            func vergleich(_ wert: (Nacht) -> Double?) -> (Double, Double)? {
                guard let a = mittel(gut.compactMap(wert)), let b = mittel(schlecht.compactMap(wert)),
                      gut.compactMap(wert).count >= 2, schlecht.compactMap(wert).count >= 2 else { return nil }
                return (a, b)
            }
            if let (a, b) = vergleich({ $0.einschlafMin }), abs(a - b) >= 30 {
                zeilen.append("Vor deinen guten Nächten bist du im Schnitt um \(uhrzeit(nach18: a)) eingeschlafen, vor den schlechten um \(uhrzeit(nach18: b)).")
            }
            if let (a, b) = vergleich({ $0.koffeinMg }), abs(a - b) >= 60 {
                zeilen.append("Koffein am Tag davor: \(Zahlformat.fest(a, stellen: 0)) mg vor guten, \(Zahlformat.fest(b, stellen: 0)) mg vor schlechten Nächten.")
            }
            if let (a, b) = vergleich({ $0.kcal }), abs(a - b) >= 300 {
                zeilen.append("Gegessen am Tag davor: \(Zahlformat.fest((a / 50).rounded() * 50, stellen: 0)) kcal vor guten, \(Zahlformat.fest((b / 50).rounded() * 50, stellen: 0)) kcal vor schlechten Nächten.")
            }
            if let (a, b) = vergleich({ $0.schritte }), abs(a - b) >= 2500 {
                zeilen.append("Schritte am Tag davor: \(Zahlformat.fest((a / 100).rounded() * 100, stellen: 0)) vor guten, \(Zahlformat.fest((b / 100).rounded() * 100, stellen: 0)) vor schlechten Nächten.")
            }
            if let (a, b) = vergleich({ $0.trainiert.map { $0 ? 1.0 : 0.0 } }), abs(a - b) >= 0.4 {
                zeilen.append(a > b ? "Nach Trainingstagen schläfst du häufiger gut." : "Nach Trainingstagen schläfst du häufiger schlecht.")
            }
            if zeilen.count <= 1 { zeilen.append("Zwischen guten und schlechten Nächten zeigt sich bisher kein klarer Unterschied.") }
        }
        return Analyse(
            id: "nacht", titel: "Was deine guten Nächte gemeinsam haben", symbol: "moon.stars", reife: reife, zeilen: zeilen,
            grenze: "Verglichen wird das beste Drittel deiner Nächte mit dem schlechtesten. Das zeigt Zusammenhänge, keine Ursachen: "
                + "Wer früh ins Bett geht, hat oft auch sonst einen ruhigeren Tag.",
            tipps: ["Das Band jede Nacht tragen und morgens „Ich bin wach“ bestätigen.",
                    "Kaffee und Energydrinks mit Foto eintragen, dann zählt auch die Uhrzeit des letzten Koffeins.",
                    "Essen vollständig eintragen: Nur so sieht Scotty, ob späte oder große Mahlzeiten deinen Schlaf verändern."])
    }

    // MARK: - Satzpausen

    public static let rundenNoetig = 60
    public static let rundenVergleichAb = 12

    public static func pausenAnalyse(_ runden: [RundenWert]) -> Analyse {
        // Runde mit Pause und mit Wiederholungen dieser und der vorigen Runde desselben Eintrags.
        let nach = Dictionary(grouping: runden, by: \.eintragId)
        var paare: [(pause: Double, abfall: Double)] = []
        for (_, liste) in nach {
            let sortiert = liste.sorted { $0.nummer < $1.nummer }
            for (vor, r) in zip(sortiert, sortiert.dropFirst()) {
                guard let p = r.pauseSek, p > 10, p < 900 else { continue }
                var unterschiede: [Double] = []
                if let a = vor.wiederholungen, let b = r.wiederholungen, a > 0 { unterschiede.append(Double(b - a)) }
                if let a = vor.wiederholungenZweite, let b = r.wiederholungenZweite, a > 0 { unterschiede.append(Double(b - a)) }
                if let m = mittel(unterschiede) { paare.append((Double(p), m)) }
            }
        }
        let mitPause = runden.compactMap { $0.pauseSek.map(Double.init) }.filter { $0 > 10 && $0 < 900 }
        let reife = AnalyseReife(vorhanden: paare.count, noetig: rundenNoetig, einheit: "Runden")
        var zeilen: [String] = []
        if let m = median(mitPause) {
            zeilen.append("Deine Pausen dauern im Mittel \(dauer(m)) min (kürzeste \(dauer(mitPause.min() ?? m)), längste \(dauer(mitPause.max() ?? m))).")
        }
        if let tal = median(runden.map { Double($0.start) }), let spitze = median(runden.map { Double($0.spitze) }) {
            zeilen.append("Vor einer Runde liegt dein Puls im Mittel bei \(Zahlformat.fest(tal, stellen: 0)), in der Spitze bei \(Zahlformat.fest(spitze, stellen: 0)).")
        }
        if paare.count >= rundenVergleichAb, let grenze = median(paare.map(\.pause)) {
            let kurz = paare.filter { $0.pause < grenze }.map(\.abfall), lang = paare.filter { $0.pause >= grenze }.map(\.abfall)
            if let a = mittel(kurz), let b = mittel(lang) {
                func text(_ x: Double) -> String {
                    abs(x) < 0.15 ? "bleiben die Wiederholungen gleich" : "\(x < 0 ? "fallen" : "steigen") die Wiederholungen im Schnitt um \(Zahlformat.fest(abs(x), stellen: 1))"
                }
                zeilen.append("Nach Pausen unter \(dauer(grenze)) min \(text(a)), nach längeren \(text(b)).")
            }
        }
        if zeilen.isEmpty { zeilen.append("Noch keine Runde mit Uhrzeit und Puls. Sie kommen nach dem nächsten Training mit Band.") }
        return Analyse(
            id: "pausen", titel: "Reichen deine Pausen?", symbol: "timer", reife: reife, zeilen: zeilen,
            grenze: "Der Puls allein sagt nicht, ob eine Pause reicht. Aussagekräftig ist, ob nach kurzen Pausen die Wiederholungen "
                + "stärker einbrechen als nach langen. Im Supersatz zählen beide Sätze als eine Runde.",
            tipps: ["Jeden Satz direkt nach dem Satz abhaken. Die Uhrzeit sagt Scotty, welche Pulsspitze zu welcher Runde gehört.",
                    "Das Band im Training tragen und Scotty danach einmal öffnen, damit die Sekundenwerte ankommen.",
                    "Wiederholungen ehrlich eintragen, auch wenn ein Satz schlechter lief."])
    }

    // MARK: - Energie

    public static let markenNoetig = 20

    /// Hält die Energiekurve gegen die Rückmeldungen des Nutzers „sehr müde“ / „viel Energie“. `energie` liefert den Wert der
    /// Kurve zu einem Zeitpunkt (ohne Koffein gerechnet oder mit, wie die Seite Energie) und das Tagesmittel.
    public static func energieAnalyse(marken: [BefindenMarke], koffeinMg: Double?, koffeinSchub: Double?,
                                      kurve: (Date) -> (wert: Double, tagesmittel: Double)?, kalender: Calendar) -> Analyse {
        let reife = AnalyseReife(vorhanden: marken.count, noetig: markenNoetig, einheit: "Rückmeldungen")
        var zeilen: [String] = []
        var treffer = 0, gewertet = 0
        for m in marken {
            guard let k = kurve(m.zeit) else { continue }
            gewertet += 1
            if (m.stufe == .muede) == (k.wert < k.tagesmittel) { treffer += 1 }
        }
        if gewertet > 0 {
            zeilen.append("Die Energiekurve passte zu \(treffer) von \(gewertet) deiner Rückmeldungen.")
        }
        func stunde(_ stufe: BefindenMarke.Stufe) -> String? {
            let minuten = marken.filter { $0.stufe == stufe }.map { m -> Double in
                let c = kalender.dateComponents([.hour, .minute], from: m.zeit)
                return Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
            }
            guard minuten.count >= 3, let m = median(minuten) else { return nil }
            return String(format: "%02d:%02d", Int(m) / 60, Int(m) % 60)
        }
        if let s = stunde(.muede) { zeilen.append("Müde meldest du dich meist gegen \(s) Uhr.") }
        if let s = stunde(.energie) { zeilen.append("Viel Energie meldest du meist gegen \(s) Uhr.") }
        if let mg = koffeinMg, let schub = koffeinSchub, mg >= 20 {
            zeilen.append("Gerade hast du rund \(Zahlformat.fest((mg / 5).rounded() * 5, stellen: 0)) mg Koffein im Körper. Das hebt die Kurve um etwa "
                          + "\(Zahlformat.fest(schub, stellen: 0)) Punkte. Diese Energie ist geliehen: In fünf Stunden ist die Hälfte davon weg.")
        }
        if zeilen.isEmpty { zeilen.append("Noch keine Rückmeldung. Die Kurve ist bisher eine Schablone aus Schlaf und Tageszeit.") }
        return Analyse(
            id: "energie", titel: "Stimmt die Energiekurve für dich?", symbol: "bolt", reife: reife, zeilen: zeilen,
            grenze: "Die Kurve ist eine Schablone aus Aufwachzeit, Schlafschuld und Koffein mit Faustwerten. Deine Rückmeldungen sind "
                + "die einzigen echten Messpunkte dazu. Sie verändern die Kurve noch nicht, sie zeigen nur, wo sie danebenliegt.",
            tipps: ["„Bin sehr müde“ und „Habe viel Energie“ über die Aktionstaste melden, wann immer es deutlich ist.",
                    "Auch die guten Momente melden, nicht nur die Tiefs. Sonst kennt Scotty nur eine Seite."])
    }

    // MARK: - Verbrauch laut Band

    /// Mittlerer Tagesverbrauch laut Band über die letzten vollen Tage mit allen drei Zählern.
    public static func bandVerbrauch(_ band: [BandTag], heute: String) -> Double? {
        let werte = band.filter { $0.datum < heute }.suffix(14).compactMap { t -> Double? in
            guard let grund = t.grundKcal, grund > 500 else { return nil }
            return Double(grund + (t.aktiveKcal ?? 0) + (t.trainingKcal ?? 0))
        }
        return werte.count >= 2 ? mittel(werte) : nil
    }
}
