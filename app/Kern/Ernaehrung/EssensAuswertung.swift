import Foundation

/// Ergebnis der Essens-Kette.
public struct EssensErgebnis: Sendable {
    /// Für `Geraet/eintraege/<id>.json` und das Mengen-Blatt.
    public var auswertung: GeraetAuswertung
    /// Produkte aus Open Food Facts oder vom Etikett, die der Nutzer nach Bestätigung in die Produktliste
    /// übernehmen kann (`Produktliste.merken` + `speichern`). Nie still übernehmen.
    public var produktVorschlaege: [ProduktEintrag]
    /// Restaurant, das dieses Foto selbst verrät (Text auf der Verpackung oder ein erkanntes Produkt), sonst `nil`.
    /// Daraus lernt die Mahlzeit, zu der das Foto gehört.
    public var restaurant: String?
    /// Woran: „Text auf dem Foto“ oder „erkanntes Produkt“.
    public var restaurantQuelle: String?

    public init(auswertung: GeraetAuswertung, produktVorschlaege: [ProduktEintrag] = [], restaurant: String? = nil,
                restaurantQuelle: String? = nil) {
        self.auswertung = auswertung; self.produktVorschlaege = produktVorschlaege
        self.restaurant = restaurant; self.restaurantQuelle = restaurantQuelle
    }
}

/// Schaltbare Regeln der Essens-Kette. Der Standard hier bleibt K5 (Ausgangspunkt der Tests und Vergleiche);
/// Scotty rechnet mit `ScottyKern.essensRegeln` (seit 28.11. K10), der Prüfstand mit der gewählten Fassung.
public struct EssensRegeln: Hashable, Sendable {
    /// Ist das Restaurant der Mahlzeit bekannt, wird zuerst unter dessen Produkten gesucht – egal, was das Modell ins
    /// Markenfeld schreibt (Probe 26.11.: „Royal TS“ bzw. „Develey“ als Marke hebelten McDonald's aus).
    public var restaurantZuerst = false
    /// Text auf der Verpackung zählt selbst: Steht der Name des Restaurants darauf („© McDonald's“), ist es bekannt;
    /// ist das Restaurant bekannt und nennt der Text eins seiner Produkte („Hamburger Royal TS“), gilt das, ohne das
    /// Modell zu fragen. Ohne bekanntes Restaurant sagt ein Produktname nichts.
    public var textAbgleich = false
    /// Das Modell erfährt nur, was die Mahlzeit weiß („ist von McDonald's“), nicht die Teile der Nachbarfotos
    /// (Probe 26.11.: Mit der Liste erfand es auf dem Pommes-Foto einen Burger).
    public var wissenStattNachbarn = false
    /// Größen (klein/mittel/groß, 0,25/0,4/0,5 l) schätzt das Modell nicht am Foto: ohne Hinweis gilt die mittlere.
    public var mittlereGroesse = false
    /// Das Modell soll nur nennen, was vorne in der Bildmitte liegt, und zu jedem Teil sagen, wie viel vom Bild es
    /// einnimmt. Kleine Teile neben einer klaren Hauptsache zählen nicht (die Schachtel in der Bildecke).
    public var nurVordergrund = false
    /// Mahlzeit-Regel (`MahlzeitRegeln.nebenteile`): Ein Restaurant-Teil mit eigenem Foto zählt im Hintergrund eines
    /// anderen Fotos derselben Mahlzeit nicht noch einmal.
    public var eigenesFotoEinmal = false
    /// Eine Notiz ohne Kommas wird Zutat für Zutat gelesen („Packung Maultaschen 6 Eier bisschen Senf … halbe
    /// Portion“), statt nur das erste bekannte Wort zu nehmen (Probe 26.11.: aus der Maultaschen-Pfanne wurde „Ei“).
    public var notizZerlegen = false
    /// K7: Auswahlfragen mit fester Auswahl statt Nummer (das Modell kann nur eine der Möglichkeiten ausgeben).
    public var festeAuswahl = false
    /// K7: Markenprodukt am Text auf der Packung erkennen (`produktAusText`), bevor das Modell gefragt wird.
    public var produktAusText = false
    /// K7: Ein einzelnes Lebensmittel oder eine Mischung über kleine geschlossene Fragen bestimmen
    /// (`einzelnesPerFragen`); die große Frage bleibt für Gerichte aus mehreren Teilen und verpackte Produkte.
    public var kleineFragen = false
    /// K7: Mengen kommen nie vom Modell (Fragen-Reihe 26.11.: 3 von 33 im Rahmen, meist „150“), sondern aus der
    /// Notiz, der Packung oder der Standardportion.
    public var mengeNichtVomModell = false
    /// K7: Hat das Restaurant der Mahlzeit nichts von der Art des erkannten Teils (Butter bei McDonald's), wird kein
    /// Produkt des Restaurants erzwungen (Lauf 27.11.: aus allen 27 Produkten wählte das Modell einen McFlurry).
    public var keinErzwungenesProdukt = false
    /// K8: Notizen besser lesen. (1) Versteht die Wortsuche die Notiz nicht, zieht das Modell das genannte Essen
    /// heraus und das wird nachgeschlagen („Wasser 0,5 zweite dose“). (2) Was in einem Satz mit „nicht“ steht, zählt
    /// nicht mit („Das Ei ist schon im anderen Bild, nicht erneut werten“). (3) „Nur die …“: Vom Foto zählt nur das
    /// Teil, das die Notiz meint.
    public var notizFragen = false
    /// K9: Der Bundeslebensmittelschlüssel als Stufe nach Marke und eigener Tabelle, vor der blinden Schätzung
    /// (`blsKandidat`). Passt die eigene Tabelle nicht oder nur ungefähr, wählt das Modell am Foto unter den
    /// passenden Einträgen des BLS.
    public var blsStufe = false
    /// K10: Die eigene Tabelle kennt zusätzlich rund 80 Gerichte und Backwaren aus dem Bundeslebensmittelschlüssel
    /// (Börek, Maultaschen geschmälzt, Königsberger Klopse …, `werkzeuge/bls/tabelle.py`) mit gepflegten Namen und
    /// Portionen. Ohne diese Regel bleiben sie draußen, damit die bisherigen Fassungen gleich rechnen.
    public var blsTabelle = false

    public init(restaurantZuerst: Bool = false, textAbgleich: Bool = false, wissenStattNachbarn: Bool = false,
                mittlereGroesse: Bool = false, nurVordergrund: Bool = false, eigenesFotoEinmal: Bool = false,
                notizZerlegen: Bool = false, festeAuswahl: Bool = false, produktAusText: Bool = false,
                kleineFragen: Bool = false, mengeNichtVomModell: Bool = false, keinErzwungenesProdukt: Bool = false,
                notizFragen: Bool = false, blsStufe: Bool = false, blsTabelle: Bool = false) {
        self.blsStufe = blsStufe
        self.blsTabelle = blsTabelle
        self.notizFragen = notizFragen
        self.keinErzwungenesProdukt = keinErzwungenesProdukt
        self.festeAuswahl = festeAuswahl; self.produktAusText = produktAusText
        self.kleineFragen = kleineFragen; self.mengeNichtVomModell = mengeNichtVomModell
        self.eigenesFotoEinmal = eigenesFotoEinmal; self.notizZerlegen = notizZerlegen
        self.restaurantZuerst = restaurantZuerst; self.textAbgleich = textAbgleich
        self.wissenStattNachbarn = wissenStattNachbarn; self.mittlereGroesse = mittlereGroesse
        self.nurVordergrund = nurVordergrund
    }

    public static let k5 = EssensRegeln()
    public static let k6 = EssensRegeln(restaurantZuerst: true, textAbgleich: true, wissenStattNachbarn: true,
                                        mittlereGroesse: true, nurVordergrund: true, eigenesFotoEinmal: true,
                                        notizZerlegen: true)
    /// K6 plus die Lehren aus der Fragen-Reihe vom 26.11.: kleine geschlossene Fragen, feste Auswahl, Markenprodukt
    /// über den Text auf der Packung, keine Menge vom Modell. Läuft nur im Prüfstand.
    public static let k7 = EssensRegeln(restaurantZuerst: true, textAbgleich: true, wissenStattNachbarn: true,
                                        mittlereGroesse: true, nurVordergrund: true, eigenesFotoEinmal: true,
                                        notizZerlegen: true, festeAuswahl: true, produktAusText: true,
                                        kleineFragen: true, mengeNichtVomModell: true, keinErzwungenesProdukt: true)
    /// K7 plus besseres Lesen der Notizen (`notizFragen`). Läuft nur im Prüfstand.
    public static let k8: EssensRegeln = {
        var r = EssensRegeln.k7
        r.notizFragen = true
        return r
    }()
    /// K8 plus den Bundeslebensmittelschlüssel als Rückfall-Stufe (`blsStufe`). Läuft nur im Prüfstand.
    public static let k9: EssensRegeln = {
        var r = EssensRegeln.k8
        r.blsStufe = true
        return r
    }()
    /// K8 plus die um BLS-Gerichte erweiterte eigene Tabelle (`blsTabelle`), ohne die Rückfall-Stufe von K9
    /// (Lauf 27.11.: die Stufe wurde über 90 Fotos nur viermal erreicht). Läuft nur im Prüfstand.
    public static let k10: EssensRegeln = {
        var r = EssensRegeln.k8
        r.blsTabelle = true
        return r
    }()
    public var name: String {
        if self == .k5 { return "K5" }
        if self == .k6 { return "K6" }
        if self == .k7 { return "K7" }
        if self == .k8 { return "K8" }
        if self == .k9 { return "K9" }
        return self == .k10 ? "K10" : "eigene"
    }
}

/// Die Essens-Kette auf dem Gerät (docs/CONSUMER.md Abschnitt 2):
/// Strichcode → Produktliste/Open Food Facts; sonst Nährwerttabelle auf dem Foto; sonst Bestandteile vom Modell
/// mit Mengenvorschlag → Produktliste → Open Food Facts → mitgelieferte Tabelle → Schätzung.
/// Das Modell erkennt nur, es rechnet nie Nährwerte. Die Notiz des Nutzers hat Vorrang.
public struct EssensAuswertung: Sendable {
    /// Die Tabelle, mit der gerechnet wird: mit den BLS-Einträgen nur, wenn die Regeln es wollen (K10).
    public var tabelle: NaehrwertTabelle {
        get { regeln.blsTabelle ? tabelleGanz : tabelleOhneBLS }
        set { tabelleGanz = newValue; tabelleOhneBLS = newValue.ohneBLS }
    }
    private var tabelleGanz: NaehrwertTabelle
    private var tabelleOhneBLS: NaehrwertTabelle
    public var produkte: Produktliste
    public var openFoodFacts: (any OpenFoodFactsQuelle)?
    public var modell: (any EssensModell)?
    public var bildLeser: any EssensBildLeser
    /// Was kurz davor in derselben Mahlzeit erkannt wurde (z. B. „McDonald's Hamburger Royal TS“). Geht nur als Hinweis
    /// ans Modell, damit es Marke/Restaurant der übrigen Teile mitdenkt (Entscheid 26.11.); zählt nie als Notiz oder Menge.
    public var umfeld: [String] = []
    /// Notiz zur ganzen Mahlzeit („alles von McDonald's, großes Menü“): Hinweis ans Modell für jedes Foto.
    public var mahlzeitNotiz: String?
    /// Restaurant der Mahlzeit, sobald ein anderes Foto es verrät (z. B. „McDonald's“ an den Pommes): Teile ohne eigene
    /// Marke werden dann zuerst unter dessen Produkten gesucht (Burger, Soßen, Becher).
    public var restaurant: String?
    public var regeln = EssensRegeln.k5

    /// Restaurant aus dem Text auf der Verpackung – nur, wenn dort sein Name selbst steht („© 2022 McDonald's“).
    /// Bewusst keine Stichwortliste mit Produktnamen (Entscheid 26.11.: „Royal TS“ allein heißt nicht McDonald's); das
    /// Restaurant soll die Mahlzeit über ihre Fotos lernen.
    public static func restaurant(text: [String]) -> String? {
        let t = Textform.suche(text.joined(separator: " ")).replacingOccurrences(of: " ", with: "")
        guard !t.isEmpty else { return nil }
        for p in Produktliste.restaurants {
            // Kurze Schreibweisen („McD“) stecken zufällig in anderen Wörtern und zählen hier nicht.
            let namen = ([p.marke] + (p.markenAlias ?? [])).map { Textform.suche($0).replacingOccurrences(of: " ", with: "") }
            if namen.contains(where: { $0.count >= 6 && t.contains($0) }) { return p.marke }
        }
        return nil
    }

    /// Restaurant oder Laden aus der Notiz zum Foto („Kaufland hotdog“, „… din kaufi“): Name oder eine andere
    /// Schreibweise steht als eigenes Wort (oder als zwei Wörter hintereinander) in der Notiz.
    public static func restaurant(notiz: String) -> String? {
        let w = Suchtext.woerter(notiz)
        guard !w.isEmpty else { return nil }
        let paare = zip(w, w.dropFirst()).map { $0 + $1 }
        for p in Produktliste.restaurants {
            for n in [p.marke] + (p.markenAlias ?? []) {
                let k = Suchtext.woerter(n).joined()
                if k.count >= 3, w.contains(k) || paare.contains(k) { return p.marke }
            }
        }
        return nil
    }

    static let groessenWoerter: Set<String> = ["klein", "mittel", "gross"]

    /// Ein Teil gilt als Hintergrund, wenn es weniger als so viel Prozent des Bildes einnimmt …
    static let hintergrundUnter = 15.0
    /// … und ein anderes Teil mindestens so viel (die Hauptsache). Startwerte, an eigenen Läufen nachzustellen.
    static let hauptsacheAb = 30.0

    /// Teile im Hintergrund aussortieren (nur wenn das Modell den Anteil am Bild genannt hat). Es bleibt immer
    /// mindestens die Hauptsache.
    static func ohneHintergrund(_ teile: [ErkannterBestandteil]) -> (bleiben: [ErkannterBestandteil], raus: [ErkannterBestandteil]) {
        guard teile.count >= 2, let groesster = teile.compactMap(\.anteil).max(), groesster >= hauptsacheAb else { return (teile, []) }
        let raus = teile.filter { ($0.anteil ?? 100) < hintergrundUnter }
        return (teile.filter { ($0.anteil ?? 100) >= hintergrundUnter }, raus)
    }

    /// Wörter eines Restaurant-Produkts ohne Größe und Menge: „Senf Sauce 25 ml“ → senf, sauce;
    /// „Pommes Frites mittel“ → pommes, frites; „6 Chicken McNuggets“ → chicken, mcnuggets.
    static func produktKern(_ name: String) -> [String] {
        Suchtext.kernWoerter(name).filter { w in
            !groessenWoerter.contains(w) && !w.contains(where: \.isNumber) && !["ml", "l", "g"].contains(w)
        }
    }

    /// Produkte, deren Kernwörter alle im Wortvorrat stehen (Text auf dem Foto, Name vom Modell, Notiz), als Gruppen:
    /// je Gruppe dasselbe Produkt in mehreren Größen bzw. Stückzahlen. Ein Treffer, der ganz in einem genaueren
    /// steckt, fällt weg: Bei „Hamburger Royal TS“ bleibt der Royal TS, nicht der Hamburger.
    static func textTreffer(_ liste: [ProduktEintrag], vorrat: [String]) -> [[ProduktEintrag]] {
        var gruppen: [(kern: [String], produkte: [ProduktEintrag])] = []
        for p in liste {
            let k = produktKern(p.name)
            guard !k.isEmpty, k.allSatisfy({ w in vorrat.contains { Suchtext.gleich($0, w) } }) else { continue }
            if let i = gruppen.firstIndex(where: { $0.kern == k }) { gruppen[i].produkte.append(p) } else { gruppen.append((k, [p])) }
        }
        return gruppen.filter { g in
            !gruppen.contains { andere in andere.kern.count > g.kern.count && Set(g.kern).isSubset(of: andere.kern) }
        }.map(\.produkte)
    }

    /// Aus einer Gruppe (Größen oder Stückzahlen desselben Produkts) genau eins: bei Größen die mittlere, außer eine
    /// ist genannt; bei Stückzahlen die mitgelesene Zahl, sonst wählt das Modell am Foto.
    func eines(aus gruppe: [ProduktEintrag], vorrat: [String], restaurant r: String, jpeg: Data?) async
        -> (produkt: ProduktEintrag, wie: String, genau: Bool) {
        guard gruppe.count > 1 else { return (gruppe[0], "genau ein Produkt von \(r) passt", true) }
        func groesse(_ p: ProduktEintrag) -> String? { Suchtext.kernWoerter(p.name).first(where: Self.groessenWoerter.contains) }
        if gruppe.contains(where: { groesse($0) != nil }) {
            if let p = gruppe.first(where: { p in groesse(p).map { g in vorrat.contains { Suchtext.gleich($0, g) } } ?? false }) {
                return (p, "Größe ist genannt", true)
            }
            return (gruppe.first { groesse($0) == "mittel" } ?? gruppe[0], "mehrere Größen, keine genannt: mittlere genommen", false)
        }
        if let p = gruppe.first(where: { p in Suchtext.woerter(p.name).contains { w in w.allSatisfy(\.isNumber) && vorrat.contains(w) } }) {
            return (p, "Anzahl mitgelesen", true)
        }
        if let jpeg, let m = modell,
           let i = await auswahlFrage(m, jpeg: jpeg, frage: "Auf dem Foto ist etwas von \(r). Welches davon ist es?",
                              optionen: gruppe.map(\.anzeigeName)) {
            return (gruppe[i], "mehrere Stückzahlen, Modell hat am Foto gewählt", false)
        }
        return (gruppe[0], "mehrere Stückzahlen, kleinste genommen", false)
    }

    /// Hat das Produkt Größen (klein/mittel/groß), gilt die genannte (Notiz, Name vom Modell), sonst die mittlere –
    /// nicht die, die das Modell am Foto geraten hat.
    static func mittlere(_ p: ProduktEintrag, in liste: [ProduktEintrag], vorrat: [String]) -> ProduktEintrag {
        guard Suchtext.kernWoerter(p.name).contains(where: groessenWoerter.contains) else { return p }
        let genannt = groessenWoerter.first { g in vorrat.contains { Suchtext.gleich($0, g) } }
        let kern = produktKern(p.name)
        return liste.first { produktKern($0.name) == kern && Suchtext.kernWoerter($0.name).contains(genannt ?? "mittel") } ?? p
    }

    /// Restaurant aus den Teilen der übrigen Fotos bzw. der Mahlzeit-Notiz.
    public static func restaurant(umfeld: [String], notiz: String? = nil) -> String? {
        let marken = Array(Set(Produktliste.restaurants.map(\.marke)))
        let n = Textform.suche(notiz ?? "").replacingOccurrences(of: " ", with: "")
        return marken.first { m in
            let mn = Textform.suche(m).replacingOccurrences(of: " ", with: "")
            return umfeld.contains { Textform.suche($0).replacingOccurrences(of: " ", with: "").hasPrefix(mn) }
                || (!n.isEmpty && n.contains(mn))
        }
    }

    public init(tabelle: NaehrwertTabelle = .standard, produkte: Produktliste,
                openFoodFacts: (any OpenFoodFactsQuelle)? = OpenFoodFactsClient(),
                modell: (any EssensModell)? = EssensModellAuswahl.geraet(),
                bildLeser: any EssensBildLeser = VisionEssensBildLeser()) {
        self.tabelleGanz = tabelle; self.tabelleOhneBLS = tabelle.ohneBLS; self.produkte = produkte; self.openFoodFacts = openFoodFacts
        self.modell = modell; self.bildLeser = bildLeser
    }

    /// Name in `GeraetAuswertung.modell`, wenn Apples Sprachmodell fehlte oder noch lud (F30: daran erkennt Scotty
    /// Fotos, die später mit Modell noch einmal ausgewertet werden).
    public static let ohneModell = "ohne Modell"

    var modellName: String { modell?.name ?? Self.ohneModell }

    /// Auswahlfrage ans Modell: mit den neuen Regeln als feste Auswahl, sonst wie bisher als Nummer.
    func auswahlFrage(_ m: any EssensModell, jpeg: Data, frage: String, optionen: [String]) async -> Int? {
        regeln.festeAuswahl
            ? await m.waehleFest(jpeg: jpeg, frage: frage, optionen: optionen, keins: EssensFragen.keinEintrag)
            : await m.waehle(jpeg: jpeg, frage: frage, optionen: optionen)
    }

    // MARK: Foto

    /// Wertet ein Foto (Essen oder Getränk) aus.
    public func auswerten(jpeg: Data, notiz: String?, art: Art, eintragId: String, revision: Int) async -> EssensErgebnis {
        guard regeln.textAbgleich else {
            return await auswerten(jpeg: jpeg, notiz: notiz, art: art, eintragId: eintragId, revision: revision, gelesen: nil)
        }
        // Neue Regel: erst lesen. Verrät der Text ein Restaurant und die Mahlzeit kennt noch keins, gilt es schon
        // für dieses Foto.
        let textStart = Zeitgeber.jetzt
        let text = await bildLeser.text(jpeg)
        EssensProtokoll.notiere("text", "Text auf dem Foto", ausgabe: text.isEmpty ? "nichts gelesen" : text.joined(separator: " | "),
                                sekunden: Zeitgeber.jetzt.timeIntervalSince(textStart))
        var ich = self
        if restaurant == nil, let r = Self.restaurant(text: text) {
            ich.restaurant = r
            EssensProtokoll.notiere("regel", "Restaurant am Text erkannt", ausgabe: r)
        }
        if ich.restaurant == nil, regeln.notizFragen, let n = notiz, let r = Self.restaurant(notiz: n) {
            ich.restaurant = r
            EssensProtokoll.notiere("regel", "Restaurant oder Laden steht in der Notiz", eingabe: n, ausgabe: r)
        }
        return await ich.auswerten(jpeg: jpeg, notiz: notiz, art: art, eintragId: eintragId, revision: revision, gelesen: text)
    }

    func auswerten(jpeg: Data, notiz: String?, art: Art, eintragId: String, revision: Int, gelesen: [String]?) async -> EssensErgebnis {
        let start = Zeitgeber.jetzt
        let notizText = notiz?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let mengen = MengenLeser.lies(notizText)
        let modellNotiz = Self.modellNotiz(notiz, umfeld: umfeld, mahlzeitNotiz: mahlzeitNotiz, restaurant: restaurant,
                                           nurWissen: regeln.wissenStattNachbarn)
        var vorschlaege: [ProduktEintrag] = []
        let ausText = regeln.textAbgleich ? Self.restaurant(text: gelesen ?? []) : nil
        EssensProtokoll.notiere("regel", "Start der Kette", eingabe: [
            "Art: \(art.rawValue)", "Notiz: \(notizText.isEmpty ? "–" : notizText)",
            "Notiz zur Mahlzeit: \(mahlzeitNotiz ?? "–")",
            "Andere Fotos der Mahlzeit: \(umfeld.isEmpty ? "–" : umfeld.joined(separator: ", "))",
            "Restaurant der Mahlzeit: \(restaurant ?? "–")", "Modell: \(modellName)", "Regeln: \(regeln.name)",
        ].joined(separator: "\n"))

        func fertig(_ weg: GeraetWeg, _ k: [Kandidat], _ satz: String? = nil) -> EssensErgebnis {
            var k = k
            anwendenOhne(mengen.ohne, auf: &k)
            // Was verrät dieses Foto über die Mahlzeit? Text auf der Verpackung, sonst ein erkanntes Restaurant-Produkt.
            let ausProdukt = Self.restaurant(umfeld: k.map(\.name))
            return EssensErgebnis(auswertung: auswertung(k, weg: weg, art: art, eintragId: eintragId, revision: revision,
                                                         start: start, satz: satz),
                                  produktVorschlaege: vorschlaege, restaurant: ausText ?? ausProdukt,
                                  restaurantQuelle: ausText != nil ? "Text auf dem Foto" : (ausProdukt != nil ? "erkanntes Produkt" : nil))
        }

        // F36: Sagt die Notiz, dass es nicht gegessen wurde („Rest von den Pommes (nicht gegessen)“), zählt das iPhone
        //      nichts, wie beim Rest-Foto; mit Claude bestimmt Claude, was übrig ist.
        if Self.nichtGegessen(notizText) {
            EssensProtokoll.notiere("regel", "Notiz: nicht gegessen, das iPhone zählt nichts", eingabe: notizText)
            // Weg „Text“ (die Notiz entscheidet), nicht „keiner“: sonst gälte das Foto als „ohne Modell nicht erkannt“
            // und würde neu bewertet (`ohneModellAntwort`).
            return fertig(.text, [], "Laut deiner Notiz nicht gegessen: \(notizText)")
        }

        // a) Strichcode
        var gefunden: [Kandidat] = []
        let codeStart = Zeitgeber.jetzt
        let codes = await bildLeser.strichcodes(jpeg)
        EssensProtokoll.notiere("text", "Strichcode", ausgabe: codes.isEmpty ? "keiner" : codes.joined(separator: ", "),
                                sekunden: Zeitgeber.jetzt.timeIntervalSince(codeStart))
        for ean in codes {
            if let p = produkte.zuEAN(ean) {
                gefunden.append(kandidat(produkt: p, quelle: .strichcode, vorschlag: nil, mengen: mengen))
            } else if let off = openFoodFacts, let o = try? await off.produkt(ean: ean), o.istPlausibel,
                      var p = o.alsProdukt() {
                if o.koffeinMg != nil, p.koffeinMg == nil {
                    // Koffein von Open Food Facts unplausibel (F35): aus der eigenen Liste, wenn sie das Produkt kennt.
                    p.koffeinMg = koffeinAusListe(p)
                    EssensProtokoll.notiere("regel", "Koffein von Open Food Facts unplausibel, aus der Produktliste",
                                            eingabe: "\(o.koffeinMg ?? 0) mg je 100", ausgabe: p.koffeinMg.map { "\($0) mg je 100" } ?? "keins")
                }
                gefunden.append(kandidat(produkt: p, quelle: .strichcode, vorschlag: nil, mengen: mengen))
                vorschlaege.append(p)
            }
        }
        if !gefunden.isEmpty { return fertig(.strichcode, gefunden) }

        // b) Nährwerttabelle auf dem Foto
        let text: [String]
        if let gelesen {
            text = gelesen
        } else {
            let textStart = Zeitgeber.jetzt
            text = await bildLeser.text(jpeg)
            EssensProtokoll.notiere("text", "Text auf dem Foto", ausgabe: text.isEmpty ? "nichts gelesen" : text.joined(separator: " | "),
                                    sekunden: Zeitgeber.jetzt.timeIntervalSince(textStart))
        }
        if EtikettLeser.siehtNachTabelleAus(text) {
            EssensProtokoll.notiere("regel", "Nährwerttabelle auf dem Foto erkannt")
            var ablesung: EtikettAblesung?
            if let m = modell, let a = await m.etikett(text: text), EtikettLeser.bestaetigt(a.werte, durch: text) {
                ablesung = a
            }
            if ablesung == nil, let w = EtikettLeser.regelWerte(text) {
                ablesung = EtikettAblesung(werte: w, einheit: EtikettLeser.einheit(text),
                                           packung: EtikettLeser.packung(text)?.menge)
            }
            if let a = ablesung {
                let erkannt = await modell?.bestandteile(jpeg: jpeg, notiz: modellNotiz, text: text, art: art)
                let b = erkannt?.bestandteile.first { $0.istPackung } ?? erkannt?.bestandteile.first
                let marke = b?.marke ?? ""
                let name = [b?.sorte ?? b?.name ?? "", ""].first { !$0.isEmpty } ?? (mengen.rest.isEmpty ? "Produkt laut Etikett" : mengen.rest.capitalized)
                let packung = a.packung ?? (b?.istPackung == true ? b?.menge : nil)
                let p = ProduktEintrag(marke: marke, name: name, einheit: a.einheit, kcal: a.werte.kcal,
                                       eiweiss: a.werte.eiweiss, kh: a.werte.kohlenhydrate, fett: a.werte.fett,
                                       packung: packung, quelle: "Nährwerttabelle auf dem Foto")
                var k = kandidat(produkt: p, quelle: .etikett, vorschlag: b?.menge, mengen: mengen)
                if packung == nil && mengen.istLeer { k.sicherheit = min(k.sicherheit, 1) }
                if !marke.isEmpty { vorschlaege.append(p) }
                return fertig(.etikett, [k])
            }
        }

        // c0) Die Notiz nennt das Lebensmittel („Cola“, „1 yfood Banana“): Notiz geht vor Bild (wie bei Claude).
        //     Die Menge kommt aus der Notiz, sonst – bei genau einem Posten – aus dem Foto.
        if !notizText.isEmpty, let r = restaurant,
           let k = await restaurantKandidat(notiz: notizText, restaurant: r, jpeg: jpeg, mengen: mengen) {
            return fertig(.text, [k], "Laut deiner Notiz (\(r)): \(notizText)")
        }
        if !notizText.isEmpty {
            var k = await self.kandidaten(text: notizText)
            let gilt = !k.isEmpty && k.allSatisfy({ $0.quelle != .schaetzung })
            EssensProtokoll.notiere("regel", "Nennt die Notiz ein Lebensmittel?", eingabe: notizText,
                                    ausgabe: (gilt ? "ja, Notiz geht vor Foto: " : "nein, weiter mit dem Modell: ")
                                        + k.map { "\($0.name) (\($0.quelle.rawValue))" }.joined(separator: ", "))
            if gilt {
                if !regeln.mengeNichtVomModell, mengen.istLeer, k.count == 1, let m = modell,
                   let erkannt = await m.bestandteile(jpeg: jpeg, notiz: modellNotiz, text: text, art: art, nurVordergrund: regeln.nurVordergrund),
                   erkannt.bestandteile.count == 1, let b = erkannt.bestandteile.first, let bm = b.menge, bm > 0,
                   k[0].lebensmittel != nil || k[0].quelle == .tabelle {
                    k[0].menge = bm
                }
                return fertig(.text, k, "Laut deiner Notiz: \(notizText)")
            }
            // K8: Die Wortsuche versteht die Notiz nicht. Das Modell zieht das genannte Essen heraus (nur Text);
            // steht es in Produktliste oder Tabelle, gilt die Notiz doch.
            if regeln.notizFragen, let m = modell, let name = await m.notizEssen(notizText),
               let treffer = kandidat(suchtext: name, mengen: mengen, schwelle: 0.6) {
                EssensProtokoll.notiere("regel", "Notiz nennt laut Modell ein Lebensmittel", eingabe: notizText,
                                        ausgabe: "„\(name)“ → \(treffer.name) (\(treffer.quelle.rawValue)), Notiz geht vor Foto")
                return fertig(.text, [treffer], "Laut deiner Notiz: \(notizText)")
            }
        }

        // b2) Neue Regel: Der Text auf der Verpackung nennt ein Produkt des Restaurants („Hamburger Royal TS“, „Senf
        //     Sauce“) → das gilt direkt, das Modell wird nicht gefragt. Nur Essen: Auf Bechern steht „Coca-Cola“ als
        //     Markenhinweis, egal was drin ist.
        if regeln.textAbgleich, let r = restaurant, art != .getraenk {
            let liste = produkte.vonMarke(r).filter { !$0.istGetraenk }
            let gelesenes = Suchtext.woerter(text.joined(separator: " "))
            let gruppen = Self.textTreffer(liste, vorrat: gelesenes)
            if !gruppen.isEmpty {
                let vorrat = gelesenes + Suchtext.woerter(notizText)
                var k: [Kandidat] = []
                for g in gruppen {
                    let e = await eines(aus: g, vorrat: vorrat, restaurant: r, jpeg: jpeg)
                    var m2 = mengen
                    if gruppen.count > 1 { m2.menge = nil; m2.anzahl = nil; m2.nackteZahl = nil }
                    var kand = kandidat(produkt: e.produkt, quelle: .produktliste, vorschlag: e.produkt.packung, mengen: m2)
                    if !e.genau { kand.sicherheit = min(kand.sicherheit, 1) }
                    EssensProtokoll.notiere("regel", "Text auf der Verpackung nennt ein Produkt von \(r)",
                                            eingabe: text.joined(separator: " | "),
                                            ausgabe: "\(e.produkt.anzeigeName) (\(e.wie)) · \(kand.posten.kcal.map { String(Int($0.rounded())) } ?? "–") kcal – Modell nicht gefragt")
                    k.append(kand)
                }
                return fertig(.etikett, k)
            }
        }

        // b3) K7: Markenprodukt am Text auf der Packung (yfood, true fruits …), ohne das Modell nach Marke und Sorte
        //     zu fragen. Nicht, wenn die Mahlzeit ein Restaurant kennt: Auf dessen Bechern steht „Coca-Cola“, egal
        //     was drin ist.
        if regeln.produktAusText, restaurant == nil,
           let k = await produktAusText(text, notiz: notizText, jpeg: jpeg, mengen: mengen) {
            return fertig(.etikett, [k])
        }

        // c1) K7: ein einzelnes Lebensmittel oder eine Mischung über kleine geschlossene Fragen.
        if regeln.kleineFragen, let m = modell, let fund = await einzelnesPerFragen(m, jpeg: jpeg, art: art, text: text) {
            let e = fund.eintrag
            var k: Kandidat
            if regeln.restaurantZuerst, restaurant != nil {
                // Die Mahlzeit kennt ein Restaurant: dessen Produkt zu diesem Namen suchen (Pommes → Pommes Frites mittel).
                let teil = ErkannterBestandteil(name: e.name, einheit: e.einheit, istGetraenk: e.getraenk)
                (k, _) = await kandidat(fuer: teil, mengen: mengen, jpeg: jpeg, notiz: notizText)
            } else {
                k = kandidat(lebensmittel: e, vorschlag: nil, mengen: mengen)
            }
            if !fund.sicher { k.sicherheit = 0 }
            return fertig(.bestandteile, [k])
        }

        // c) Bestandteile vom Modell
        if let m = modell, let erkannt = await m.bestandteile(jpeg: jpeg, notiz: modellNotiz, text: text, art: art, nurVordergrund: regeln.nurVordergrund),
           !erkannt.bestandteile.isEmpty {
            var k: [Kandidat] = []
            var teile = erkannt.bestandteile
            if regeln.mengeNichtVomModell {
                // Geschätzte Mengen zählen nicht; bei einer Packung liest das Modell die Füllmenge vom Aufdruck ab.
                for i in teile.indices where !teile[i].istPackung { teile[i].menge = nil }
            }
            if regeln.nurVordergrund {
                let (bleiben, raus) = Self.ohneHintergrund(teile)
                if !raus.isEmpty {
                    EssensProtokoll.notiere("regel", "Im Hintergrund, nicht gezählt",
                                            eingabe: "Unter \(Int(Self.hintergrundUnter)) % des Bildes, neben einer Hauptsache ab \(Int(Self.hauptsacheAb)) %",
                                            ausgabe: raus.map { "\($0.name) (\(Int($0.anteil ?? 0)) % des Bildes)" }.joined(separator: ", "))
                    teile = bleiben
                }
            }
            let einzeln = teile.count == 1
            for b in teile {
                // Feste Menge aus der Notiz nur, wenn es eindeutig um diesen einen Posten geht; Faktoren immer.
                var m2 = mengen
                if !einzeln { m2.menge = nil; m2.anzahl = nil; m2.nackteZahl = nil }
                let (kand, neu) = await kandidat(fuer: b, mengen: m2, jpeg: jpeg, notiz: notizText)
                k.append(kand)
                if let n = neu { vorschlaege.append(n) }
            }
            // K8: „Nur die …“ in der Notiz: Vom Foto zählt nur das Teil, das die Notiz meint.
            if regeln.notizFragen, k.count >= 2, Suchtext.woerter(notizText).contains("nur"),
               let name = await m.notizEssen(notizText),
               let i = await m.waehleFestText(frage: EssensFragen.notizEinleitung(notizText) + "Welches davon meint die Notiz mit „\(name)“?",
                                              optionen: k.map(\.name), keins: EssensFragen.keinEintrag) {
                EssensProtokoll.notiere("regel", "Notiz sagt „nur“: nur dieses Teil zählt", eingabe: notizText,
                                        ausgabe: "\(k[i].name); nicht gezählt: \(k.indices.filter { $0 != i }.map { k[$0].name }.joined(separator: ", "))")
                k = [k[i]]
            }
            return fertig(.bestandteile, k, erkannt.beschreibung)
        }

        // d) Ohne Modell: Notiz als Text verstehen („2 Brötchen mit Käse“)
        if !notizText.isEmpty {
            let k = await self.kandidaten(text: notizText)
            if k.contains(where: { $0.quelle != .schaetzung }) {
                return fertig(.text, k)
            }
        }
        let unbekannt = Kandidat(name: "Unbekannt", werte: nil, menge: nil, einheit: art == .getraenk ? "ml" : "g",
                                 istGetraenk: art == .getraenk, quelle: .schaetzung, sicherheit: 0)
        return EssensErgebnis(auswertung: auswertung([unbekannt], weg: .keiner, art: art, eintragId: eintragId,
                                                     revision: revision, start: start,
                                                     satz: modell == nil
                                                        ? "Ohne Sprachmodell nicht erkannt – bitte Lebensmittel und Menge angeben."
                                                        : "Nicht erkannt – bitte Lebensmittel und Menge angeben."),
                              produktVorschlaege: vorschlaege, restaurant: ausText,
                              restaurantQuelle: ausText != nil ? "Text auf dem Foto" : nil)
    }

    // MARK: Text

    /// Wertet einen Text-Eintrag aus („1 yfood Happy Banana“, „2 Scheiben Brot mit Käse“, „Cola Zero 0,5“).
    /// Läuft ohne Modell und ohne Netz.
    public func auswerten(text: String, art: Art? = nil, eintragId: String, revision: Int) async -> EssensErgebnis {
        let start = Zeitgeber.jetzt
        var k = await kandidaten(text: text)
        anwendenOhne(MengenLeser.lies(text).ohne, auf: &k)
        let a = art ?? ((!k.isEmpty && k.allSatisfy(\.istGetraenk)) ? .getraenk : .essen)
        return EssensErgebnis(auswertung: auswertung(k, weg: .text, art: a, eintragId: eintragId, revision: revision,
                                                     start: start, satz: nil, modellName: Self.ohneModell))
    }

    /// Teilt einen Text in Posten. Erst als Ganzes (Gerichte wie „Brot mit Käse“), sonst an „und“, „mit“, Komma.
    func kandidaten(text: String) async -> [Kandidat] {
        if regeln.notizZerlegen {
            let z = zutaten(text)
            // Ein einzelner Posten kommt hier nur heraus, wenn ein verneinter Satz die übrigen gestrichen hat (K8).
            if z.count >= 2 || (regeln.notizFragen && z.count == 1) { return z }
        }
        let ganz = MengenLeser.lies(text)
        // Mehrere Mengen im Text („80 g Haferflocken mit 300 ml Milch“) → getrennte Posten.
        let mengenZahlen = Suchtext.woerter(text).filter { MengenLeser.zahl($0) != nil && MengenLeser.zahlWoerter[$0] == nil }.count
        // Mit Trennwort nur, wenn der ganze Text ein bekanntes Gericht ist („Brot mit Käse“, „Schnitzel mit Pommes“).
        let n = " " + Textform.suche(text) + " "
        let hatTrenner = [",", ";", "+", "&", " und ", " mit ", " dazu ", " sowie "].contains { n.contains($0) }
        if mengenZahlen < 2, let k = kandidat(suchtext: ganz.rest, mengen: ganz, schwelle: hatTrenner ? 0.95 : 0.6) {
            return [k]
        }
        var teile: [String] = [text]
        for trenner in [",", ";", "+", "&", "\n", " und ", " mit ", " dazu ", " sowie "] {
            teile = teile.flatMap { $0.components(separatedBy: trenner) }
        }
        var aus: [Kandidat] = []
        for t in teile {
            let a = MengenLeser.lies(t)
            let rest = a.rest.trimmingCharacters(in: .whitespaces)
            guard !rest.isEmpty || !a.istLeer else { continue }
            if rest.isEmpty { continue }
            if let k = kandidat(suchtext: rest, mengen: a, schwelle: 0.6) {
                aus.append(k)
            } else {
                aus.append(schaetzung(name: rest.prefix(1).uppercased() + rest.dropFirst(), istGetraenk: Self.klingtNachGetraenk(rest), mengen: a, vorschlag: nil))
            }
        }
        if aus.isEmpty, !ganz.rest.isEmpty {
            aus.append(schaetzung(name: ganz.rest, istGetraenk: Self.klingtNachGetraenk(ganz.rest), mengen: ganz, vorschlag: nil))
        }
        return aus
    }

    /// Koffein je 100 aus der Produktliste für ein Produkt aus Open Food Facts: nur bei gleicher Marke und gutem Treffer.
    func koffeinAusListe(_ p: ProduktEintrag) -> Double? {
        guard let t = produkte.besterTreffer(p.anzeigeName, mindestens: 0.8),
              Textform.suche(t.produkt.marke) == Textform.suche(p.marke), t.produkt.einheit == p.einheit else { return nil }
        return t.produkt.koffeinMg
    }

    /// Bester Treffer in Produktliste oder Tabelle für einen Suchtext.
    func kandidat(suchtext: String, mengen: MengenAngabe, schwelle: Double) -> Kandidat? {
        let p = produkte.besterTreffer(suchtext, mindestens: max(0.75, schwelle))
        let t = tabelle.besterTreffer(suchtext, mindestens: schwelle)
        // Ein gut passendes Markenprodukt ist genauer als der Tabellen-Durchschnitt.
        if let p, p.guete >= 0.8 || p.guete >= (t?.guete ?? 0) {
            return kandidat(produkt: p.produkt, quelle: .produktliste, vorschlag: nil, mengen: mengen)
        }
        if let t {
            var k = kandidat(lebensmittel: t.lebensmittel, vorschlag: nil, mengen: mengen)
            // Nur teilweise passender Name („Mango Lassi“ → Mango): niedrig, der Nutzer soll prüfen.
            k.sicherheit = t.guete >= 0.9 ? 1 : 0
            return k
        }
        return nil
    }

    // MARK: Notiz als Zutatenliste

    /// Ein Lebensmittel, das in der Notiz steht.
    struct NotizFund {
        var von: Int
        var bis: Int
        var produkt: ProduktEintrag?
        var lebensmittel: Lebensmittel?
        /// Nur ungefähr gefunden (Tippfehler oder Wortende wie „Erkältungstee“ → Tee).
        var ungefaehr = false
    }

    /// Höchstens ein Tippfehler (ein Buchstabe anders, zu viel, zu wenig oder zwei vertauscht).
    static func fastGleich(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let x = Array(a), y = Array(b)
        guard abs(x.count - y.count) <= 1 else { return false }
        var i = 0
        while i < min(x.count, y.count), x[i] == y[i] { i += 1 }
        if x.count == y.count {
            if Array(x[(i + 1)...]) == Array(y[(i + 1)...]) { return true }
            return i + 1 < x.count && x[i] == y[i + 1] && x[i + 1] == y[i] && Array(x[(i + 2)...]) == Array(y[(i + 2)...])
        }
        let (lang, kurz) = x.count > y.count ? (x, y) : (y, x)
        return Array(lang[(i + 1)...]) == Array(kurz[i...])
    }

    /// Sucht in den Wörtern der Notiz nach bekannten Lebensmitteln und Produkten, längste Treffer zuerst.
    /// Zusammengeschriebenes zählt („gemüsemaultaschen“ = „Gemüse Maultaschen“).
    func notizFunde(_ woerter: [String]) -> [NotizFund] {
        // Schlüssel = Wörter ohne Leerzeichen; für die Tabelle Name und Synonyme, für Produkte mit und ohne Marke/Sorte.
        var tabellenSchluessel: [String: Lebensmittel] = [:]
        for e in tabelle.eintraege {
            for n in [e.name] + e.synonyme {
                let k = Suchtext.kernWoerter(n).joined()
                if !k.isEmpty, tabellenSchluessel[k] == nil { tabellenSchluessel[k] = e }
            }
        }
        var produktSchluessel: [String: ProduktEintrag] = [:]
        for p in produkte.eintraege + (restaurant.map { produkte.vonMarke($0) } ?? []) {
            for teile in [[p.marke, p.name, p.sorte ?? ""], [p.marke, p.name], [p.name, p.sorte ?? ""], [p.name]] {
                let k = Suchtext.kernWoerter(teile.joined(separator: " ")).joined()
                if k.count >= 4, produktSchluessel[k] == nil { produktSchluessel[k] = p }
            }
        }
        let einzelne = tabellenSchluessel.keys.filter { $0.count >= 3 }
        var funde: [NotizFund] = []
        var i = 0
        while i < woerter.count {
            var fund: NotizFund?
            for laenge in stride(from: min(4, woerter.count - i), through: 1, by: -1) {
                let k = woerter[i..<(i + laenge)].joined()
                if let p = produktSchluessel[k] { fund = NotizFund(von: i, bis: i + laenge, produkt: p); break }
                if let e = tabellenSchluessel[k] { fund = NotizFund(von: i, bis: i + laenge, lebensmittel: e); break }
                guard laenge == 1 else { continue }
                // Mehrzahl („Eier“ → Ei), dann Tippfehler („zweibel“), dann Wortende („erkältungstee“ → Tee).
                if let s = einzelne.first(where: { Suchtext.gleich($0, k) }) {
                    fund = NotizFund(von: i, bis: i + 1, lebensmittel: tabellenSchluessel[s])
                } else if k.count >= 5, let s = einzelne.filter({ $0.count >= 5 && Self.fastGleich($0, k) }).sorted().first {
                    fund = NotizFund(von: i, bis: i + 1, lebensmittel: tabellenSchluessel[s], ungefaehr: true)
                } else if k.count >= 7, let s = einzelne.filter({ k.hasSuffix($0) && k.count - $0.count >= 4 })
                    .max(by: { $0.count < $1.count }) {
                    fund = NotizFund(von: i, bis: i + 1, lebensmittel: tabellenSchluessel[s], ungefaehr: true)
                }
            }
            if let f = fund { funde.append(f); i = f.bis } else { i += 1 }
        }
        return funde
    }

    /// Sagt die Notiz, dass das auf dem Foto nicht gegessen bzw. getrunken wurde (F36)? „nicht gegessen“, „nicht
    /// getrunken“, „nicht angerührt“. Nicht bei „nur“, „aber“, „sondern“, „dafür“: Dann wurde etwas anderes gegessen,
    /// das zählt die übrige Kette („Brot nicht gegessen, nur Suppe“). „Nicht aufgegessen“ heißt: ein Teil schon.
    static func nichtGegessen(_ notiz: String) -> Bool {
        let w = Suchtext.woerter(notiz)
        guard !w.contains(where: { ["nur", "aber", "sondern", "dafur"].contains($0) }) else { return false }
        return zip(w, w.dropFirst()).contains { a, b in
            ["nicht", "nix", "nie"].contains(a) && ["gegessen", "getrunken", "angeruhrt", "mitgegessen"].contains(b)
        }
    }

    /// Stellen (im Wortlauf von `Suchtext.woerter`) aller Wörter, die in einem Satz mit „nicht…“ stehen. Sätze enden
    /// an Punkt, Ausrufe- oder Fragezeichen vor einem Leerzeichen und am Zeilenende.
    static func verneinteWoerter(_ text: String) -> Set<Int> {
        var saetze: [String] = [""]
        let zeichen = Array(text.replacingOccurrences(of: "½", with: " 1/2 "))
        for (i, z) in zeichen.enumerated() {
            saetze[saetze.count - 1].append(z)
            let ende = z == "\n" || ([".", "!", "?"].contains(z) && (i + 1 == zeichen.count || zeichen[i + 1] == " "))
            if ende { saetze.append("") }
        }
        var aus = Set<Int>()
        var stelle = 0
        for s in saetze {
            let w = Suchtext.woerter(s)
            if w.contains(where: { $0.hasPrefix("nicht") }) { aus.formUnion(stelle..<(stelle + w.count)) }
            stelle += w.count
        }
        return aus
    }

    /// Liest eine Notiz als Zutatenliste: jedes bekannte Lebensmittel mit den Mengenwörtern davor („6 Eier“,
    /// „Packung Bürger Gemüsemaultaschen“, „bisschen Senf“). Ein Faktor am Ende („erstmal halbe Portion“) gilt für
    /// alles. Unbekannte Wörter werden übergangen. Leer, wenn weniger als zwei Lebensmittel darin stehen.
    func zutaten(_ text: String) -> [Kandidat] {
        let woerter = Suchtext.woerter(text.replacingOccurrences(of: "½", with: " 1/2 "))
        var funde = notizFunde(woerter)
        guard funde.count >= 2 else { return [] }
        if regeln.notizFragen {
            // Was in einem Satz mit „nicht“ steht, zählt nicht mit („… nicht erneut werten“). Es bleibt immer
            // mindestens ein Fund.
            let verneint = Self.verneinteWoerter(text)
            let bleiben = funde.filter { f in !(f.von..<f.bis).contains { verneint.contains($0) } }
            if !bleiben.isEmpty, bleiben.count < funde.count {
                EssensProtokoll.notiere("regel", "Notiz: steht in einem Satz mit „nicht“, zählt nicht mit", eingabe: text,
                                        ausgabe: funde.filter { f in (f.von..<f.bis).contains { verneint.contains($0) } }
                                            .map { woerter[$0.von..<$0.bis].joined(separator: " ") }.joined(separator: ", "))
                funde = bleiben
            }
        }
        // Stehen die Mengen vor dem Lebensmittel („6 Eier“) oder dahinter („Reis 200 g“)? Beginnt die Notiz mit einem
        // Lebensmittel, gelten sie als nachgestellt.
        let nachgestellt = funde[0].von == 0
        let schluss = Array(woerter[funde[funde.count - 1].bis...])
        let gesamt = nachgestellt ? nil : MengenLeser.lies(schluss.joined(separator: " ")).faktor
        var aus: [Kandidat] = []
        for (n, f) in funde.enumerated() {
            let mengenWoerter: [String] = nachgestellt
                ? Array(woerter[f.bis..<(n + 1 < funde.count ? funde[n + 1].von : woerter.count)])
                : Array(woerter[(n > 0 ? funde[n - 1].bis : 0)..<f.von])
            // Platzhalter, damit „Packung“ oder „6“ allein als Menge für das folgende Lebensmittel zählt.
            let a = MengenLeser.lies((nachgestellt ? ["x"] + mengenWoerter : mengenWoerter + ["x"]).joined(separator: " "))
            var k: Kandidat
            if let p = f.produkt {
                k = kandidat(produkt: p, quelle: .produktliste, vorschlag: nil, mengen: a)
            } else if let e = f.lebensmittel {
                k = kandidat(lebensmittel: e, vorschlag: nil, mengen: a)
            } else {
                continue
            }
            if f.ungefaehr { k.sicherheit = 0 }
            if let g = gesamt, let m = k.menge { k.menge = (m * g).rounded() }
            aus.append(k)
        }
        if EssensProtokoll.laeuft {
            EssensProtokoll.notiere("regel", "Notiz als Zutatenliste gelesen", eingabe: text,
                                    ausgabe: aus.map { "\($0.name) · \($0.menge.map { String(Int($0)) } ?? "–") \($0.einheit) · \($0.posten.kcal.map { String(Int($0.rounded())) } ?? "–") kcal" }
                                        .joined(separator: "\n") + (gesamt.map { "\nFür alles: mal \($0)" } ?? ""))
        }
        return aus
    }

    // MARK: Bausteine

    /// Ein Posten in Arbeit (mit Werten je 100, damit „ohne Soße“ und Mengen nachträglich gehen).
    struct Kandidat: Sendable {
        var name: String
        var werte: Naehrwerte100?
        var menge: Double?
        var einheit: String
        var istGetraenk: Bool
        var quelle: NaehrwertQuelle
        /// 2 hoch, 1 mittel, 0 niedrig
        var sicherheit: Int
        var lebensmittel: Lebensmittel?

        var posten: GeraetPosten {
            var p: GeraetPosten
            if let w = werte, let m = menge {
                p = w.posten(name: name, menge: m, einheit: einheit, istGetraenk: istGetraenk, quelle: quelle)
            } else {
                p = GeraetPosten(name: name, menge: menge, einheit: einheit, kcal: nil, istGetraenk: istGetraenk,
                                 quelle: quelle)
            }
            p.sicherheit = sicherheit
            return p
        }
    }

    func kandidat(produkt p: ProduktEintrag, quelle: NaehrwertQuelle, vorschlag: Double?, mengen: MengenAngabe) -> Kandidat {
        let basis = p.packung ?? vorschlag ?? 100
        let menge = mengen.istLeer ? basis
            : mengen.menge(portionen: p.portionen, vorschlag: basis, istGetraenk: p.istGetraenk, packung: p.packung)
        // Echte Produktwerte: hoch, wenn auch die Menge klar ist (ganze Packung oder Angabe des Nutzers).
        let mengeKlar = !mengen.istLeer || p.packung != nil
        return Kandidat(name: p.anzeigeName, werte: p.werte, menge: menge, einheit: p.einheit,
                        istGetraenk: p.istGetraenk, quelle: quelle,
                        sicherheit: mengeKlar && p.unbestaetigt != true ? 2 : 1, lebensmittel: nil)
    }

    func kandidat(lebensmittel e: Lebensmittel, vorschlag: Double?, mengen: MengenAngabe) -> Kandidat {
        let basis = vorschlag ?? e.standardPortion.menge
        let menge = mengen.istLeer ? basis
            : mengen.menge(portionen: e.portionen, vorschlag: basis, istGetraenk: e.getraenk)
        // Tabellenwerte sind Durchschnitt; mit Menge des Nutzers mittel, mit geschätzter Menge niedrig
        // (außer fast ohne Energie wie Wasser, Tee, Zero-Getränke).
        let sicherheit = (!mengen.istLeer || e.kcal < 10) ? 1 : 0
        return Kandidat(name: e.name, werte: e.werte, menge: menge, einheit: e.einheit, istGetraenk: e.getraenk,
                        quelle: .tabelle, sicherheit: sicherheit, lebensmittel: e)
    }

    func schaetzung(name: String, istGetraenk: Bool, mengen: MengenAngabe, vorschlag: Double?) -> Kandidat {
        // Grobe Mittelwerte, nur damit der Tag nicht leer bleibt; Sicherheit niedrig, Nutzer soll prüfen.
        let w = istGetraenk ? Naehrwerte100(kcal: 30, eiweiss: 0, kohlenhydrate: 7.5, fett: 0)
                            : Naehrwerte100(kcal: 150, eiweiss: 7, kohlenhydrate: 18, fett: 6)
        let basis = vorschlag ?? (istGetraenk ? 250 : 250)
        let portion = [Portion(wort: "1 Portion", menge: basis)]
        let menge = mengen.istLeer ? basis : mengen.menge(portionen: portion, vorschlag: basis, istGetraenk: istGetraenk)
        return Kandidat(name: name, werte: w, menge: menge, einheit: istGetraenk ? "ml" : "g", istGetraenk: istGetraenk,
                        quelle: .schaetzung, sicherheit: 0, lebensmittel: nil)
    }

    /// Bestandteil vom Modell → Produktliste (bei Marke) → Open Food Facts (bei Marke) → Tabelle → Schätzung.
    func kandidat(fuer b: ErkannterBestandteil, mengen: MengenAngabe, jpeg: Data? = nil,
                  notiz: String = "") async -> (Kandidat, ProduktEintrag?) {
        let eigeneMarke = b.marke?.trimmingCharacters(in: .whitespaces) ?? ""
        func merke(_ stufe: String, _ k: Kandidat, produkte n: Int? = nil) {
            guard EssensProtokoll.laeuft else { return }
            EssensProtokoll.notiere("regel", "Zuordnung „\(b.name)“", eingabe: [
                "Vom Modell: \(b.protokollZeile)",
                "Marke vom Modell: \(eigeneMarke.isEmpty ? "–" : eigeneMarke) · Restaurant der Mahlzeit: \(restaurant ?? "–")",
                n.map { "Produkte dieser Marke in der Liste: \($0)" } ?? "",
            ].filter { !$0.isEmpty }.joined(separator: "\n"),
                ausgabe: "\(stufe) → \(k.name) · \(k.menge.map { String(Int($0.rounded())) } ?? "–") \(k.einheit) · \(k.posten.kcal.map { String(Int($0.rounded())) } ?? "–") kcal")
        }
        // Neue Regel: Das Restaurant der Mahlzeit geht vor – egal, was das Modell ins Markenfeld schreibt. Erst die
        // Wörter vom Modell und aus der Notiz gegen die Produkte des Restaurants, dann die Auswahl durchs Modell, dann
        // der Name. (Der Text auf der Verpackung ist da schon geprüft, siehe Schritt b2.)
        if regeln.restaurantZuerst, let r = restaurant {
            let liste = produkte.vonMarke(r).filter { b.istGetraenk == ($0.einheit == "ml") }
            let vorrat = Suchtext.woerter([b.name, b.marke ?? "", b.sorte ?? "", notiz].joined(separator: " "))
            var wahl: ProduktEintrag?
            var stufe = ""
            var genau = false
            if let gruppe = Self.textTreffer(liste, vorrat: vorrat).first {
                let e = await eines(aus: gruppe, vorrat: vorrat, restaurant: r, jpeg: jpeg)
                wahl = e.produkt; genau = e.genau
                stufe = "Name vom Modell passt zu \(r) (\(e.wie))"
            } else if !liste.isEmpty, let jpeg, let m = modell {
                // Nur Produkte derselben Art anbieten (Soße → die Soßen). Probe 26.11.: Aus allen 27 Produkten wählte
                // das Modell für eine „weiße Soße“ die letzte Nummer, den McMuffin.
                let art = tabelle.besterTreffer([b.name, b.sorte ?? ""].filter { !$0.isEmpty }.joined(separator: " "), mindestens: 0.6)?
                    .lebensmittel.kategorie ?? tabelle.besterTreffer(b.name, mindestens: 0.6)?.lebensmittel.kategorie
                let gleicheArt = art.map { a in liste.filter { $0.kategorie == a } } ?? []
                let auswahl = gleicheArt.isEmpty ? liste : gleicheArt
                let menge = b.menge.map { " (ca. \(Int($0)) \(b.einheit))" } ?? ""
                let frage = "Auf dem Foto ist etwas von \(r), erkannt als „\(b.name)\(menge)“. Welches dieser Produkte ist es?"
                if regeln.keinErzwungenesProdukt, art != nil, gleicheArt.isEmpty {
                    EssensProtokoll.notiere("regel", "\(r) hat nichts von dieser Art", eingabe: "Erkannt: \(b.name) (Art: \(art ?? "–"))",
                                            ausgabe: "kein Produkt von \(r) erzwungen")
                } else if let i = await auswahlFrage(m, jpeg: jpeg, frage: frage, optionen: auswahl.map(\.anzeigeName)) {
                    wahl = auswahl[i]
                    stufe = gleicheArt.isEmpty ? "Modell hat aus den Produkten von \(r) gewählt"
                        : "Modell hat aus den \(auswahl.count) Produkten derselben Art von \(r) gewählt"
                }
            }
            if wahl == nil {
                let frageWoerter = Suchtext.kernWoerter([b.sorte ?? "", b.name].joined(separator: " "))
                wahl = liste.map { p in (p, p.suchVarianten.map { Suchtext.guete(frage: frageWoerter, kandidat: $0) }.max() ?? 0) }
                    .filter { $0.1 >= 0.6 }.max(by: { $0.1 < $1.1 })?.0
                stufe = "Name passt ungefähr zu einem Produkt von \(r)"
            }
            if var p = wahl {
                if regeln.mittlereGroesse {
                    let m = Self.mittlere(p, in: liste, vorrat: vorrat)
                    if m.id != p.id { stufe += "; Größe nicht genannt, mittlere genommen"; p = m; genau = false }
                }
                var k = kandidat(produkt: p, quelle: .produktliste, vorschlag: p.packung ?? b.menge, mengen: mengen)
                if !genau { k.sicherheit = min(k.sicherheit, 1) }
                merke(stufe, k, produkte: liste.count)
                return (k, nil)
            }
            if EssensProtokoll.laeuft {
                EssensProtokoll.notiere("regel", "Kein Produkt von \(r) passt zu „\(b.name)“", eingabe: "Vom Modell: \(b.protokollZeile)",
                                        ausgabe: "weiter wie bisher (Marke vom Modell, Produktliste, Open Food Facts, Tabelle)")
            }
        }
        if let marke = eigeneMarke.isEmpty ? restaurant : eigeneMarke, !marke.isEmpty {
            // Restaurant/Marke mit eigener Produktliste (z. B. McDonald's): gezielt aus deren Produkten wählen lassen.
            let eigene = produkte.vonMarke(marke).filter { b.istGetraenk == ($0.einheit == "ml") }
            // Mit den neuen Regeln hat der Schritt oben das Restaurant schon abgefragt; nicht noch einmal aus allen wählen.
            let schonGefragt = regeln.keinErzwungenesProdukt && regeln.restaurantZuerst && eigeneMarke.isEmpty
            if eigene.count >= 3, !schonGefragt, let jpeg, let m = modell {
                let menge = b.menge.map { " (ca. \(Int($0)) \(b.einheit))" } ?? ""
                let frage = "Auf dem Foto ist etwas von \(marke), erkannt als „\(b.name)\(menge)“. Welches dieser Produkte ist es?"
                if let i = await auswahlFrage(m, jpeg: jpeg, frage: frage, optionen: eigene.map(\.anzeigeName)) {
                    var k = kandidat(produkt: eigene[i], quelle: .produktliste, vorschlag: eigene[i].packung ?? b.menge, mengen: mengen)
                    k.sicherheit = min(k.sicherheit, 1)
                    merke("Modell hat aus den Produkten von \(marke) gewählt", k, produkte: eigene.count)
                    return (k, nil)
                }
            }
            // Ohne Auswahl: bester Name unter den Produkten der Marke („Hamburger“ → McDonald's Hamburger).
            let frageWoerter = Suchtext.kernWoerter([b.sorte ?? "", b.name].joined(separator: " "))
            if !frageWoerter.isEmpty, let p = eigene
                .map({ p in (p, p.suchVarianten.map { Suchtext.guete(frage: frageWoerter, kandidat: $0) }.max() ?? 0) })
                .filter({ $0.1 >= 0.6 }).max(by: { $0.1 < $1.1 })?.0 {
                var k = kandidat(produkt: p, quelle: .produktliste, vorschlag: p.packung ?? b.menge, mengen: mengen)
                k.sicherheit = min(k.sicherheit, 1)
                merke("Name passt zu einem Produkt von \(marke)", k, produkte: eigene.count)
                return (k, nil)
            }
            let wer = [marke, b.sorte ?? "", b.name].filter { !$0.isEmpty }.joined(separator: " ")
            let ohneName = [marke, b.sorte ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            if let t = produkte.besterTreffer(wer, mindestens: 0.7) ?? produkte.besterTreffer(ohneName, mindestens: 0.75) {
                let k = kandidat(produkt: t.produkt, quelle: .produktliste, vorschlag: b.menge, mengen: mengen)
                merke("Treffer in der Produktliste (Suche „\(wer)“)", k, produkte: eigene.count)
                return (k, nil)
            }
            if let off = openFoodFacts, let liste = try? await off.suche(wer),
               let o = OFFLeser.passender(liste, marke: marke, name: b.sorte ?? b.name), let p = o.alsProdukt() {
                // Open-Food-Facts-Werte (kein eigener Fall im Vertrag): wie beim Strichcode.
                var k = kandidat(produkt: p, quelle: .strichcode, vorschlag: b.menge, mengen: mengen)
                k.sicherheit = min(k.sicherheit, 1)
                merke("Treffer bei Open Food Facts (Suche „\(wer)“)", k, produkte: eigene.count)
                return (k, p)
            }
            if EssensProtokoll.laeuft {
                EssensProtokoll.notiere("regel", "Marke „\(marke)“ ohne Treffer", eingabe: "Vom Modell: \(b.protokollZeile)",
                                        ausgabe: "Produkte dieser Marke in der Liste: \(eigene.count); weder Produktliste noch Open Food Facts passen → weiter mit der allgemeinen Tabelle")
            }
        }
        let such = [b.name, b.sorte ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        let eigen = tabelle.besterTreffer(such, mindestens: 0.6) ?? tabelle.besterTreffer(b.name, mindestens: 0.6)
        // K9: Die eigene Tabelle passt nicht oder nur ungefähr → im Bundeslebensmittelschlüssel nachsehen.
        if regeln.blsStufe, (eigen?.guete ?? 0) < 0.9,
           let k = await blsKandidat(b, eigener: eigen?.lebensmittel, mengen: mengen, jpeg: jpeg) {
            merke("Bundeslebensmittelschlüssel (Portion ist ein Faustwert)", k)
            return (k, nil)
        }
        if let t = eigen {
            var k = kandidat(lebensmittel: t.lebensmittel, vorschlag: b.menge, mengen: mengen)
            if b.istGetraenk && !t.lebensmittel.getraenk { k.istGetraenk = true }
            merke("Allgemeine Nährwerttabelle (Durchschnitt, Güte \(Naehrwerte100.runde(t.guete, 2)))", k)
            return (k, nil)
        }
        let name = [b.marke ?? "", b.sorte ?? b.name].filter { !$0.isEmpty }.joined(separator: " ")
        let geschaetzt = schaetzung(name: name, istGetraenk: b.istGetraenk, mengen: mengen, vorschlag: b.menge)
        merke("Nichts gefunden, grob geschätzt", geschaetzt)
        return (geschaetzt, nil)
    }

    /// K9: Eintrag des Bundeslebensmittelschlüssels zu einem erkannten Teil. Unter den passenden Einträgen (und dem
    /// ungefähren Treffer der eigenen Tabelle) wählt das Modell am Foto; „keins davon“ oder der eigene Treffer lassen
    /// die Kette weiterlaufen wie bisher. Die Portion ist ein Faustwert je Gruppe, das Ergebnis darum unsicher.
    func blsKandidat(_ b: ErkannterBestandteil, eigener: Lebensmittel?, mengen: MengenAngabe, jpeg: Data?) async -> Kandidat? {
        let treffer = BLSTabelle.standard.suche(b.name, hoechstens: 6)
        guard !treffer.isEmpty else { return nil }
        var wahl: BLSEintrag?
        if let jpeg, let m = modell {
            let namen = treffer.map(\.n) + (eigener.map { [$0.name] } ?? [])
            let frage = "Was ist auf dem Foto zu sehen?\n" + namen.map { "- \($0)" }.joined(separator: "\n")
            guard let i = await m.waehleFest(jpeg: jpeg, frage: frage, optionen: namen, keins: EssensFragen.keinEintrag),
                  i < treffer.count else { return nil }
            wahl = treffer[i]
        } else if treffer.count == 1, eigener == nil {
            wahl = treffer[0]
        }
        guard let e = wahl else { return nil }
        let p = BLSTabelle.portion(e.c)
        let menge = mengen.istLeer ? p.menge
            : mengen.menge(portionen: [Portion(wort: "1 Portion", menge: p.menge)], vorschlag: p.menge, istGetraenk: p.getraenk)
        return Kandidat(name: e.n, werte: e.werte, menge: menge, einheit: p.einheit, istGetraenk: p.getraenk || b.istGetraenk,
                        quelle: .tabelle, sicherheit: mengen.istLeer ? 0 : 1, lebensmittel: nil)
    }

    /// Notiz nennt ein Produkt des Restaurants der Mahlzeit („Cola“, „Mezzo mix“) → dessen Produkt mit fester Portion.
    /// Mehrere passen (Becher 0,25/0,4/0,5 l): Modell wählt am Foto, sonst die mittlere Größe.
    func restaurantKandidat(notiz: String, restaurant r: String, jpeg: Data, mengen: MengenAngabe) async -> Kandidat? {
        let liste = produkte.vonMarke(r)
        let frage = Suchtext.kernWoerter(notiz)
        guard !frage.isEmpty else { return nil }
        var treffer = liste.map { p in (p, p.suchVarianten.map { Suchtext.guete(frage: frage, kandidat: $0) }.max() ?? 0) }
            .filter { $0.1 >= 0.6 }
        if treffer.isEmpty, regeln.notizFragen {
            // K8: Längere Notizen („Kaufland pizza. Das ei ist schon …“, „Börekt spinat käse kaufland“) passen als
            // Ganzes zu keinem Produktnamen. Dann zählt, welcher Anteil der Wörter eines Produktnamens in der Notiz
            // steht – auch zusammengeschrieben („hotdog“) oder mit einem Tippfehler („humus“, „börekt“).
            let zusammen = frage.joined()
            func steht(_ w: String) -> Bool {
                frage.contains { Suchtext.gleich($0, w) || (w.count >= 5 && $0.count >= 5 && Self.fastGleich($0, w)) }
            }
            treffer = liste.compactMap { p -> (ProduktEintrag, Double)? in
                let kern = Self.produktKern(p.name)
                guard !kern.isEmpty else { return nil }
                if kern.joined().count >= 5, zusammen.contains(kern.joined()) { return (p, 1) }
                let anteil = Double(kern.filter(steht).count) / Double(kern.count)
                return anteil >= 0.5 ? (p, anteil) : nil
            }
        }
        guard let bester = treffer.map(\.1).max() else { return nil }
        let gleich = treffer.filter { $0.1 >= bester - 0.05 }.map(\.0)
        var wahl = gleich.first { $0.name.contains("0,4") || $0.name.contains("mittel") } ?? gleich[0]
        if gleich.count > 1, !regeln.mittlereGroesse, let m = modell,
           let i = await auswahlFrage(m, jpeg: jpeg, frage: "Welche Größe von \(r) ist auf dem Foto?", optionen: gleich.map(\.anzeigeName)) {
            wahl = gleich[i]
        }
        var k = kandidat(produkt: wahl, quelle: .produktliste, vorschlag: wahl.packung, mengen: mengen)
        k.sicherheit = min(k.sicherheit, 1)
        EssensProtokoll.notiere("regel", "Notiz nennt ein Produkt von \(r)", eingabe: notiz,
                                ausgabe: "Passend: \(gleich.map(\.anzeigeName).joined(separator: ", ")) → genommen: \(wahl.anzeigeName)")
        return k
    }

    /// Notiz fürs Modell: deine Notiz plus, was davor in derselben Mahlzeit erkannt wurde.
    static func modellNotiz(_ notiz: String?, umfeld: [String], mahlzeitNotiz: String? = nil, restaurant: String? = nil,
                            nurWissen: Bool = false) -> String? {
        var n = notiz?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let mn = mahlzeitNotiz?.trimmingCharacters(in: .whitespacesAndNewlines), !mn.isEmpty {
            n = n.isEmpty ? "Zur ganzen Mahlzeit: \(mn)" : "\(n). Zur ganzen Mahlzeit: \(mn)"
        }
        if nurWissen {
            // Nur das Wissen der Mahlzeit, nicht die Teile der Nachbarfotos (die erfindet das Modell sonst dazu).
            guard let r = restaurant else { return n.isEmpty ? nil : n }
            let hinweis = "Diese Mahlzeit ist von \(r). Nenne nur, was auf diesem Foto zu sehen ist."
            return n.isEmpty ? hinweis : "\(n) (\(hinweis))"
        }
        let u = Array(NSOrderedSet(array: umfeld.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
            .compactMap { $0 as? String }.prefix(6))
        guard !u.isEmpty else { return n.isEmpty ? nil : n }
        let hinweis = "Kurz davor in derselben Mahlzeit fotografiert: \(u.joined(separator: ", ")). Dieselbe Marke bzw. dasselbe Restaurant ist wahrscheinlich – dann als Marke angeben."
        return n.isEmpty ? hinweis : "\(n) (\(hinweis))"
    }

    /// Für Schätzungen unbekannter Texte: Getränk oder Essen?
    static func klingtNachGetraenk(_ text: String) -> Bool {
        let t = Textform.suche(text)
        return ["shake", "saft", "drink", "tee", "kaffee", "limo", "wasser", "bier", "wein", "smoothie", "schorle",
                "milch", "latte", "cola", "sprudel", "getrank", "cocktail", "eistee"].contains { t.contains($0) }
    }

    /// Kategorien zu „ohne …“-Wörtern.
    static let ohneKategorien: [String: Set<String>] = [
        "sosse": ["sosse"], "sossen": ["sosse"], "sauce": ["sosse"], "dressing": ["sosse"], "mayo": ["sosse"],
        "mayonnaise": ["sosse"], "ketchup": ["sosse"], "ol": ["fett"], "fett": ["fett"], "butter": ["fett"],
        "kase": ["kaese"], "pommes": ["beilage"], "beilage": ["beilage"], "brot": ["brot"], "zucker": ["suess"],
        "milch": ["milch"],
    ]

    /// „ohne Soße“: passende Posten entfernen, bei Gerichten die Zutaten herausrechnen.
    func anwendenOhne(_ ohne: [String], auf k: inout [Kandidat]) {
        guard !ohne.isEmpty else { return }
        for wort in ohne {
            let kat = Self.ohneKategorien[wort] ?? []
            let vorher = k.count
            let passt: (Kandidat) -> Bool = { c in
                Suchtext.kernWoerter(c.name).contains { Suchtext.gleich($0, wort) }
                    || (c.lebensmittel.map { kat.contains($0.kategorie) } ?? false)
            }
            // Nur entfernen, wenn danach noch etwas übrig bleibt.
            if vorher > 1, k.contains(where: { !passt($0) }) { k.removeAll(where: passt) }
            guard k.count == vorher, !kat.isEmpty else { continue }
            for i in k.indices {
                guard let e = k[i].lebensmittel, let neu = tabelle.gericht(e, ohneKategorien: kat) else { continue }
                k[i].werte = neu.werte
                k[i].menge = k[i].menge.map { ($0 * neu.faktorMenge).rounded() }
                k[i].name = "\(e.name) ohne \(wort.capitalized)"
            }
        }
    }

    func auswertung(_ k: [Kandidat], weg: GeraetWeg, art: Art, eintragId: String, revision: Int, start: Date,
                    satz: String?, modellName: String? = nil) -> GeraetAuswertung {
        let posten = k.map(\.posten)
        let stufe = k.map(\.sicherheit).min() ?? 0
        let sicherheit = ["niedrig", "mittel", "hoch"][max(0, min(2, stufe))]
        EssensProtokoll.notiere("ergebnis", "Ergebnis (Weg: \(weg.rawValue), Sicherheit: \(sicherheit))",
                                ausgabe: posten.map { p in
                                    "\(p.name) · \(p.menge.map { EssensPosten.mengeText($0, p.einheit) } ?? "ohne Menge") · "
                                        + "\(p.kcal.map { String(Int($0.rounded())) } ?? "–") kcal · Quelle \(p.quelle.rawValue)"
                                }.joined(separator: "\n"),
                                sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
        return GeraetAuswertung(eintragId: eintragId, revision: revision, art: art, weg: weg, posten: posten,
                                sicherheit: sicherheit, beschreibung: EssensAuswertung.beschreibung(posten, weg: weg, satz: satz),
                                modell: modellName ?? self.modellName,
                                sekunden: Naehrwerte100.runde(Zeitgeber.jetzt.timeIntervalSince(start), 2))
    }

    /// Kurzer Satz fürs Ergebnis: „Reis 180 g, Hähnchenbrust 150 g – Werte aus Tabelle, Menge bitte prüfen.“
    public static func beschreibung(_ posten: [GeraetPosten], weg: GeraetWeg, satz: String?) -> String {
        if let s = satz, weg == .keiner || posten.isEmpty { return s }
        let liste = posten.map { p -> String in
            guard let m = p.menge else { return p.name }
            return "\(p.name) \(EssensPosten.mengeText(m, p.einheit))"
        }.joined(separator: ", ")
        let quellen = Set(posten.map(\.quelle))
        var woher: [String] = []
        if quellen.contains(.strichcode) { woher.append(weg == .strichcode ? "Strichcode" : "Open Food Facts") }
        if quellen.contains(.etikett) { woher.append("Etikett") }
        if quellen.contains(.produktliste) { woher.append("Produktliste") }
        if quellen.contains(.tabelle) { woher.append("Nährwerttabelle") }
        if quellen.contains(.schaetzung) { woher.append("geschätzt") }
        return liste + (woher.isEmpty ? "" : " – Werte: " + woher.joined(separator: ", "))
    }
}

/// Hilfen rund um einzelne Posten (auch für das Mengen-Blatt).
public enum EssensPosten {
    /// „500 ml“, „0,5 l“ ab 1 l, „180 g“
    public static func mengeText(_ m: Double, _ einheit: String) -> String {
        if einheit == "ml" && m >= 1000 {
            return "\(Naehrwerte100.runde(m / 1000, 2))".replacingOccurrences(of: ".", with: ",") + " l"
        }
        return "\(Int(m.rounded())) \(einheit)"
    }

    /// Posten auf eine neue Menge umrechnen. Die Quelle der Nährwerte bleibt (nur die Menge kommt vom Nutzer).
    public static func mitMenge(_ p: GeraetPosten, _ neu: Double, tabelle: NaehrwertTabelle = .standard,
                                produkte: Produktliste? = nil) -> GeraetPosten {
        var q = p
        let neu = max(0, neu)
        if let alt = p.menge, alt > 0 {
            let f = neu / alt
            q.kcal = p.kcal.map { Naehrwerte100.runde($0 * f, 0) }
            q.eiweissG = p.eiweissG.map { Naehrwerte100.runde($0 * f, 1) }
            q.kohlenhydrateG = p.kohlenhydrateG.map { Naehrwerte100.runde($0 * f, 1) }
            q.fettG = p.fettG.map { Naehrwerte100.runde($0 * f, 1) }
            q.koffeinMg = p.koffeinMg.map { Naehrwerte100.runde($0 * f, 0) }
        } else if let w = werte(fuer: p, tabelle: tabelle, produkte: produkte) {
            let x = w.fuer(menge: neu)
            q.kcal = x.kcal; q.eiweissG = x.eiweiss; q.kohlenhydrateG = x.kohlenhydrate; q.fettG = x.fett
            q.koffeinMg = (x.koffeinMg ?? 0) > 0 ? x.koffeinMg : nil
        }
        q.menge = Naehrwerte100.runde(neu, 0)
        return q
    }

    /// Werte je 100 eines Postens, über den Namen in Produktliste oder Tabelle gefunden.
    public static func werte(fuer p: GeraetPosten, tabelle: NaehrwertTabelle, produkte: Produktliste?) -> Naehrwerte100? {
        if let m = p.menge, m > 0, let k = p.kcal {
            return Naehrwerte100(kcal: k * 100 / m, eiweiss: (p.eiweissG ?? 0) * 100 / m,
                                 kohlenhydrate: (p.kohlenhydrateG ?? 0) * 100 / m, fett: (p.fettG ?? 0) * 100 / m,
                                 koffeinMg: p.koffeinMg.map { $0 * 100 / m })
        }
        if let pr = produkte?.eintraege.first(where: { $0.anzeigeName == p.name }) { return pr.werte }
        return tabelle.eintrag(name: p.name)?.werte
    }

    /// Portionen für die Schnellwahl (Tabelle, sonst Produktliste, sonst übliche Grammzahlen).
    public static func portionen(fuer p: GeraetPosten, tabelle: NaehrwertTabelle = .standard,
                                 produkte: Produktliste? = nil) -> [Portion] {
        if let e = tabelle.eintrag(name: p.name) { return e.portionen }
        if let pr = produkte?.eintraege.first(where: { $0.anzeigeName == p.name }) { return pr.portionen }
        return p.einheit == "ml"
            ? [Portion(wort: "1 Glas 0,25 l", menge: 250), Portion(wort: "1 Flasche 0,5 l", menge: 500)]
            : [Portion(wort: "1 kleine Portion", menge: 150), Portion(wort: "1 Portion", menge: 250),
               Portion(wort: "1 große Portion", menge: 400)]
    }

    public static func aus(lebensmittel e: Lebensmittel, menge: Double? = nil) -> GeraetPosten {
        e.werte.posten(name: e.name, menge: menge ?? e.standardPortion.menge, einheit: e.einheit,
                       istGetraenk: e.getraenk, quelle: .tabelle)
    }

    public static func aus(produkt p: ProduktEintrag, menge: Double? = nil) -> GeraetPosten {
        p.werte.posten(name: p.anzeigeName, menge: menge ?? p.packung ?? 100, einheit: p.einheit,
                       istGetraenk: p.istGetraenk, quelle: .produktliste)
    }
}

/// Gezielte Rückfrage „Öl oder Soße dabei?“ bei Gebratenem und Salat (als Schnellwahl im Mengen-Blatt).
public struct EssensZusatz: Hashable, Sendable, Identifiable {
    public var titel: String
    public var lebensmittelId: String
    public var menge: Double
    public var id: String { "\(lebensmittelId)-\(Int(menge))" }
}

public enum EssensRueckfrage {
    /// Frage und Vorschläge, wenn ein Posten Öl, Soße oder Dressing nahelegt und noch keiner dabei ist.
    public static func fuer(_ posten: [GeraetPosten], tabelle: NaehrwertTabelle = .standard) -> (frage: String, zusaetze: [EssensZusatz])? {
        let eintraege = posten.compactMap { tabelle.eintrag(name: $0.name) }
        let arten = Set(eintraege.compactMap(\.rueckfrage))
        guard !arten.isEmpty else { return nil }
        let schonDa = Set(eintraege.map(\.kategorie))
        var z: [EssensZusatz] = []
        if arten.contains("oel") && !schonDa.contains("fett") {
            z.append(EssensZusatz(titel: "1 EL Öl", lebensmittelId: "oel", menge: 10))
            z.append(EssensZusatz(titel: "2 EL Öl", lebensmittelId: "oel", menge: 20))
            z.append(EssensZusatz(titel: "Butter", lebensmittelId: "butter", menge: 10))
        }
        if arten.contains("sosse") && !schonDa.contains("sosse") {
            let pasta = eintraege.contains { $0.kategorie == "beilage" && $0.id.contains("nudel") }
            z.append(pasta ? EssensZusatz(titel: "Tomatensoße", lebensmittelId: "tomatensosse", menge: 125)
                           : EssensZusatz(titel: "Soße", lebensmittelId: "bratensosse", menge: 80))
        }
        if arten.contains("dressing") && !schonDa.contains("sosse") {
            z.append(EssensZusatz(titel: "Dressing", lebensmittelId: "dressing", menge: 30))
            z.append(EssensZusatz(titel: "1 EL Öl", lebensmittelId: "oel", menge: 10))
        }
        guard !z.isEmpty else { return nil }
        let frage = arten.contains("dressing") ? "Dressing dabei?" : (arten.contains("oel") ? "Öl oder Soße dabei?" : "Soße dabei?")
        var gesehen = Set<String>()
        return (frage, z.filter { gesehen.insert($0.id).inserted })
    }
}
