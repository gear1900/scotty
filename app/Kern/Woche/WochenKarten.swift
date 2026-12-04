import Foundation

// Wochenrückblick als Folge von Karten („Story“). Reine Logik, ohne SwiftUI.
// Zugleich der Vertrag für eine spätere Datei `Stand/woche.json` vom Mac: `WochenRueckblick.lies(_:)`.
// Beim Lesen nachsichtig: fehlende optionale Felder und Listen sind leer bzw. `false`, unbekannte Schlüssel egal.

public struct WochenKarte: Codable, Hashable, Sendable, Identifiable {
    public enum Art: String, Codable, Sendable { case titel, zahl, ziel, naechste }

    public struct Wert: Codable, Hashable, Sendable {
        public var name: String
        public var wert: Double

        public init(name: String, wert: Double) { self.name = name; self.wert = wert }

        enum CodingKeys: String, CodingKey { case name, wert }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            wert = (try? c.decodeIfPresent(Double.self, forKey: .wert)) ?? 0
        }
    }

    public var id: String
    public var art: Art
    /// Kleine Zeile oben, z. B. „Essen“.
    public var kicker: String
    /// Riesenzahl, fertig formatiert, z. B. „2.611“.
    public var zahl: String?
    public var satz: String
    /// Kleiner Zusatz unter dem Satz.
    public var text: String?
    /// Kleine graue Marke, z. B. „lernt noch · 2 von 3 Nächten“.
    public var reife: String?
    /// Senkrechte Balken (z. B. je Tag); leer = keine.
    public var saeulen: [Wert]
    /// Ziellinie zu den Säulen.
    public var linie: Double?
    /// Waagrechte Balken (z. B. Sätze je Muskelgruppe); leer = keine.
    public var reihen: [Wert]
    /// Ganze Karte in der Akzentfarbe (genau eine je Story).
    public var betont: Bool

    public init(id: String, art: Art = .zahl, kicker: String, zahl: String? = nil, satz: String, text: String? = nil,
                reife: String? = nil, saeulen: [Wert] = [], linie: Double? = nil, reihen: [Wert] = [],
                betont: Bool = false) {
        self.id = id; self.art = art; self.kicker = kicker; self.zahl = zahl; self.satz = satz; self.text = text
        self.reife = reife; self.saeulen = saeulen; self.linie = linie; self.reihen = reihen; self.betont = betont
    }

    enum CodingKeys: String, CodingKey {
        case id, art, kicker, zahl, satz, text, reife, saeulen, linie, reihen, betont
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        art = (try? c.decodeIfPresent(Art.self, forKey: .art)) ?? .zahl
        kicker = (try? c.decodeIfPresent(String.self, forKey: .kicker)) ?? ""
        zahl = try? c.decodeIfPresent(String.self, forKey: .zahl)
        satz = (try? c.decodeIfPresent(String.self, forKey: .satz)) ?? ""
        text = try? c.decodeIfPresent(String.self, forKey: .text)
        reife = try? c.decodeIfPresent(String.self, forKey: .reife)
        saeulen = (try? c.decodeIfPresent([Wert].self, forKey: .saeulen)) ?? []
        linie = try? c.decodeIfPresent(Double.self, forKey: .linie)
        reihen = (try? c.decodeIfPresent([Wert].self, forKey: .reihen)) ?? []
        betont = (try? c.decodeIfPresent(Bool.self, forKey: .betont)) ?? false
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? "\(art.rawValue)-\(kicker)"
    }
}

public struct WochenRueckblick: Codable, Hashable, Sendable {
    /// `JJJJ-MM-TT` (Montag)
    public var von: String
    /// `JJJJ-MM-TT` (Sonntag)
    public var bis: String
    public var karten: [WochenKarte]

    public init(von: String, bis: String, karten: [WochenKarte]) {
        self.von = von; self.bis = bis; self.karten = karten
    }

    enum CodingKeys: String, CodingKey { case von, bis, karten }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        von = (try? c.decodeIfPresent(String.self, forKey: .von)) ?? ""
        bis = (try? c.decodeIfPresent(String.self, forKey: .bis)) ?? ""
        karten = (try? c.decodeIfPresent([WochenKarte].self, forKey: .karten)) ?? []
    }

    /// Liest `Stand/woche.json`. `nil`, wenn die Daten kein passendes JSON sind oder keine Karte enthalten.
    public static func lies(_ daten: Data) -> WochenRueckblick? {
        guard let r = try? JSONFormat.dekodierer(.vertrag).decode(WochenRueckblick.self, from: daten), !r.karten.isEmpty else { return nil }
        return r
    }
}

public enum WochenKarten {
    static let tagNamen = Wochentage.kurzAbMontag
    static let monate = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September",
                         "Oktober", "November", "Dezember"]
    /// Toleranz beim Halten (± kcal), wie `ZielRechnung.halteSpanne`.
    static let spanne = 150.0

    // MARK: Formate


    /// „5 h 25 min“
    static func dauer(minuten: Double) -> String {
        let m = Int(minuten.rounded())
        return "\(m / 60) h \(m % 60) min"
    }

    // MARK: Woche

    /// Montag der zuletzt abgeschlossenen Kalenderwoche (immer die Woche vor der laufenden).
    public static func montagDerLetztenWoche(jetzt: Date, kalender: Calendar) -> Date {
        let heute = kalender.startOfDay(for: jetzt)
        let wochentag = kalender.component(.weekday, from: heute) // 1 = Sonntag
        let zurueck = (wochentag + 5) % 7 // Montag = 0
        let dieseWoche = kalender.date(byAdding: .day, value: -zurueck, to: heute) ?? heute
        return kalender.date(byAdding: .day, value: -7, to: dieseWoche) ?? dieseWoche
    }

    static func tage(ab montag: Date, kalender: Calendar) -> [String] {
        (0..<7).map { i in
            let d = kalender.date(byAdding: .day, value: i, to: montag) ?? montag
            return VertragsZeit.tagText(d, zone: kalender.timeZone)
        }
    }

    static func wochenNummer(_ montag: Date, kalender: Calendar) -> Int {
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = kalender.timeZone
        let donnerstag = kalender.date(byAdding: .day, value: 3, to: montag) ?? montag
        return iso.component(.weekOfYear, from: donnerstag)
    }

    /// „16. bis 22. November“ bzw. „29. Dezember bis 4. Januar“
    static func zeitraumText(montag: Date, kalender: Calendar) -> String {
        let sonntag = kalender.date(byAdding: .day, value: 6, to: montag) ?? montag
        let a = kalender.dateComponents([.day, .month], from: montag)
        let b = kalender.dateComponents([.day, .month], from: sonntag)
        let monatB = monate[max(0, min(11, (b.month ?? 1) - 1))]
        if a.month == b.month { return "\(a.day ?? 1). bis \(b.day ?? 1). \(monatB)" }
        let monatA = monate[max(0, min(11, (a.month ?? 1) - 1))]
        return "\(a.day ?? 1). \(monatA) bis \(b.day ?? 1). \(monatB)"
    }

    // MARK: Hilfen

    static func aufzaehlung(_ teile: [String]) -> String {
        switch teile.count {
        case 0: return ""
        case 1: return teile[0]
        default: return teile.dropLast().joined(separator: ", ") + " und " + teile[teile.count - 1]
        }
    }

    static func grobeGruppe(_ m: Muskel) -> String {
        switch m {
        case .brust: "Brust"
        case .schulterVorn, .schulterSeite, .schulterHinten: "Schultern"
        case .bizeps, .trizeps, .armbeuger, .unterarme: "Arme"
        case .bauch: "Bauch"
        case .obererRuecken, .lat, .untererRuecken: "Rücken"
        case .gesaess, .quadrizeps, .adduktoren, .beinbeuger, .waden: "Beine"
        }
    }

    /// Gleicher Name oder Teiltreffer („Klimmzüge“ ↔ „Klimmzug“).
    static func passt(_ uebung: String, zu ziel: String) -> Bool {
        // Ohne Umlaute vergleichen, sonst trennt die Mehrzahl („Klimmzüge“) vom Ziel („Klimmzug“).
        func schlicht(_ s: String) -> String {
            Textform.ohneAkzente(Textform.kompakt(s))
        }
        let a = schlicht(uebung)
        let b = schlicht(ziel)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b { return true }
        guard min(a.count, b.count) >= 4 else { return false }
        if a.contains(b) || b.contains(a) { return true }
        // Mehrzahl-Endungen: gleicher Anfang bis auf die letzten zwei Zeichen des kürzeren Namens.
        let stamm = min(a.count, b.count) - 1
        return stamm >= 5 && a.prefix(stamm) == b.prefix(stamm)
    }

    // MARK: Bauen

    /// - befinden, schlafbedarfMin: nur für die Karten der Nebenziele „Mehr Energie“ und „Besser schlafen“.
    public static func bauen(stand: Stand?, band: [BandTag], profil: Profil, ziele: TagesZiele,
                             befinden: [BefindenMarke] = [], schlafbedarfMin: Int = 480,
                             jetzt: Date, kalender: Calendar) -> WochenRueckblick? {
        let montag = montagDerLetztenWoche(jetzt: jetzt, kalender: kalender)
        let woche = tage(ab: montag, kalender: kalender)
        let imRahmen = Set(woche)
        func tagesName(_ datum: String) -> String? { woche.firstIndex(of: datum).map { tagNamen[$0] } }

        // Essen
        let essTage: [TagesWerte] = (stand?.tage ?? []).filter { imRahmen.contains($0.datum) && ($0.kcal ?? 0) > 0 }
            .sorted { $0.datum < $1.datum }
        let kcalWerte = essTage.compactMap(\.kcal)
        let kcalSchnitt: Double? = kcalWerte.isEmpty ? nil : kcalWerte.reduce(0, +) / Double(kcalWerte.count)
        let kcalZiel: Double? = (ziele.kcal ?? 0) > 0 ? ziele.kcal : nil
        func getroffen(_ kcal: Double, _ ziel: Double) -> Bool {
            switch ziele.kcalArt {
            case .mindestens: return kcal >= ziel
            case .hoechstens: return kcal <= ziel && kcal >= ziel * 0.8   // sehr wenig zählt nicht als getroffen
            case .bereich: return abs(kcal - ziel) <= spanne
            }
        }
        let treffer: Int? = kcalZiel.map { z in kcalWerte.filter { getroffen($0, z) }.count }
        let eiweissZiel: Double? = (ziele.eiweissG ?? 0) > 0 ? ziele.eiweissG : nil
        let eiweissWerte = essTage.compactMap(\.eiweissG).filter { $0 > 0 }
        let eiweissVerfehlt: Int = eiweissZiel.map { z in eiweissWerte.filter { $0 < z }.count } ?? 0
        let eiweissZuWenig = eiweissZiel != nil && eiweissWerte.count >= 2 && eiweissVerfehlt * 2 > eiweissWerte.count

        // Training
        let einheiten = (stand?.training.einheiten ?? []).filter { imRahmen.contains($0.datum) }
        var saetzeGesamt = 0
        var reihenfolge: [String] = []
        var saetzeJe: [String: Int] = [:]
        var anzeige: [String: String] = [:]
        func gruppeMerken(_ name: String) {
            let k = name.lowercased()
            if anzeige[k] == nil { anzeige[k] = name; reihenfolge.append(k) }
        }
        if let training = stand?.training {
            for k in training.katalog { if let g = k.muskelgruppe, !g.isEmpty { gruppeMerken(g) } }
            for u in training.uebungen { if let g = u.muskelgruppe, !g.isEmpty { gruppeMerken(g) } }
            let bekannt = MuskelRechnung.gruppen(training)
            for e in einheiten {
                for u in e.uebungen where !u.saetze.isEmpty {
                    saetzeGesamt += u.saetze.count
                    var gefunden: String? = bekannt[u.uebung.lowercased()]
                    if gefunden == nil, let m = MuskelRechnung.muskeln(uebung: u.uebung, gruppe: nil).haupt.first {
                        gefunden = grobeGruppe(m)
                    }
                    guard let gruppe = gefunden else { continue }
                    gruppeMerken(gruppe)
                    saetzeJe[gruppe.lowercased(), default: 0] += u.saetze.count
                }
            }
        }
        let nullGruppen: [String] = einheiten.isEmpty ? []
            : reihenfolge.filter { (saetzeJe[$0] ?? 0) == 0 }.compactMap { anzeige[$0] }

        // Schlaf
        var naechte: [(name: String, minuten: Double)] = []
        for b in band.sorted(by: { $0.datum < $1.datum }) where (b.schlafMin ?? 0) > 0 {
            if let n = tagesName(b.datum) { naechte.append((name: n, minuten: Double(b.schlafMin ?? 0))) }
        }
        if naechte.isEmpty {
            for t in (stand?.tage ?? []).sorted(by: { $0.datum < $1.datum }) where (t.schlafMin ?? 0) > 0 {
                if let n = tagesName(t.datum) { naechte.append((name: n, minuten: t.schlafMin ?? 0)) }
            }
        }
        let schlafSchnitt: Double? = naechte.isEmpty ? nil
            : naechte.map { $0.minuten }.reduce(0, +) / Double(naechte.count)

        guard !essTage.isEmpty || !einheiten.isEmpty || !naechte.isEmpty else { return nil }

        var karten: [WochenKarte] = []

        // 1. Titel
        let kw = wochenNummer(montag, kalender: kalender)
        karten.append(WochenKarte(id: "titel", art: .titel,
                                  kicker: "KW \(kw) · \(zeitraumText(montag: montag, kalender: kalender))",
                                  zahl: nil, satz: "Deine Woche.", text: "Tippe rechts für weiter, links für zurück."))

        // 2. Essen
        if let schnitt = kcalSchnitt {
            var satz = "kcal am Tag."
            if let z = kcalZiel {
                switch ziele.kcalArt {
                case .mindestens: satz += " Das sind \(Zahlformat.zahl(schnitt / z * 100)) % deines Ziels."
                case .hoechstens: satz += " Dein Limit liegt bei \(Zahlformat.zahl(z))."
                case .bereich: satz += " Dein Ziel liegt bei \(Zahlformat.zahl(z))."
                }
            }
            var teile: [String] = []
            if !eiweissWerte.isEmpty {
                teile.append("Eiweiß im Schnitt \(Zahlformat.zahl(eiweissWerte.reduce(0, +) / Double(eiweissWerte.count))) g.")
            }
            if let t = treffer {
                let verb = ziele.kcalArt == .hoechstens ? "eingehalten" : "erreicht"
                teile.append("Dein Kalorienziel war an \(t) von \(kcalWerte.count) Tagen \(verb).")
            }
            if essTage.count >= 3, let hoch = essTage.max(by: { ($0.kcal ?? 0) < ($1.kcal ?? 0) }),
               let tief = essTage.min(by: { ($0.kcal ?? 0) < ($1.kcal ?? 0) }), hoch.datum != tief.datum {
                teile.append("Am meisten am \(tagesName(hoch.datum) ?? "") (\(Zahlformat.zahl(hoch.kcal ?? 0))), am wenigsten am "
                             + "\(tagesName(tief.datum) ?? "") (\(Zahlformat.zahl(tief.kcal ?? 0))).")
            }
            let saeulen: [WochenKarte.Wert] = essTage.compactMap { t in
                tagesName(t.datum).map { WochenKarte.Wert(name: $0, wert: t.kcal ?? 0) }
            }
            karten.append(WochenKarte(id: "essen", kicker: "Essen", zahl: Zahlformat.zahl(schnitt), satz: satz,
                                      text: teile.isEmpty ? nil : teile.joined(separator: " "),
                                      saeulen: saeulen, linie: kcalZiel))
        }

        // 3. Training
        if !einheiten.isEmpty {
            let n = einheiten.count
            let satz = "\(n == 1 ? "Einheit" : "Einheiten"), \(saetzeGesamt) \(saetzeGesamt == 1 ? "Satz" : "Sätze")."
            let mitSaetzen: [String] = reihenfolge.enumerated()
                .filter { (saetzeJe[$0.element] ?? 0) > 0 }
                .sorted { a, b in
                    let sa = saetzeJe[a.element] ?? 0, sb = saetzeJe[b.element] ?? 0
                    return sa != sb ? sa > sb : a.offset < b.offset
                }
                .map(\.element)
            let ohne: [String] = reihenfolge.filter { (saetzeJe[$0] ?? 0) == 0 }
            let reihen: [WochenKarte.Wert] = (mitSaetzen + ohne).prefix(6).map {
                WochenKarte.Wert(name: anzeige[$0] ?? $0, wert: Double(saetzeJe[$0] ?? 0))
            }
            var textTeile: [String] = []
            let bewegt = einheiten.flatMap(\.uebungen).flatMap(\.saetze).volumenKg
            if bewegt > 0 { textTeile.append("Zusammen \(Zahlformat.zahl(bewegt)) kg bewegt.") }
            if !nullGruppen.isEmpty {
                textTeile.append(nullGruppen.count == 1 ? "\(nullGruppen[0]) kam diese Woche nicht dran."
                                                        : "\(aufzaehlung(nullGruppen)) kamen diese Woche nicht dran.")
            }
            let text: String? = textTeile.isEmpty ? nil : textTeile.joined(separator: " ")
            karten.append(WochenKarte(id: "training", kicker: "Training", zahl: "\(n)", satz: satz, text: text,
                                      reihen: reihen))
        }

        // 4. Bestwert der Woche und Ziel: genau eine der beiden Karten ist die betonte.
        let ziel = zielKarte(stand: stand, profil: profil, einheiten: einheiten, woche: woche, kalender: kalender)
        if var k = bestwertKarte(stand: stand, einheiten: einheiten, wochenAnfang: woche[0]) {
            k.betont = ziel == nil
            karten.append(k)
        }
        if let ziel { karten.append(ziel) }

        // 4b. Nebenziele „Besser schlafen“ und „Mehr Energie“: je gewähltem Ziel eine Karte mit Befund und einem Tipp.
        if profil.nebenziele.contains(.schlaf) || profil.nebenziele.contains(.energie) {
            var wochenNaechte: [Nacht] = band.filter { imRahmen.contains($0.datum) && ($0.schlafMin ?? 0) > 0 }
                .sorted { $0.datum < $1.datum }
                .map { Nacht(datum: $0.datum, minuten: Double($0.schlafMin ?? 0), eingeschlafen: $0.schlafVon) }
            if wochenNaechte.isEmpty {
                wochenNaechte = (stand?.tage ?? []).filter { imRahmen.contains($0.datum) && ($0.schlafMin ?? 0) > 0 }
                    .sorted { $0.datum < $1.datum }.map { Nacht(datum: $0.datum, minuten: $0.schlafMin ?? 0, eingeschlafen: nil) }
            }
            let wochenTage = (stand?.tage ?? []).filter { imRahmen.contains($0.datum) }
            if profil.nebenziele.contains(.schlaf) {
                karten.append(schlafKarte(naechte: wochenNaechte, bedarfMin: schlafbedarfMin, tage: wochenTage, ziele: ziele,
                                          kalender: kalender))
            }
            if profil.nebenziele.contains(.energie) {
                karten.append(energieKarte(naechte: wochenNaechte, befinden: befinden, woche: woche, tage: wochenTage,
                                           ziele: ziele, kalender: kalender))
            }
        }

        // 5. Schlaf
        if let schnitt = schlafSchnitt {
            let hrv = band.filter { imRahmen.contains($0.datum) }.compactMap { $0.hrvMs }.filter { $0 > 0 }
            var schlafTeile: [String] = []
            if naechte.count >= 3, let lang = naechte.max(by: { $0.minuten < $1.minuten }),
               let kurz = naechte.min(by: { $0.minuten < $1.minuten }), lang.minuten - kurz.minuten >= 20 {
                schlafTeile.append("Längste Nacht \(lang.name) mit \(dauer(minuten: lang.minuten)), kürzeste \(kurz.name) mit \(dauer(minuten: kurz.minuten)).")
            }
            if !hrv.isEmpty { schlafTeile.append("HRV im Schnitt \(Zahlformat.zahl(Double(hrv.reduce(0, +)) / Double(hrv.count))) ms.") }
            let hrvText: String? = schlafTeile.isEmpty ? nil : schlafTeile.joined(separator: " ")
            let saeulen: [WochenKarte.Wert] = naechte.map {
                WochenKarte.Wert(name: $0.name, wert: ($0.minuten / 60 * 10).rounded() / 10)
            }
            karten.append(WochenKarte(
                id: "schlaf", kicker: "Schlaf", zahl: dauer(minuten: schnitt), satz: "im Schnitt.", text: hrvText,
                reife: naechte.count < 3 ? "lernt noch · \(naechte.count) von 3 Nächten" : nil, saeulen: saeulen))
        }

        // 5b. Gewicht (wenn die Ziel-Karte es nicht schon zeigt): letzte Messung der Woche gegen die davor.
        if ziel == nil {
            let messungen = (stand?.gewicht ?? []).filter { ($0.kg ?? 0) > 0 }.sorted { $0.datum < $1.datum }
            if let letzte = messungen.last(where: { imRahmen.contains($0.datum) }), let kg = letzte.kg {
                var satz = "kg am \(tagesName(letzte.datum) ?? "Ende der Woche")."
                var text: String?
                if let davor = messungen.last(where: { $0.datum < woche[0] }), let alt = davor.kg {
                    let diff = ((kg - alt) * 10).rounded() / 10
                    satz = diff == 0 ? "kg. Unverändert zur Woche davor."
                        : "kg. Das sind \(Zahlformat.zahl(abs(diff), stellen: 1)) kg \(diff > 0 ? "mehr" : "weniger") als davor."
                    text = "Verglichen mit der letzten Messung vor dieser Woche."
                }
                let wiegetage = messungen.filter { imRahmen.contains($0.datum) }
                karten.append(WochenKarte(id: "gewicht", kicker: "Gewicht", zahl: Zahlformat.zahl(kg, stellen: 1), satz: satz, text: text,
                                          saeulen: wiegetage.count >= 3 ? wiegetage.compactMap { m in
                                              tagesName(m.datum).map { WochenKarte.Wert(name: $0, wert: m.kg ?? 0) }
                                          } : []))
            }
        }

        // 5c. Schritte
        let schrittTage = (stand?.tage ?? []).filter { imRahmen.contains($0.datum) && ($0.schritte ?? 0) > 0 }.sorted { $0.datum < $1.datum }
        if schrittTage.count >= 3 {
            let werte = schrittTage.compactMap(\.schritte)
            let schnitt = werte.reduce(0, +) / Double(werte.count)
            let schrittZiel = (ziele.schritte ?? 0) > 0 ? ziele.schritte : nil
            let text = schrittZiel.map { z in "An \(werte.filter { $0 >= z }.count) von \(werte.count) Tagen über deinem Ziel von \(Zahlformat.zahl(z))." }
            karten.append(WochenKarte(id: "schritte", kicker: "Bewegung", zahl: Zahlformat.zahl(schnitt), satz: "Schritte am Tag.", text: text,
                                      saeulen: schrittTage.compactMap { t in
                                          tagesName(t.datum).map { WochenKarte.Wert(name: $0, wert: t.schritte ?? 0) }
                                      }, linie: schrittZiel))
        }

        // 5d. Koffein
        let koffeinTage = (stand?.tage ?? []).filter { imRahmen.contains($0.datum) && ($0.koffeinMg ?? 0) > 0 }.sorted { $0.datum < $1.datum }
        if koffeinTage.count >= 3 {
            let werte = koffeinTage.compactMap(\.koffeinMg)
            let schnitt = werte.reduce(0, +) / Double(werte.count)
            let grenze = (ziele.koffeinMgMax ?? 0) > 0 ? ziele.koffeinMgMax : nil
            let text = grenze.map { g -> String in
                let drueber = werte.filter { $0 > g }.count
                return drueber == 0 ? "An allen \(werte.count) Tagen unter deiner Grenze von \(Zahlformat.zahl(g)) mg."
                                    : "An \(drueber) von \(werte.count) Tagen über deiner Grenze von \(Zahlformat.zahl(g)) mg."
            }
            karten.append(WochenKarte(id: "koffein", kicker: "Koffein", zahl: Zahlformat.zahl(schnitt), satz: "mg am Tag.", text: text,
                                      saeulen: koffeinTage.compactMap { t in
                                          tagesName(t.datum).map { WochenKarte.Wert(name: $0, wert: t.koffeinMg ?? 0) }
                                      }))
        }

        // 6. Aufgefallen
        if eiweissZuWenig, let z = eiweissZiel {
            karten.append(WochenKarte(id: "aufgefallen", kicker: "Aufgefallen", zahl: "\(eiweissVerfehlt)",
                                      satz: "Tage unter deinem Eiweißziel von \(Zahlformat.zahl(z)) g.",
                                      text: "Von \(eiweissWerte.count) Tagen mit Einträgen."))
        } else if essTage.count >= 2,
                  let hoch = essTage.max(by: { ($0.kcal ?? 0) < ($1.kcal ?? 0) }),
                  let tief = essTage.min(by: { ($0.kcal ?? 0) < ($1.kcal ?? 0) }),
                  (hoch.kcal ?? 0) - (tief.kcal ?? 0) > 800 {
            let abstand = (hoch.kcal ?? 0) - (tief.kcal ?? 0)
            karten.append(WochenKarte(
                id: "aufgefallen", kicker: "Aufgefallen", zahl: Zahlformat.zahl(abstand),
                satz: "kcal zwischen deinem kleinsten und größten Tag.",
                text: "Größter Tag: \(tagesName(hoch.datum) ?? "") mit \(Zahlformat.zahl(hoch.kcal ?? 0)). "
                    + "Kleinster: \(tagesName(tief.datum) ?? "") mit \(Zahlformat.zahl(tief.kcal ?? 0))."))
        }

        // 7. Nächste Woche: genau eine Sache
        var satz = "Eine Sache: genau so weitermachen."
        var text: String? = "Was du gemacht hast, trägt. Mach damit weiter."
        if let g = nullGruppen.first {
            satz = "Eine Sache: \(g) wieder mitnehmen."
            text = "\(g) kam diese Woche nicht dran."
        } else if let t = treffer, let z = kcalZiel, kcalWerte.count >= 3, t * 2 < kcalWerte.count {
            switch ziele.kcalArt {
            case .mindestens:
                satz = "Eine Sache: ein bisschen mehr essen."
                text = "Dein Ziel liegt bei \(Zahlformat.zahl(z)) kcal. Ein zusätzlicher Snack am Tag bringt dich näher heran."
            case .hoechstens:
                satz = "Eine Sache: dein Limit im Blick behalten."
                text = "Es muss nicht jeden Tag klappen. Schau, ob du an ein, zwei Tagen mehr in die Nähe von "
                    + "\(Zahlformat.zahl(z)) kcal kommst."
            case .bereich:
                satz = "Eine Sache: gleichmäßiger essen."
                text = "Die Tage lagen weit auseinander. Ähnliche Tage helfen, bei \(Zahlformat.zahl(z)) kcal zu bleiben."
            }
        } else if eiweissZuWenig, let z = eiweissZiel {
            satz = "Eine Sache: mehr Eiweiß."
            text = "Dein Ziel liegt bei \(Zahlformat.zahl(z)) g am Tag. Ein eiweißreicher Baustein pro Mahlzeit reicht oft."
        } else if let s = schlafSchnitt, naechte.count >= 3, s < 420 {
            satz = "Eine Sache: früher ins Bett."
            text = "Im Schnitt waren es \(dauer(minuten: s)). Schon eine halbe Stunde früher hilft."
        }
        karten.append(WochenKarte(id: "naechste", art: .naechste, kicker: "Nächste Woche", zahl: nil, satz: satz,
                                  text: text))

        return WochenRueckblick(von: woche[0], bis: woche[6], karten: karten)
    }

    /// Karte „Neuer Bestwert“ (schwerster Satz einer Übung über allem, was davor war), sonst „Stärkster Satz“ der
    /// Woche. `nil`, wenn die Woche keine Sätze mit Gewicht hat.
    static func bestwertKarte(stand: Stand?, einheiten: [Einheit], wochenAnfang: String) -> WochenKarte? {
        struct Spitze { var name: String; var kg: Double; var wiederholungen: Int }
        var woche: [String: Spitze] = [:]
        for u in einheiten.flatMap(\.uebungen) {
            for s in u.saetze {
                guard let kg = s.gewichtKg, kg > 0 else { continue }
                let k = Textform.kompakt(u.uebung)
                if let alt = woche[k], (alt.kg, alt.wiederholungen) >= (kg, s.wiederholungen) { continue }
                woche[k] = Spitze(name: u.uebung, kg: kg, wiederholungen: s.wiederholungen)
            }
        }
        guard !woche.isEmpty else { return nil }
        // Was vor dieser Woche das Schwerste je Übung war (aus den Einheiten und dem Verlauf der Übungen).
        var davor: [String: Double] = [:]
        for e in (stand?.training.einheiten ?? []) where e.datum < wochenAnfang {
            for u in e.uebungen {
                let k = Textform.kompakt(u.uebung)
                for s in u.saetze { if let kg = s.gewichtKg, kg > (davor[k] ?? 0) { davor[k] = kg } }
            }
        }
        for u in (stand?.training.uebungen ?? []) {
            let k = Textform.kompakt(u.uebung)
            for p in u.verlauf where p.datum < wochenAnfang {
                if let kg = p.bestesGewichtKg, kg > (davor[k] ?? 0) { davor[k] = kg }
            }
        }
        let neue = woche.filter { k, s in (davor[k] ?? 0) > 0 && s.kg > (davor[k] ?? 0) }
            .sorted { a, b in a.value.kg / (davor[a.key] ?? 1) > b.value.kg / (davor[b.key] ?? 1) }
        if let beste = neue.first {
            var text = "Vorher \(Zahlformat.zahl(davor[beste.key] ?? 0, stellen: 2)) kg."
            let weitere = neue.dropFirst().map(\.value.name)
            if !weitere.isEmpty {
                text += weitere.count == 1 ? " Dazu ein weiterer Bestwert: \(weitere[0])."
                                           : " Dazu \(weitere.count) weitere Bestwerte: \(aufzaehlung(Array(weitere.prefix(3))))."
            }
            return WochenKarte(id: "bestwert", kicker: "Neuer Bestwert", zahl: Zahlformat.zahl(beste.value.kg, stellen: 2),
                               satz: "kg bei \(beste.value.name).", text: text)
        }
        guard let staerkster = woche.values.max(by: { $0.kg < $1.kg }) else { return nil }
        return WochenKarte(id: "bestwert", kicker: "Stärkster Satz", zahl: Zahlformat.zahl(staerkster.kg, stellen: 2),
                           satz: "kg bei \(staerkster.name).",
                           text: "\(staerkster.wiederholungen) \(staerkster.wiederholungen == 1 ? "Wiederholung" : "Wiederholungen").")
    }

    /// Karte „Dein Ziel“ (Übung oder Hauptziel), sonst `nil`.
    static func zielKarte(stand: Stand?, profil: Profil, einheiten: [Einheit], woche: [String],
                          kalender: Calendar) -> WochenKarte? {
        if profil.nebenziele.contains(.uebung),
           let ziel = profil.zieluebung?.trimmingCharacters(in: .whitespacesAndNewlines), !ziel.isEmpty {
            let saetze = einheiten.flatMap(\.uebungen).filter { passt($0.uebung, zu: ziel) }.flatMap(\.saetze)
            if !saetze.isEmpty {
                let kicker = "Dein Ziel: \(ziel) schaffen"
                let maxKg = saetze.compactMap(\.gewichtKg).max() ?? 0
                if maxKg > 0 {
                    return WochenKarte(id: "ziel", art: .ziel, kicker: kicker, zahl: Zahlformat.zahl(maxKg, stellen: 2),
                                       satz: "kg im besten Satz.", betont: true)
                }
                let reps = saetze.map(\.wiederholungen).max() ?? 0
                return WochenKarte(id: "ziel", art: .ziel, kicker: kicker, zahl: "\(reps)",
                                   satz: "Wiederholungen am Stück.", betont: true)
            }
        }
        if let haupt = profil.hauptziel, let ende = VertragsZeit.tag(woche[6], zone: kalender.timeZone),
           let anfang = kalender.date(byAdding: .day, value: -13, to: ende) {
            let von = VertragsZeit.tagText(anfang, zone: kalender.timeZone)
            let bis = woche[6]
            let messungen = (stand?.gewicht ?? []).filter { $0.datum >= von && $0.datum <= bis && ($0.kg ?? 0) > 0 }
                .sorted { $0.datum < $1.datum }
            if messungen.count >= 2, let a = messungen.first?.kg, let b = messungen.last?.kg {
                let diff = ((b - a) * 10).rounded() / 10
                let zahlText: String
                if diff > 0 { zahlText = "+" + Zahlformat.zahl(diff, stellen: 1) }
                else if diff < 0 { zahlText = "−" + Zahlformat.zahl(-diff, stellen: 1) }
                else { zahlText = "0" }
                return WochenKarte(id: "ziel", art: .ziel, kicker: "Dein Ziel: \(haupt.titel)", zahl: zahlText,
                                   satz: "kg in zwei Wochen.", betont: true)
            }
        }
        return nil
    }
}
