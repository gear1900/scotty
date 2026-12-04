import Foundation

// Spur C: Scotty schreibt nach Apple Health (Essen, Getränke, Gewicht, Körperfett), nur wenn der Schalter
// „In Apple Health schreiben“ an ist. Vertrag 1.30.
//
// Drei Schichten, damit es testbar bleibt:
//  1. `HealthSchreibRechnung.soll`: reine Funktion, was nach Health gehört (je Sync-Kennung).
//  2. `HealthSchreibRechnung.abgleich`: Soll gegen zuletzt Geschriebenes → schreiben, ersetzen, löschen.
//  3. `HealthSchreiber`: das eigentliche Schreiben (`HealthKitSchreiber` auf dem iPhone, im Test eine gespielte Quelle).

/// Nährwerte und Wasser einer Mahlzeit, in den Einheiten von Health (kcal, g, mg, ml). Fehlt ein Wert: nicht schreiben.
public struct HealthMahlzeit: Codable, Hashable, Sendable {
    public var kcal: Double?
    public var eiweissG: Double?
    public var kohlenhydrateG: Double?
    public var fettG: Double?
    public var koffeinMg: Double?
    public var wasserMl: Double?

    public init(kcal: Double? = nil, eiweissG: Double? = nil, kohlenhydrateG: Double? = nil, fettG: Double? = nil,
                koffeinMg: Double? = nil, wasserMl: Double? = nil) {
        self.kcal = kcal; self.eiweissG = eiweissG; self.kohlenhydrateG = kohlenhydrateG; self.fettG = fettG
        self.koffeinMg = koffeinMg; self.wasserMl = wasserMl
    }

    var leer: Bool { [kcal, eiweissG, kohlenhydrateG, fettG, koffeinMg, wasserMl].allSatisfy { ($0 ?? 0) <= 0 } }
}

public enum HealthInhalt: Codable, Hashable, Sendable {
    case mahlzeit(HealthMahlzeit)
    case gewicht(kg: Double)
    /// Anteil von 0 bis 1 (Health: Prozent als Bruch).
    case koerperfett(anteil: Double)
    /// Schritte vom Band in einem Zeitstück ab `zeit` (Health entscheidet je Zeitabschnitt zwischen Band und iPhone
    /// nach der Reihenfolge der Datenquellen, die der Nutzer in der Health-App einstellt).
    case schritte(anzahl: Int, sekunden: Int)
}

/// Was nach Health soll: eine Sync-Kennung mit Inhalt und Revision.
public struct HealthWunsch: Codable, Hashable, Sendable {
    public var kennung: String
    public var revision: Int
    public var zeit: Date
    public var inhalt: HealthInhalt
}

/// Eine Probe, die geschrieben wird. `version` steigt bei jeder Änderung (Metadaten `HKMetadataKeySyncVersion`).
public struct HealthProbe: Hashable, Sendable {
    public var kennung: String
    public var version: Int
    public var zeit: Date
    public var inhalt: HealthInhalt
    /// Gibt es schon eine ältere Fassung, die diese ersetzt?
    public var ersetzt: Bool
}

public enum HealthAktion: Hashable, Sendable {
    case schreiben(HealthProbe)
    case loeschen(kennung: String)
}

/// Was beim letzten Mal in Health ankam (`health-geschrieben.json` im App-Ordner).
public struct HealthGeschrieben: Codable, Hashable, Sendable {
    public var version: Int
    public var zeit: Date
    public var inhalt: HealthInhalt
}

/// Ein Messwert der Waage in der Form, die das Schreiben braucht. `ausHealth`: Der Wert stammt selbst aus Health
/// und wird nie zurückgeschrieben (keine Schleife).
public struct WaagenWert: Hashable, Sendable {
    public var zeit: Date
    public var gewichtKg: Double
    /// Körperfett in Prozent (z. B. 18,5).
    public var koerperfettProzent: Double?
    public var ausHealth: Bool

    public init(zeit: Date, gewichtKg: Double, koerperfettProzent: Double? = nil, ausHealth: Bool = false) {
        self.zeit = zeit; self.gewichtKg = gewichtKg; self.koerperfettProzent = koerperfettProzent; self.ausHealth = ausHealth
    }

    public init(_ m: WaagenMessung) {
        self.init(zeit: m.zeit, gewichtKg: m.gewichtKg, koerperfettProzent: m.koerperfett)
    }
}

public struct HealthSoll: Sendable {
    public var wuensche: [HealthWunsch] = []
    /// Kennungen, die sicher nicht mehr nach Health gehören (Eintrag gelöscht, Auswertung ohne Essen).
    public var entfernt: Set<String> = []
    /// Alle Kennungen der Waage (auch ältere als das Zeitfenster): Was die Waage nicht mehr kennt, wird gelöscht.
    public var waageKennungen: Set<String> = []

    public init() {}
}

/// Das Schreiben selbst. `HealthKitSchreiber` auf dem iPhone, im Test eine gespielte Quelle.
public protocol HealthSchreiber: Sendable {
    var verfuegbar: Bool { get }
    /// Zeigt den Erlaubnis-Dialog zum Schreiben. Gibt zurück, ob das Schreiben erlaubt ist.
    func schreibErlaubnisAnfragen() async throws -> Bool
    /// Schreibt die Probe; gibt es unter der Kennung schon eine, ersetzt sie diese.
    func schreibe(_ probe: HealthProbe) async throws
    /// Löscht alles, was diese App unter der Sync-Kennung geschrieben hat.
    func loesche(kennung: String) async throws
}

public enum HealthSchreibRechnung {
    public static let essenVorsatz = "scotty.essen."
    public static let gewichtVorsatz = "scotty.gewicht."
    public static let fettVorsatz = "scotty.koerperfett."
    public static let schritteVorsatz = "scotty.schritte."
    /// Waage: höchstens so alte Messungen nach Health schreiben (beim ersten Einschalten kein ganzes Archiv).
    public static let waageTage = 30.0
    /// Ein Getränk mit weniger kcal zählt als Wasser (Wasser, Tee, Kaffee schwarz).
    public static let wasserKcalGrenze = 5.0
    /// F13: Hat Health so nah an einer Messung schon einen Wert aus einer anderen Quelle, ist es dieselbe Messung.
    public static let fremdFenster: TimeInterval = 5 * 60

    /// Steht ±5 min um `zeit` schon ein Wert aus einer anderen Quelle in Health?
    static func schonInHealth(_ zeit: Date, _ fremde: [Date]) -> Bool {
        fremde.contains { abs($0.timeIntervalSince(zeit)) <= fremdFenster }
    }

    /// Mahlzeit aus einer Auswertung: Summe der Posten; Wasser nur aus Getränken ohne nennenswerte kcal.
    public static func mahlzeit(_ a: GeraetAuswertung) -> HealthMahlzeit? {
        guard [.essen, .getraenk].contains(a.art) else { return nil }
        return Summen(a.posten).mahlzeit
    }

    /// Summen der Posten, auch negativ (Rest-Foto). Erst `mahlzeit` lässt nur Werte über null nach Health.
    struct Summen {
        var kcal = 0.0, eiweiss = 0.0, kh = 0.0, fett = 0.0, koffein = 0.0, wasser = 0.0

        init(_ posten: [GeraetPosten] = []) {
            for p in posten {
                kcal += p.kcal ?? 0; eiweiss += p.eiweissG ?? 0; kh += p.kohlenhydrateG ?? 0; fett += p.fettG ?? 0
                koffein += p.koffeinMg ?? 0
                if p.istGetraenk, (p.kcal ?? 0) < HealthSchreibRechnung.wasserKcalGrenze,
                   let ml = HealthSchreibRechnung.milliliter(p) { wasser += ml }
            }
        }

        mutating func addiere(_ s: Summen) {
            kcal += s.kcal; eiweiss += s.eiweiss; kh += s.kh; fett += s.fett; koffein += s.koffein; wasser += s.wasser
        }

        var mahlzeit: HealthMahlzeit? {
            func wert(_ x: Double) -> Double? { x > 0 ? x : nil }
            let m = HealthMahlzeit(kcal: wert(kcal), eiweissG: wert(eiweiss), kohlenhydrateG: wert(kh), fettG: wert(fett),
                                   koffeinMg: wert(koffein), wasserMl: wert(wasser))
            return m.leer ? nil : m
        }
    }

    private static func milliliter(_ p: GeraetPosten) -> Double? {
        guard let menge = p.menge, menge > 0 else { return nil }
        switch p.einheit.lowercased() {
        case "ml", "g": return menge
        case "l": return menge * 1000
        case "cl": return menge * 10
        default: return nil
        }
    }

    /// Wie unten, nur mit Einträgen und Auswertungen der App (ohne Rückmeldungen von außen).
    public static func soll(eintraege: [Eintrag], auswertungen: [String: GeraetAuswertung], waage: [WaagenWert],
                            schritte: [Int: Int] = [:], fremde: FremdeWaagenwerte = FremdeWaagenwerte(),
                            jetzt: Date) -> HealthSoll {
        soll(eingabe: ZentraleEingabe(eintraege: eintraege, auswertungen: auswertungen), waage: waage, schritte: schritte,
             fremde: fremde, jetzt: jetzt)
    }

    /// Was muss nach Health? Nach Health geht, was der Tagesstand zählt (F10, `GeraeteZentrale.gewertet`): je Eintrag
    /// die Wertung (angenommene Rückmeldung vor der Auswertung der App), doppelte Fotos einer Mahlzeit nicht. Ein Rest
    /// zählt bei seiner Mahlzeit ab, weil Health keine negativen Werte kennt; ist der Teller selbst doppelt oder zu
    /// alt, fällt der Rest in Health weg. Einträge kommen mit Löschmarken (`speicher.alle`). Einträge ohne gültige
    /// Wertung (noch keine, oder für eine ältere Revision) bleiben unberührt: weder schreiben noch löschen.
    /// F13 (Entscheid 2.12.): Gewicht und Körperfett der Waage nicht, wenn Health ±5 min schon einen Wert aus einer anderen
    /// Quelle hat (`fremde`, z. B. die Renpho-App); einen schon geschriebenen nimmt Scotty dann wieder heraus.
    public static func soll(eingabe: ZentraleEingabe, waage: [WaagenWert], schritte: [Int: Int] = [:],
                            fremde: FremdeWaagenwerte = FremdeWaagenwerte(), jetzt: Date) -> HealthSoll {
        var s = HealthSoll()
        let grenze = jetzt.addingTimeInterval(-waageTage * 86_400)
        let gewertet = GeraeteZentrale.gewertet(eingabe)
        var gilt: [String: GeraeteZentrale.Wertung] = [:]
        for x in gewertet.eintraege {
            guard let w = x.wertung, w.revision >= x.eintrag.revision else { continue }
            gilt[x.eintrag.id] = w
        }
        func summen(_ id: String) -> Summen {
            guard let w = gilt[id], GeraeteZentrale.zaehltNaehrwerte(w.art) else { return Summen() }
            return Summen(w.posten)
        }
        var reste: [String: Summen] = [:]
        for x in gewertet.eintraege where !gewertet.doppelt.contains(x.eintrag.id) {
            guard let zu = x.eintrag.restZu, gilt[x.eintrag.id] != nil else { continue }
            reste[zu, default: Summen()].addiere(summen(x.eintrag.id))
        }
        for e in eingabe.eintraege {
            let kennung = essenVorsatz + e.id
            if e.geloescht { s.entfernt.insert(kennung); continue }
            // Beim ersten Einschalten kein ganzes Archiv: Essen höchstens so alt wie die Waage.
            guard e.aufgenommen >= grenze else { continue }
            // Doppelte Fotos zählen nicht, ein Rest steckt in seiner Mahlzeit.
            if gewertet.doppelt.contains(e.id) || e.restZu != nil { s.entfernt.insert(kennung); continue }
            guard gilt[e.id] != nil else { continue }
            var summe = summen(e.id)
            if let r = reste[e.id] { summe.addiere(r) }
            if let m = summe.mahlzeit {
                s.wuensche.append(HealthWunsch(kennung: kennung, revision: e.revision, zeit: e.aufgenommen,
                                               inhalt: .mahlzeit(m)))
            } else {
                s.entfernt.insert(kennung)
            }
        }
        for w in waage where !w.ausHealth && w.gewichtKg > 0 {
            let t = Int(w.zeit.timeIntervalSince1970)
            let gk = gewichtVorsatz + String(t), fk = fettVorsatz + String(t)
            // Schon aus einer anderen Quelle in Health: weder schreiben noch behalten (dann löscht der Abgleich).
            let gewicht = !schonInHealth(w.zeit, fremde.gewicht)
            let fett = w.koerperfettProzent.flatMap { $0 > 0 && $0 < 100 ? $0 / 100 : nil }
                .flatMap { schonInHealth(w.zeit, fremde.koerperfett) ? nil : $0 }
            if gewicht { s.waageKennungen.insert(gk) }
            if fett != nil { s.waageKennungen.insert(fk) }
            guard w.zeit >= grenze else { continue }
            if gewicht {
                s.wuensche.append(HealthWunsch(kennung: gk, revision: 1, zeit: w.zeit, inhalt: .gewicht(kg: w.gewichtKg)))
            }
            if let fett {
                s.wuensche.append(HealthWunsch(kennung: fk, revision: 1, zeit: w.zeit, inhalt: .koerperfett(anteil: fett)))
            }
        }
        // Band-Schritte: je Stück eine Probe; wächst ein Stück (laufende fünf Minuten), wird es ersetzt.
        for (beginn, anzahl) in schritte where anzahl > 0 {
            let zeit = Date(timeIntervalSince1970: TimeInterval(beginn))
            guard zeit >= grenze else { continue }
            s.wuensche.append(HealthWunsch(kennung: schritteVorsatz + String(beginn), revision: 1, zeit: zeit,
                                           inhalt: .schritte(anzahl: anzahl, sekunden: BandRechnung.stueckSekunden)))
        }
        s.wuensche.sort { $0.kennung < $1.kennung }
        return s
    }

    /// Soll gegen zuletzt Geschriebenes: neu schreiben, bei Änderung ersetzen (Version steigt), Verschwundenes löschen.
    public static func abgleich(soll: HealthSoll, zuletzt: [String: HealthGeschrieben]) -> [HealthAktion] {
        var aus: [HealthAktion] = []
        var gewuenscht = Set<String>()
        for w in soll.wuensche {
            gewuenscht.insert(w.kennung)
            if let alt = zuletzt[w.kennung] {
                if alt.inhalt == w.inhalt, alt.zeit == w.zeit { continue }
                aus.append(.schreiben(HealthProbe(kennung: w.kennung, version: max(w.revision, alt.version + 1),
                                                  zeit: w.zeit, inhalt: w.inhalt, ersetzt: true)))
            } else {
                aus.append(.schreiben(HealthProbe(kennung: w.kennung, version: w.revision, zeit: w.zeit,
                                                  inhalt: w.inhalt, ersetzt: false)))
            }
        }
        for k in zuletzt.keys.sorted() where !gewuenscht.contains(k) {
            let waage = k.hasPrefix(gewichtVorsatz) || k.hasPrefix(fettVorsatz)
            if soll.entfernt.contains(k) || (waage && !soll.waageKennungen.contains(k)) {
                aus.append(.loeschen(kennung: k))
            }
        }
        return aus
    }
}

/// Merkt, was zuletzt nach Health geschrieben wurde: kleine JSON-Datei im App-Ordner.
public struct HealthSchreibDatei: Sendable {
    public let datei: URL

    public init(basisOrdner: URL) { datei = basisOrdner.appendingPathComponent("health-geschrieben.json") }

    public func laden() -> [String: HealthGeschrieben] {
        guard let d = try? Data(contentsOf: datei) else { return [:] }
        // Standard-Datumsformat (Sekunden mit Bruchteil): ISO 8601 würde Bruchteile kappen und den Vergleich stören.
        return (try? JSONFormat.dekodierer(.sortiert).decode([String: HealthGeschrieben].self, from: d)) ?? [:]
    }

    public func speichern(_ s: [String: HealthGeschrieben]) {
        if let d = try? JSONFormat.kodierer(.sortiert).encode(s) { try? Dateien.schreibeAtomar(d, nach: datei) }
    }
}

extension Gesundheit {
    /// Der Schreiber der Quelle (nur auf dem iPhone mit Apple Health).
    var schreiber: HealthSchreiber? { quelle.verfuegbar ? quelle.schreiber : nil }
    public var kannSchreiben: Bool { schreiber != nil }
}

extension ScottyKern {
    /// Schalter einschalten: erst die Freigabe zum Schreiben, dann gilt er. `false`, wenn Health fehlt oder der
    /// Nutzer das Schreiben nicht erlaubt hat.
    @discardableResult
    public func healthSchreibenEinschalten() async -> Bool {
        guard let s = gesundheit.schreiber, (try? await s.schreibErlaubnisAnfragen()) == true else { return false }
        einstellungen.healthSchreiben = true
        consumerAnstossen()
        return true
    }

    /// Ein Abgleich mit Apple Health: nur bei eingeschaltetem Schalter und verfügbarem Health. Fehler werden still
    /// geschluckt; was nicht ankam, steht nicht in der Merkdatei und kommt beim nächsten Durchgang wieder dran.
    func healthSchreiben(jetzt: Date = Zeitgeber.jetzt) async {
        guard einstellungen.healthSchreiben, let schreiber = gesundheit.schreiber else { return }
        let merk = HealthSchreibDatei(basisOrdner: basisOrdner)
        var stand = merk.laden()
        let stuecke = BandRechnung.schrittStueckeLesen(
            ort.bandDatei.deletingLastPathComponent().appendingPathComponent(BandRechnung.schrittDateiName))
        // Dieselbe Eingabe wie der Tagesstand (Auswertungen von der Platte, Rückmeldungen, Annahmen), im Hintergrund.
        let o = ort, eintraege = speicher.alle, immer = einstellungen.immerUebernehmen
        let eingabe = await Task.detached(priority: .utility) {
            GeraeteZentraleLauf.eingabe(ort: o, eintraege: eintraege, ziele: Ziele(), immerUebernehmen: immer, jetzt: jetzt)
        }.value
        // F13: Was eine andere App (Renpho) schon als Gewicht nach Health schrieb, nicht doppelt schreiben.
        let messungen = waage.messungen.map(WaagenWert.init)
        var fremde = FremdeWaagenwerte()
        if !messungen.isEmpty {
            let fenster = HealthSchreibRechnung.fremdFenster
            let von = jetzt.addingTimeInterval(-HealthSchreibRechnung.waageTage * 86_400 - fenster)
            fremde = (try? await gesundheit.quelle.fremdeWaagenwerte(von: von, bis: jetzt.addingTimeInterval(fenster)))
                ?? FremdeWaagenwerte()
        }
        let soll = HealthSchreibRechnung.soll(eingabe: eingabe, waage: messungen, schritte: stuecke, fremde: fremde,
                                              jetzt: jetzt)
        let aktionen = HealthSchreibRechnung.abgleich(soll: soll, zuletzt: stand)
        guard !aktionen.isEmpty else { return }
        var seitSpeichern = 0
        for a in aktionen {
            do {
                switch a {
                case .schreiben(let p):
                    try await schreiber.schreibe(p)
                    stand[p.kennung] = HealthGeschrieben(version: p.version, zeit: p.zeit, inhalt: p.inhalt)
                case .loeschen(let k):
                    try await schreiber.loesche(kennung: k)
                    stand[k] = nil
                }
                seitSpeichern += 1
                // Zwischenstand sichern: bricht die App mitten im Abgleich ab, wird nichts doppelt geschrieben.
                if seitSpeichern >= 20 { merk.speichern(stand); seitSpeichern = 0 }
            } catch {
                continue
            }
        }
        merk.speichern(stand)
    }
}
