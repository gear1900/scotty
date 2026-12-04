import Foundation

/// Kontrolle jedes Essens- und Getränkeeintrags durch Claude (Sonnet 5.5), zusätzlich zum iPhone.
///
/// Ablauf (Produktentscheid 28.11.): Das iPhone rechnet sofort wie bisher. Danach geht der Eintrag an Claude: das Foto
/// allein (die anderen Fotos der Mahlzeit machten es in der Messung schlechter), die Notiz, die Uhrzeit und, wenn das
/// iPhone über Strichcode oder Etikett sicher war, dessen Werte als Tatsache. Claudes Posten gelten im Tag, die des
/// iPhones bleiben gespeichert. In einem zweiten Schritt beurteilt Claude die eigene Schätzung, ohne sie zu ändern;
/// nur wenn es dabei ganz unsicher ist, gibt es ein Ausrufezeichen. Im dritten Schritt bekommt Claude die Produkte,
/// die auf diesem iPhone schon einmal sicher erkannt wurden (`gedaechtnis`), und sagt, ob ein Posten eines davon ist;
/// dann rechnet die App mit dessen Packung und Werten.
///
/// Gemessen 28.11. an 90 Alltagsfotos (Rohdaten privat, nicht im Repo):
/// mit iPhone-Treffern 72 von 81 im Rahmen (iPhone allein 65), Regel unten markiert 8 von 90 Fotos und erwischt beide
/// groben Fehler. Die Beurteilung im selben Schritt verschlechterte die Schätzung, darum zwei Schritte.
/// Gedächtnis gemessen 29.11.: als eigener Schritt nach der
/// Schätzung keine Verschlechterung, Produkte etwas besser, yfood ohne sichtbares Logo 3 von 3 richtig statt 330 ml
/// Dose; in der Schätzfrage selbst schätzte Claude auch Teller kleiner, darum getrennt.
public enum ClaudeKontrolle {
    /// Schlüssel der Kennung (Client-ID der App-Integration) in der Info.plist der App. Xcode setzt dort
    /// `$(SCOTTY_CLAUDE_CLIENT_ID)` aus der Build-Konfiguration ein: `Konfiguration/lokal.xcconfig` (nicht im Git),
    /// leer in `Konfiguration/Basis.xcconfig`. Siehe `ClaudeZugang`.
    public static let kennungSchluessel = "ScottyClaudeClientID"
    /// Demo-Ziel: Ich › Daten und KI in einem Build ohne Kennung.
    public static let demoOhneKennung = "daten-ohne-kennung"
    public static let modellName = "claude-sonnet-5-5"
    /// Höchstens so viele Anfragen je Tag und Gerät (Schutz vor einer Schleife, nicht vor normalem Gebrauch).
    public static let tagesLimit = 80
    /// Je Durchgang höchstens so viele, der Rest folgt im nächsten.
    static let jeDurchgang = 4

    /// Derselbe Auftrag wie in der Messung vom 28.11.
    static let anweisung = """
        Du schätzt Essen und Getränke auf Fotos für eine Ernährungs-App. Der Nutzer lebt in Deutschland. \
        Bestimme, was der Nutzer auf diesem Foto isst oder trinkt, als Posten mit Menge (g bei Essen, ml bei Getränken) \
        und Nährwerten für genau diese Menge. Die Notiz des Nutzers geht vor dem Foto: Nennt sie eine Menge, eine Marke, \
        „nur …“, „halbe Portion“ oder etwas, das nicht zählen soll, halte dich daran. Bei Markenprodukten nimm die \
        Herstellerwerte, wenn du sie kennst. Restaurant-Portionen realistisch, nicht zu knapp. Wasser, Tee und Kaffee \
        schwarz haben fast keine Kalorien. Was nur im Hintergrund steht (Getränk am Nebenplatz, Speisekarte), zählt nicht.
        """

    static let urteilFrage = """
        Beurteile jetzt deine Schätzung, ohne sie zu ändern. kcalVon und kcalBis: Spanne, in der der wahre Wert zu 80 % \
        liegt. stufe 1 bis 5 (5 = bekanntes Produkt, Menge klar; 4 = etwa 10 % daneben möglich; 3 = 20 %; 2 = 35 %; \
        1 = kaum zu erkennen, zum Beispiel unklar, was oder wie viel gegessen wurde). grund: ein kurzer Satz, was unklar ist.
        """

    // MARK: Zugang: Kennung aus der Build-Konfiguration

    /// Kennung aus der Info.plist; fehlt sie, ist sie leer oder nicht ersetzt (`$(…)`), gibt es keine.
    public static func kennung(aus info: [String: Any]?) -> String? {
        guard let roh = info?[kennungSchluessel] as? String else { return nil }
        let k = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        return k.isEmpty || k.contains("$(") ? nil : k
    }

    /// Zugang für diesen Start. Vorrang: Demo-Ziel „ohne Kennung“, dann Simulator (App Attest geht dort nie, mit
    /// oder ohne Kennung), dann die Kennung.
    public static func zugang(info: [String: Any]?, simulator: Bool, demoZiel: String?) -> ClaudeZugang {
        if demoZiel == demoOhneKennung { return .ohneKennung }
        if simulator { return .nurAmGeraet }
        guard let k = kennung(aus: info) else { return .ohneKennung }
        return .bereit(kennung: k)
    }

    /// Zugang dieser App: Info.plist des Bündels, Gerät oder Simulator, Startargumente.
    public static var zugang: ClaudeZugang {
        #if targetEnvironment(simulator)
        let simulator = true
        #else
        let simulator = false
        #endif
        return zugang(info: Bundle.main.infoDictionary, simulator: simulator, demoZiel: DemoModus.ziel())
    }

    /// Kennung für eine Anfrage. Ohne Kennung legt die App die Dienste gar nicht erst an; kommt es trotzdem zu einer
    /// Anfrage, endet sie mit diesem Fehler statt mit einer leeren Kennung.
    public static func kennungFuerAnfrage(_ zugang: ClaudeZugang = ClaudeKontrolle.zugang) throws -> String {
        guard let k = zugang.kennung else { throw KeineKennung() }
        return k
    }

    public struct KeineKennung: LocalizedError, Equatable {
        public init() {}
        public var errorDescription: String? { "In dieser Fassung von Scotty ist Claude nicht eingerichtet (keine Kennung)." }
    }

    // MARK: Mahlzeit: Was ist neu? Rest?

    /// Ein früheres Foto derselben Mahlzeit, mit dem, was dafür schon gezählt ist.
    public struct FruehereFoto: Sendable, Hashable {
        public var aufgenommen: Date
        public var notiz: String
        public var jpeg: Data
        /// Gezählte Posten als kurze Zeilen („Pommes frites 220 g, 500 kcal“).
        public var gezaehlt: [String]
        public init(aufgenommen: Date, notiz: String, jpeg: Data, gezaehlt: [String]) {
            self.aufgenommen = aufgenommen; self.notiz = notiz; self.jpeg = jpeg; self.gezaehlt = gezaehlt
        }
    }

    /// Was Claude außer dem Foto selbst bekommt.
    public struct Kontext: Sendable {
        /// Frühere Fotos derselben Mahlzeit (höchstens `fruehereHoechstens`, älteste zuerst). Leer = erstes Foto.
        public var frueher: [FruehereFoto] = []
        /// Rest-Foto: `frueher` ist dann die Mahlzeit, zu der der Rest gehört.
        public var rest = false
        public init(frueher: [FruehereFoto] = [], rest: Bool = false) { self.frueher = frueher; self.rest = rest }
    }

    /// Höchstens so viele frühere Fotos gehen mit (512 px), wie in der Messung.
    static let fruehereHoechstens = 4
    /// Lässt Claude alles weg, was mindestens so viele kcal hat, kommt immer das Ausrufezeichen.
    static let weglassenFragenAb = 30.0
    /// Streicht Claude etwas von einem Foto, das mehr als so lange nach dem vorigen kam, immer fragen: Dann kann es ein
    /// Nachschlag sein (Fall vom 30.11.: zweite Portion Mayo 8 min nach dem Teller, Claude strich sie in der Messung 3 von 3).
    /// Nah dran (Bifteki-Nahaufnahme 3 min später) ist es meist derselbe Teller.
    static let nachschlagAb: TimeInterval = 5 * 60

    /// Schritt „Was ist neu?“ (gemessen 29.11.): danach
    /// folgen je früherem Foto Uhrzeit, Notiz, Gezähltes und das Bild. Wortlaut wie in der Messung.
    static let neuFrage = """
        Dieses Foto gehört zur selben Mahlzeit wie die folgenden früheren Fotos. Für sie ist schon gezählt, was \
        darunter steht. Ein neues Foto ist nie ein Rest: Reste fotografiert der Nutzer nicht einzeln.
        Gehe deine Posten durch (Zählung ab 0). schonGezaehlt = true nur, wenn es genau dasselbe Essen ist, das auf \
        einem früheren Foto schon zu sehen ist und dort gezählt wurde (derselbe Teller, dieselbe Packung, nur noch einmal \
        oder näher fotografiert). Eine zweite Portion, ein weiteres Stück, eine neue Soße, ein anderes Getränk oder etwas, \
        das auf den früheren Fotos fehlt, ist neu. stufe 1 bis 5: wie sicher du bei dieser Zuordnung bist (5 = eindeutig).
        """

    /// Text unter einem früheren Foto.
    static func fruehererText(_ f: FruehereFoto, kalender: Calendar = .current) -> String {
        let n = f.notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        let g = f.gezaehlt.isEmpty ? "nichts" : f.gezaehlt.joined(separator: "; ")
        return "Foto von \(uhrzeit(f.aufgenommen, kalender: kalender)) Uhr" + (n.isEmpty ? "" : ", Notiz: „\(n)“")
            + ". Gezählt: \(g)."
    }

    /// Erste Frage bei einem Rest-Foto (statt `frage`); danach folgen die Fotos der Mahlzeit wie bei `neuFrage`.
    /// Noch nicht gemessen.
    static func restFrage(aufgenommen: Date, notiz: String, kalender: Calendar = .current) -> String {
        let n = notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        return "Foto von \(uhrzeit(aufgenommen, kalender: kalender)) Uhr: Das ist der Rest einer Mahlzeit, der übrig "
            + "bleibt und nicht gegessen wird. "
            + (n.isEmpty ? "Keine Notiz. " : "Notiz des Nutzers: „\(n)“. ")
            + "Die Mahlzeit ist schon gezählt, ihre Fotos folgen. Bestimme als Posten nur, was von dem Gezählten hier "
            + "übrig ist (Menge und Nährwerte des Rests). Was auf den Mahlzeit-Fotos nicht gezählt ist (z. B. eine "
            + "Soße, die nie dabei war), gehört nicht dazu. Ist nichts davon übrig, gib keine Posten an."
    }

    /// Name ohne eigenes „Rest“ („Mayonnaise (Rest)“ → „Mayonnaise“), damit es nicht „Rest: … (Rest)“ heißt.
    static func restName(_ name: String) -> String {
        var n = name
        for weg in [" (Rest)", " (rest)", "Rest ", "Reste ", "Rest: "] { n = n.replacingOccurrences(of: weg, with: "") }
        n = n.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? name : n
    }

    static func uhrzeit(_ d: Date, kalender: Calendar = .current) -> String {
        let z = kalender.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", z.hour ?? 0, z.minute ?? 0)
    }

    /// Claudes Antwort auf `neuFrage`: Nummern der Posten, die schon gezählt sind, und die Sicherheit.
    public struct Neu: Sendable, Hashable {
        public var schonGezaehlt: [Int]
        public var stufe: Int
        public init(schonGezaehlt: [Int], stufe: Int) { self.schonGezaehlt = schonGezaehlt; self.stufe = stufe }
    }

    // MARK: Anfrage

    /// Text zur Anfrage. `fakten`: sichere Werte des iPhones (siehe `fakten(_:)`).
    static func frage(art: Art, aufgenommen: Date, notiz: String, nurText: Bool, fakten: String?,
                      kalender: Calendar = .current) -> String {
        let z = kalender.dateComponents([.hour, .minute], from: aufgenommen)
        let uhr = String(format: "%02d:%02d", z.hour ?? 0, z.minute ?? 0)
        let n = notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        if nurText {
            return "Texteintrag von \(uhr) Uhr, kein Foto. Der Nutzer schreibt: „\(n)“. Bestimme daraus die Posten."
        }
        var t = "Foto von \(uhr) Uhr, laut App \(art == .getraenk ? "ein Getränk" : "Essen"). "
        t += n.isEmpty ? "Keine Notiz." : "Notiz des Nutzers: „\(n)“."
        if let fakten {
            t += " Das iPhone hat auf diesem Foto sicher erkannt (Strichcode oder Etikett): \(fakten). Übernimm diese "
                + "Werte, außer Foto oder Notiz zeigen eindeutig etwas anderes (andere Sorte, andere Größe, nur ein Teil "
                + "getrunken oder gegessen)."
        }
        return t
    }

    /// Sichere Werte des iPhones als Text, nur aus Strichcode oder gelesenem Etikett. Was das iPhone-Modell nur
    /// erkannt hat, zählt nicht (28.11.: aus Pommes wurde so „Hamburger und Pommes“, Claude übernahm es).
    static func fakten(_ a: GeraetAuswertung) -> String? {
        guard [.strichcode, .etikett].contains(a.weg), !a.posten.isEmpty,
              a.posten.allSatisfy({ $0.kcal != nil && $0.quelle != .schaetzung }) else { return nil }
        return a.posten.map { p in
            let menge = p.menge.map { "\(Int($0.rounded())) \(p.einheit), " } ?? ""
            return "\(p.name), \(menge)\(Int((p.kcal ?? 0).rounded())) kcal"
        }.joined(separator: "; ")
    }

    // MARK: Gedächtnis

    /// Höchstens so viele Produkte gehen mit, die zuletzt gesehenen.
    static let gedaechtnisGroesse = 40

    /// Ein Produkt, das auf diesem iPhone schon einmal sicher erkannt wurde (Strichcode oder Etikett), mit den Werten
    /// für eine Packung. So lernt Scotty die Produkte jedes Nutzers selbst, ohne Liste, die jemand pflegt.
    public struct BekanntesProdukt: Sendable, Hashable {
        public var name: String
        /// Packungsgröße (bzw. die damals erkannte Menge) in `einheit`.
        public var menge: Double
        public var einheit: String
        /// Werte für `menge`.
        public var kcal: Double
        public var eiweissG: Double
        public var kohlenhydrateG: Double
        public var fettG: Double
        public var koffeinMg: Double
        public init(name: String, menge: Double, einheit: String, kcal: Double, eiweissG: Double = 0,
                    kohlenhydrateG: Double = 0, fettG: Double = 0, koffeinMg: Double = 0) {
            self.name = name; self.menge = menge; self.einheit = einheit; self.kcal = kcal; self.eiweissG = eiweissG
            self.kohlenhydrateG = kohlenhydrateG; self.fettG = fettG; self.koffeinMg = koffeinMg
        }
        public var kcalJe100: Double { menge > 0 ? kcal / menge * 100 : 0 }

        /// Werte für eine andere Menge, umgerechnet aus der Packung.
        func posten(menge m: Double) -> Posten {
            let f = menge > 0 ? m / menge : 0
            return Posten(name: name, menge: m, einheit: einheit, kcal: kcal * f, eiweissG: eiweissG * f,
                          kohlenhydrateG: kohlenhydrateG * f, fettG: fettG * f, koffeinMg: koffeinMg * f)
        }
    }

    /// Die sicher erkannten Produkte aus früheren Auswertungen: dieselbe Regel wie bei den Tatsachen (`fakten`), also
    /// nur Strichcode oder Etikett, und immer die Posten des iPhones, nicht Claudes. Ohne Dopplungen (der jüngste Stand
    /// eines Namens gilt), die zuletzt gesehenen am Ende, höchstens `gedaechtnisGroesse`. Unplausibles Koffein
    /// (`Plausibilitaet.koffein`) zählt als keins: Ein früherer Fehler aus Open Food Facts soll sich nicht über das
    /// Gedächtnis auf neue Fotos übertragen (F35, 2.12.: Cold Brew ohne Strichcode wieder mit 500 mg).
    static func gedaechtnis(_ auswertungen: [(aufgenommen: Date, auswertung: GeraetAuswertung)]) -> [BekanntesProdukt] {
        var liste: [BekanntesProdukt] = []
        for (_, a) in auswertungen.sorted(by: { $0.aufgenommen < $1.aufgenommen }) {
            var iphone = a
            iphone.posten = a.claude?.iphonePosten ?? a.posten
            guard fakten(iphone) != nil else { continue }
            for p in iphone.posten {
                guard let m = p.menge, m > 0, let k = p.kcal else { continue }
                let schluessel = Textform.suche(p.name)
                liste.removeAll { Textform.suche($0.name) == schluessel }
                let koffein = p.koffeinMg.flatMap { Plausibilitaet.koffein($0 / m * 100, einheit: p.einheit) }.map { $0 * m / 100 }
                liste.append(BekanntesProdukt(name: p.name, menge: m, einheit: p.einheit, kcal: k,
                                              eiweissG: p.eiweissG ?? 0, kohlenhydrateG: p.kohlenhydrateG ?? 0,
                                              fettG: p.fettG ?? 0, koffeinMg: koffein ?? 0))
            }
        }
        return Array(liste.suffix(gedaechtnisGroesse))
    }

    /// Dritter Schritt im selben Gespräch: Ist ein Posten eines der bekannten Produkte? (Wortlaut wie in der Messung.)
    static func zuordnungFrage(_ produkte: [BekanntesProdukt]) -> String {
        func zahl(_ x: Double) -> String { x.rounded() == x ? String(Int(x)) : String(format: "%.1f", x) }
        let zeilen = produkte.enumerated().map { i, p in
            "\(i + 1)) \(p.name): \(zahl(p.menge)) \(p.einheit) je Packung, \(Int(p.kcalJe100.rounded())) kcal je 100 \(p.einheit)"
        }.joined(separator: "\n")
        return "Diese Produkte hatte der Nutzer schon, sie wurden damals sicher erkannt (Strichcode oder Etikett):\n"
            + zeilen + "\n\nIst einer deiner Posten (Zählung ab 0) genau eines dieser Produkte oder eine andere Sorte "
            + "derselben Produktlinie (gleiche Marke, gleiche Packung)? Dann gib Posten, Nummer des Produkts und die "
            + "verzehrte menge in g oder ml an. Frisch zubereitetes Essen, Restaurant-Teller und offene Getränke passen "
            + "nur, wenn es wirklich dasselbe Produkt ist. Sonst leere Liste."
    }

    /// Claudes Antwort auf `zuordnungFrage`: Posten (ab 0), Produkt (ab 1) und verzehrte Menge.
    public struct Zuordnung: Sendable, Hashable {
        public var posten: Int
        public var produkt: Int
        public var menge: Double
        public init(posten: Int, produkt: Int, menge: Double) { self.posten = posten; self.produkt = produkt; self.menge = menge }
    }

    /// Zugeordnete Posten durch das bekannte Produkt ersetzen; die App rechnet aus den Werten der Packung. Unsinniges
    /// (falsche Nummer, Menge 0, derselbe Posten zweimal) bleibt unbeachtet. `ersetzt`: Postennummer → Produktname.
    static func anwenden(_ s: Schaetzung, zuordnung: [Zuordnung], produkte: [BekanntesProdukt])
        -> (schaetzung: Schaetzung, ersetzt: [Int: String]) {
        var b = s
        var ersetzt: [Int: String] = [:]
        for z in zuordnung where b.posten.indices.contains(z.posten) && z.produkt >= 1 && z.produkt <= produkte.count
            && z.menge > 0 && ersetzt[z.posten] == nil {
            let p = produkte[z.produkt - 1]
            b.posten[z.posten] = p.posten(menge: z.menge)
            ersetzt[z.posten] = p.name
        }
        return (b, ersetzt)
    }

    // MARK: Antwort

    public struct Posten: Sendable, Hashable {
        public var name: String
        public var menge: Double
        public var einheit: String
        public var kcal: Double
        public var eiweissG: Double
        public var kohlenhydrateG: Double
        public var fettG: Double
        public var koffeinMg: Double
        public init(name: String, menge: Double, einheit: String, kcal: Double, eiweissG: Double = 0,
                    kohlenhydrateG: Double = 0, fettG: Double = 0, koffeinMg: Double = 0) {
            self.name = name; self.menge = menge; self.einheit = einheit; self.kcal = kcal; self.eiweissG = eiweissG
            self.kohlenhydrateG = kohlenhydrateG; self.fettG = fettG; self.koffeinMg = koffeinMg
        }
    }

    public struct Schaetzung: Sendable, Hashable {
        public var beschreibung: String
        public var posten: [Posten]
        public init(beschreibung: String, posten: [Posten]) { self.beschreibung = beschreibung; self.posten = posten }
        public var kcal: Double { posten.map(\.kcal).reduce(0, +) }
    }

    public struct Urteil: Sendable, Hashable {
        public var kcalVon: Double
        public var kcalBis: Double
        public var stufe: Int
        public var grund: String
        public init(kcalVon: Double, kcalBis: Double, stufe: Int, grund: String) {
            self.kcalVon = kcalVon; self.kcalBis = kcalBis; self.stufe = stufe; self.grund = grund
        }
    }

    /// Alles, was Claude zu einem Eintrag sagt.
    public struct Antwort: Sendable {
        public var schaetzung: Schaetzung
        public var urteil: Urteil
        public var modell: String
        /// Posten, die eines der mitgeschickten bekannten Produkte sind.
        public var zuordnung: [Zuordnung]
        /// Antwort auf „Was ist neu?“ (`nil` = erstes Foto der Mahlzeit oder der Schritt scheiterte).
        public var neu: Neu?
        public init(schaetzung: Schaetzung, urteil: Urteil, modell: String, zuordnung: [Zuordnung] = [], neu: Neu? = nil) {
            self.schaetzung = schaetzung; self.urteil = urteil; self.modell = modell; self.zuordnung = zuordnung
            self.neu = neu
        }
    }

    /// Ausrufezeichen nur, wenn Claude ganz unsicher ist: Stufe 2 oder weniger und eine Spanne von mindestens 200 kcal
    /// (Messung 28.11.: 8 von 90 Fotos, beide groben Fehler dabei; Stufe 3 bis 5 lag fast immer richtig).
    public static func istUnsicher(_ u: Urteil) -> Bool {
        u.stufe <= 2 && u.kcalBis - u.kcalVon >= 200
    }

    /// Claudes Antwort übernehmen: Claudes Posten gelten, die des iPhones bleiben in `claude`. Hat das iPhone über
    /// Strichcode oder Etikett dasselbe ergeben (höchstens 5 kcal Unterschied), bleiben dessen Posten mit ihrer Quelle.
    /// Posten, die Claude einem bekannten Produkt zuordnet, rechnet die App aus dessen Packung; sind das alle, gibt es
    /// kein Ausrufezeichen (Produkt und Packung sind dann sicher, die Beurteilung galt der ersten Schätzung).
    static func uebernehmen(_ a: GeraetAuswertung, schaetzung erst: Schaetzung, urteil u: Urteil, modell: String,
                            sekunden: Double, jetzt: Date = Zeitgeber.jetzt, zuordnung: [Zuordnung] = [],
                            produkte: [BekanntesProdukt] = [], neu: Neu? = nil, schonAuf: Date? = nil,
                            aufgenommen: Date? = nil, rest: Bool = false) -> GeraetAuswertung {
        var b = a
        let (ganz, ersetzt) = anwenden(erst, zuordnung: zuordnung, produkte: produkte)
        // „Was ist neu?“: schon auf einem früheren Foto Gezähltes fällt weg.
        let weg = Set((neu?.schonGezaehlt ?? []).filter { ganz.posten.indices.contains($0) })
        var s = ganz
        /// Ursprüngliche Nummern der verbleibenden Posten (für `ersetzt`).
        let bleibt = ganz.posten.indices.filter { !weg.contains($0) }
        s.posten = bleibt.map { ganz.posten[$0] }
        let weggelassen = ganz.posten.enumerated().filter { weg.contains($0.offset) }.map(\.element)
        // Rest-Foto: was übrig blieb, zählt negativ.
        if rest {
            s.posten = s.posten.map { p in
                var q = p
                q.name = "Rest: " + restName(p.name)
                q.menge = -abs(p.menge); q.kcal = -abs(p.kcal); q.eiweissG = -abs(p.eiweissG)
                q.kohlenhydrateG = -abs(p.kohlenhydrateG); q.fettG = -abs(p.fettG); q.koffeinMg = -abs(p.koffeinMg)
                return q
            }
        }
        let alleBekannt = !ersetzt.isEmpty && ersetzt.count == ganz.posten.count
        let vielleichtNachschlag: Bool = {
            guard let schonAuf, let aufgenommen else { return false }
            return aufgenommen.timeIntervalSince(schonAuf) > nachschlagAb
        }()
        let unsicher: Bool = {
            // Alles schon gezählt: immer fragen (Messung 29.11.: gleich aussehende zweite Portionen verschwanden so
            // ganz – Maki 3 von 3, zweiter Dip 2 von 3), außer es ging um fast nichts (Wasser).
            if !weggelassen.isEmpty, s.posten.isEmpty {
                return weggelassen.map(\.kcal).reduce(0, +) >= weglassenFragenAb
            }
            // Teilweise weggelassen: Das Urteil galt dem ganzen Foto, jetzt zählt die Sicherheit beim Weglassen – und
            // ob seit dem vorigen Foto so viel Zeit verging, dass es ein Nachschlag sein kann.
            if !weggelassen.isEmpty {
                return (neu?.stufe ?? 5) <= 2 || vielleichtNachschlag
                    && weggelassen.map(\.kcal).reduce(0, +) >= weglassenFragenAb
            }
            return istUnsicher(u) && !alleBekannt
        }()
        let iphoneGleich = !rest && weggelassen.isEmpty && fakten(a) != nil && abs(a.kcal - s.kcal) <= 5
        if !iphoneGleich {
            // Rest-Posten sind negativ und bleiben es; sonst nichts unter 0.
            func w(_ x: Double) -> Double { rest ? min(0, x) : max(0, x) }
            b.posten = zip(s.posten, bleibt).map { p, i in
                let ml = p.einheit.lowercased().hasPrefix("ml")
                var g = GeraetPosten(name: p.name, menge: w(p.menge), einheit: ml ? "ml" : "g", kcal: w(p.kcal),
                                     eiweissG: w(p.eiweissG), kohlenhydrateG: w(p.kohlenhydrateG),
                                     fettG: w(p.fettG), koffeinMg: p.koffeinMg != 0 ? w(p.koffeinMg) : nil,
                                     istGetraenk: ml, quelle: .claude)
                g.sicherheit = unsicher && ersetzt[i] == nil ? 0 : 2
                return g
            }
        }
        b.beschreibung = s.beschreibung
        b.sicherheit = unsicher ? "niedrig" : (u.stufe >= 4 || alleBekannt ? "hoch" : "mittel")
        b.claude = ClaudePruefung(modell: modell, erzeugt: jetzt, revision: a.revision, sekunden: sekunden,
                                  beschreibung: s.beschreibung, iphonePosten: a.claude?.iphonePosten ?? a.posten,
                                  iphoneBeschreibung: a.claude?.iphoneBeschreibung ?? a.beschreibung,
                                  kcalVon: min(u.kcalVon, u.kcalBis), kcalBis: max(u.kcalVon, u.kcalBis),
                                  stufe: min(5, max(1, u.stufe)), grund: u.grund, unsicher: unsicher)
        if !ersetzt.isEmpty { b.claude?.bekannt = ersetzt.keys.sorted().compactMap { ersetzt[$0] } }
        if let neu { b.claude?.neuStufe = min(5, max(1, neu.stufe)) }
        if !weggelassen.isEmpty {
            b.claude?.weggelassen = weggelassen.map { p in
                let ml = p.einheit.lowercased().hasPrefix("ml")
                return GeraetPosten(name: p.name, menge: max(0, p.menge), einheit: ml ? "ml" : "g", kcal: max(0, p.kcal),
                                    eiweissG: max(0, p.eiweissG), kohlenhydrateG: max(0, p.kohlenhydrateG),
                                    fettG: max(0, p.fettG), koffeinMg: p.koffeinMg > 0 ? p.koffeinMg : nil,
                                    istGetraenk: ml, quelle: .claude)
            }
            b.claude?.schonAuf = schonAuf
            let woher = schonAuf.map { " (Foto von \(uhrzeit($0)) Uhr)" } ?? ""
            if s.posten.isEmpty {
                b.claude?.grund = "Sieht aus wie schon gezählt\(woher). Gleicher Teller oder neu dazu?"
            } else if unsicher {
                b.claude?.grund = "Nicht gezählt, weil schon auf dem Foto davor\(woher): "
                    + weggelassen.map(\.name).joined(separator: ", ") + ". Dasselbe oder ein Nachschlag?"
            }
        }
        return b
    }

    /// „Neu, zählen“ in der Durchsicht: Was Claude als schon gezählt weggelassen hat, zählt doch.
    static func dochNeu(_ a: GeraetAuswertung) -> GeraetAuswertung {
        var b = a
        guard let weg = b.claude?.weggelassen, !weg.isEmpty else { return b }
        b.posten += weg.map { var p = $0; p.sicherheit = 2; return p }
        b.claude?.weggelassen = nil
        b.claude?.geprueft = true
        if b.sicherheit == "niedrig" { b.sicherheit = "mittel" }
        return b
    }

    /// Das iPhone hat denselben Stand neu ausgewertet (neue Regeln, andere Nachbarfotos): Claudes Ergebnis bleibt,
    /// die neuen iPhone-Posten wandern in `claude`.
    static func behalten(vorher: GeraetAuswertung, neu: GeraetAuswertung) -> GeraetAuswertung {
        guard var c = vorher.claude, c.revision == neu.revision else { return neu }
        var b = neu
        c.iphonePosten = neu.posten
        c.iphoneBeschreibung = neu.beschreibung
        b.posten = vorher.posten
        b.beschreibung = vorher.beschreibung
        b.sicherheit = vorher.sicherheit
        b.claude = c
        return b
    }

    /// „Passt“: kein Ausrufezeichen mehr, Werte bleiben.
    static func bestaetigt(_ a: GeraetAuswertung) -> GeraetAuswertung {
        var b = a
        guard b.claude != nil else { return b }
        b.claude?.geprueft = true
        for i in b.posten.indices where b.posten[i].quelle == .claude { b.posten[i].sicherheit = 2 }
        if b.sicherheit == "niedrig" { b.sicherheit = "mittel" }
        return b
    }

    /// Braucht dieser Eintrag (noch) Claude? Nur Essen und Getränke, die das iPhone für den aktuellen Stand schon
    /// ausgewertet hat, deren Menge der Nutzer nicht selbst bestätigt hat und die Claude in diesem Stand nicht kennt.
    static func braucht(_ a: GeraetAuswertung, eintrag e: Eintrag) -> Bool {
        [.essen, .getraenk].contains(a.art) && a.revision == e.revision && !a.mengeBestaetigt && !e.geloescht
            && a.claude?.revision != a.revision && (e.foto != nil || e.istNurText)
    }
}

/// Die eigentliche Anfrage an Claude, austauschbar für Tests.
public protocol ClaudeDienst: Sendable {
    /// Erst schätzen, dann im selben Gespräch beurteilen, dann (wenn es welche gibt) den bekannten Produkten zuordnen,
    /// zuletzt (wenn es frühere Fotos der Mahlzeit gibt) fragen, was neu ist. Beim Rest-Foto stehen die Fotos der
    /// Mahlzeit gleich in der ersten Frage (`frage` ist dann `restFrage`). `jpeg` fehlt bei Texteinträgen.
    func pruefen(jpeg: Data?, frage: String, produkte: [ClaudeKontrolle.BekanntesProdukt],
                 kontext: ClaudeKontrolle.Kontext) async throws -> ClaudeKontrolle.Antwort
}

/// Ob Claude in diesem Build und auf diesem Gerät gehen kann. Die Kennung der App-Integration in der Claude Console
/// (`clid_…`, laut Anthropic öffentlich und kein Geheimnis; abgerechnet wird über den Arbeitsbereich, zu dem sie
/// gehört) steht nicht im Code, sondern kommt aus der Build-Konfiguration. Ein Build ohne Kennung hat Claude aus und
/// sagt das ehrlich.
public enum ClaudeZugang: Equatable, Sendable {
    case bereit(kennung: String)
    /// Simulator: App Attest braucht ein echtes Gerät mit Secure Enclave.
    case nurAmGeraet
    /// Build ohne Kennung (kein `SCOTTY_CLAUDE_CLIENT_ID` in `lokal.xcconfig`).
    case ohneKennung

    public var kennung: String? {
        switch self {
        case .bereit(let k): k
        case .nurAmGeraet, .ohneKennung: nil
        }
    }

    /// Fußnote unter dem Schalter „Jedes Foto von Claude prüfen“ (Ich › Daten und KI); `nil`, wenn Claude gehen kann.
    public var hinweisDaten: String? {
        switch self {
        case .bereit: nil
        case .nurAmGeraet: "Geht nur auf einem echten iPhone."
        case .ohneKennung: "In dieser Fassung von Scotty ist Claude nicht eingerichtet: Es fehlt die Kennung für Anthropic. Das iPhone rechnet allein weiter."
        }
    }

    /// Hinweis bei den Fragen zum Trainingsplan, wenn Claude nicht planen kann; `nil`, wenn es gehen kann.
    public var hinweisPlan: String? {
        switch self {
        case .bereit: nil
        case .nurAmGeraet: "Claude plant nur auf einem echten iPhone. Hier entsteht ein Grundplan nach festen Regeln."
        case .ohneKennung: "In dieser Fassung von Scotty ist Claude nicht eingerichtet. Hier entsteht ein Grundplan nach festen Regeln."
        }
    }
}

#if SCOTTY_APP && canImport(ClaudeForFoundationModels)
import ClaudeForFoundationModels
import FoundationModels
import ImageIO

@Generable
struct ClaudePostenAntwort {
    @Guide(description: "Lebensmittel oder Getränk")
    var name: String
    @Guide(description: "Menge in g bei Essen, in ml bei Getränken")
    var menge: Double
    @Guide(description: "g oder ml")
    var einheit: String
    @Guide(description: "kcal für genau diese Menge")
    var kcal: Double
    var eiweissG: Double
    var kohlenhydrateG: Double
    var fettG: Double
    @Guide(description: "Koffein in mg für diese Menge, 0 wenn keins")
    var koffeinMg: Double
}

@Generable
struct ClaudeSchaetzungAntwort {
    @Guide(description: "Ein Satz, was der Nutzer isst oder trinkt")
    var beschreibung: String
    var posten: [ClaudePostenAntwort]
}

@Generable
struct ClaudeZuordnungEintrag {
    @Guide(description: "Nummer deines Postens, ab 0")
    var posten: Int
    @Guide(description: "Nummer des Produkts aus der Liste")
    var produkt: Int
    @Guide(description: "verzehrte Menge in g oder ml")
    var menge: Double
}

@Generable
struct ClaudeZuordnungAntwort {
    var wahl: [ClaudeZuordnungEintrag]
}

@Generable
struct ClaudeNeuPosten {
    @Guide(description: "Nummer deines Postens, ab 0")
    var nr: Int
    var schonGezaehlt: Bool
    var grund: String
}

@Generable
struct ClaudeNeuAntwort {
    var posten: [ClaudeNeuPosten]
    @Guide(description: "1 bis 5")
    var stufe: Int
}

@Generable
struct ClaudeUrteilAntwort {
    var kcalVon: Double
    var kcalBis: Double
    @Guide(description: "1 bis 5")
    var stufe: Int
    var grund: String
}

/// Claude über Anthropics Paket „Claude for Foundation Models“, angemeldet per App Attest (nur echte Geräte).
public struct ClaudeDienstApp: ClaudeDienst {
    public init() {}

    /// App Attest geht nur auf echten Geräten mit Secure Enclave, nicht im Simulator; dazu braucht der Build eine
    /// Kennung (`ClaudeZugang`).
    public static var moeglich: Bool { ClaudeKontrolle.zugang.kennung != nil }

    public func pruefen(jpeg: Data?, frage: String, produkte: [ClaudeKontrolle.BekanntesProdukt],
                        kontext: ClaudeKontrolle.Kontext) async throws -> ClaudeKontrolle.Antwort {
        let kennung = try ClaudeKontrolle.kennungFuerAnfrage()
        let modell = ClaudeLanguageModel(name: .sonnet5_5, auth: .appAttest(clientID: kennung),
                                         fixedEffort: .medium, fallbacks: .serverDefault, timeout: 90)
        try await modell.authenticateIfNeeded()
        let s = LanguageModelSession(model: modell, instructions: ClaudeKontrolle.anweisung)
        let erst: ClaudeSchaetzungAntwort
        let frueher = kontext.frueher.compactMap { f in Self.bild(f.jpeg, px: 512).map { (f, $0) } }
        if kontext.rest, let jpeg, let bild = Self.bild(jpeg) {
            // Rest-Foto: Mahlzeit gleich dazu, Claude bestimmt nur, was davon übrig ist.
            erst = try await s.respond(generating: ClaudeSchaetzungAntwort.self) {
                Attachment(bild)
                frage
                for (f, b) in frueher {
                    ClaudeKontrolle.fruehererText(f)
                    Attachment(b)
                }
            }.content
        } else if let jpeg, let bild = Self.bild(jpeg) {
            erst = try await s.respond(generating: ClaudeSchaetzungAntwort.self) {
                Attachment(bild)
                frage
            }.content
        } else {
            erst = try await s.respond(to: frage, generating: ClaudeSchaetzungAntwort.self).content
        }
        let u = try await s.respond(to: ClaudeKontrolle.urteilFrage, generating: ClaudeUrteilAntwort.self).content
        // Scheitert nur dieser Schritt, gilt die Schätzung wie ohne Gedächtnis.
        var zuordnung: [ClaudeKontrolle.Zuordnung] = []
        if !produkte.isEmpty, !erst.posten.isEmpty,
           let z = try? await s.respond(to: ClaudeKontrolle.zuordnungFrage(produkte),
                                        generating: ClaudeZuordnungAntwort.self).content {
            zuordnung = z.wahl.map { .init(posten: $0.posten, produkt: $0.produkt, menge: $0.menge) }
        }
        // Was ist neu? Nur bei weiteren Fotos einer Mahlzeit; scheitert der Schritt, zählt das Foto ganz.
        var neu: ClaudeKontrolle.Neu?
        if !kontext.rest, !frueher.isEmpty, !erst.posten.isEmpty,
           let n = try? await Self.neuFragen(s, frueher) {
            neu = .init(schonGezaehlt: n.posten.filter(\.schonGezaehlt).map(\.nr), stufe: n.stufe)
        }
        let schaetzung = ClaudeKontrolle.Schaetzung(beschreibung: erst.beschreibung, posten: erst.posten.map {
            ClaudeKontrolle.Posten(name: $0.name, menge: $0.menge, einheit: $0.einheit, kcal: $0.kcal,
                                   eiweissG: $0.eiweissG, kohlenhydrateG: $0.kohlenhydrateG, fettG: $0.fettG,
                                   koffeinMg: $0.koffeinMg)
        })
        let urteil = ClaudeKontrolle.Urteil(kcalVon: u.kcalVon, kcalBis: u.kcalBis, stufe: u.stufe, grund: u.grund)
        return .init(schaetzung: schaetzung, urteil: urteil, modell: ClaudeKontrolle.modellName, zuordnung: zuordnung,
                     neu: neu)
    }

    private static func neuFragen(_ s: LanguageModelSession,
                                  _ frueher: [(ClaudeKontrolle.FruehereFoto, CGImage)]) async throws -> ClaudeNeuAntwort {
        try await s.respond(generating: ClaudeNeuAntwort.self) {
            ClaudeKontrolle.neuFrage
            for (f, b) in frueher {
                ClaudeKontrolle.fruehererText(f)
                Attachment(b)
            }
        }.content
    }

    /// Lange Seite 1024 px wie in der Messung (frühere Fotos der Mahlzeit 512 px).
    static func bild(_ jpeg: Data, px: Int = 1024) -> CGImage? {
        guard let q = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                  kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceThumbnailMaxPixelSize: px]
        return CGImageSourceCreateThumbnailAtIndex(q, 0, o as CFDictionary)
    }
}
#endif
