import Foundation

/// K7: kleine geschlossene Fragen statt der einen großen Frage mit sechs Feldern je Bestandteil.
///
/// Grund ist die Fragen-Reihe vom 26.11. (36 Fotos, 1.535 Antworten, iPhone 16 Pro): Fragen mit fester Auswahl waren
/// zu 94–100 % richtig, die große Frage der Kette zu 53 %. Eine Handvoll Nüsse zerlegte die große Frage in Sorten
/// und zählte jede als ganze Portion; ein Cappuccino wurde im Namensfeld zu „Kaffee“.
public enum EssensFragen {
    static let aufbauFrage = "Wie ist das aufgebaut, was auf dem Foto zu essen oder zu trinken ist?"
    /// Die ersten beiden bedeuten: ein Posten. Bei den anderen bleibt die große Frage zuständig.
    static let aufbau = ["ein einzelnes Lebensmittel oder Getränk",
                         "eine Mischung aus gleichartigen Dingen, zum Beispiel Nüsse",
                         "ein Gericht aus mehreren Teilen",
                         "mehrere getrennte Produkte"]

    static let packungFrage = "Ist das ein verpacktes Produkt mit Aufdruck, also eine Flasche, Dose oder Packung? Antworte mit ja oder nein."

    static let gruppeFrage = "Zu welcher Gruppe gehört das, was auf dem Foto zu essen oder zu trinken ist?"
    /// Gruppen, wie das Modell sie gefragt wird, mit den Kategorien der Nährwerttabelle dahinter. Wortlaut und
    /// Reihenfolge sind genau die der Fragen-Reihe vom 26.11. (34 von 36 richtig): Schon andere Bezeichnungen
    /// ändern die Antworten (mit „Süßes oder Snack“ und „Soße, Dip oder Aufstrich“ wurde die Majo zum Eis).
    /// Bei „Nahrungsergänzung“ und „nichts davon“ bleibt die große Frage zuständig.
    static let gruppen: [(name: String, kategorien: Set<String>)] = [
        ("Getränk", ["getraenk"]),
        ("Gericht (warme Mahlzeit)", ["gericht", "suppe", "salat", "fruehstueck", "brotzeit"]),
        ("Fleisch oder Fisch", ["fleisch", "fisch", "wurst"]),
        ("Beilage (Pommes, Reis, Nudeln, Kartoffeln)", ["beilage", "getreide"]),
        ("Soße oder Dip", ["sosse", "aufstrich", "fett"]),
        ("Nüsse", ["nuss"]),
        ("Gebäck oder Brot", ["brot", "backwaren", "kuchen"]),
        ("Süßes", ["suess", "snack"]),
        ("Obst oder Gemüse", ["obst", "gemuese", "huelsen"]),
        ("Milchprodukt", ["milch", "kaese", "ei", "eiweiss"]),
        ("Nahrungsergänzung", []),
    ]
    static let keineGruppe = "nichts davon"

    /// K8, nur Text: Einleitung und Frage genau wie in der Reihe „notizen“ gemessen.
    static func notizEinleitung(_ notiz: String) -> String {
        "Ein Nutzer hat zu einem Foto seines Essens oder Getränks diese Notiz geschrieben: „\(notiz)“. "
    }
    static let notizEssenFrage = "Welches Essen oder Getränk nennt die Notiz? Antworte nur mit dem Namen, oder mit „keins“, wenn sie keins nennt."

    static let tabelleFrage = "Welches davon ist auf dem Foto zu essen oder zu trinken?"
    static let keinEintrag = "keins davon"
}

extension EssensAuswertung {
    /// Ein einzelnes Lebensmittel (oder eine Mischung wie Nüsse) über kleine Fragen bestimmen: Aufbau → Gruppe →
    /// Eintrag der Nährwerttabelle. `nil`, wenn es ein Gericht aus mehreren Teilen ist, ein verpacktes Produkt (Marke
    /// und Sorte holt weiter die große Frage) oder das Modell nichts Passendes findet – dann läuft die Kette weiter
    /// wie bisher.
    func einzelnesPerFragen(_ m: any EssensModell, jpeg: Data, art: Art, text: [String]) async
        -> (eintrag: Lebensmittel, sicher: Bool)? {
        func weiter(_ grund: String) -> (eintrag: Lebensmittel, sicher: Bool)? {
            EssensProtokoll.notiere("regel", "Kleine Fragen: weiter mit der großen Frage", ausgabe: grund)
            return nil
        }
        // Ohne lesbaren Text gibt es keine Marke zu finden; mit Text entscheidet die Frage nach der Packung.
        if !text.isEmpty {
            let i = await m.waehleFest(jpeg: jpeg, frage: EssensFragen.packungFrage, optionen: ["ja", "nein"], keins: nil)
            if i != 1 { return weiter(i == 0 ? "verpacktes Produkt mit Aufdruck" : "keine Antwort auf die Frage nach der Packung") }
        }
        guard let a = await m.waehleFest(jpeg: jpeg, frage: EssensFragen.aufbauFrage, optionen: EssensFragen.aufbau, keins: nil) else {
            return weiter("keine Antwort auf die Frage nach dem Aufbau")
        }
        guard a <= 1 else { return weiter(EssensFragen.aufbau[a]) }

        // Je Gruppe genau die Einträge ihrer Kategorien, in der Reihenfolge der Tabelle. Die Getränkeliste bewusst
        // ohne die Milchprodukte: Mit ihnen in der Liste wurde der Cappuccino zu „Kaffee mit Milch“.
        var auswahl: [Lebensmittel]
        if art == .getraenk {
            auswahl = tabelle.eintraege.filter { $0.kategorie == "getraenk" }
        } else {
            guard let g = await m.waehleFest(jpeg: jpeg, frage: EssensFragen.gruppeFrage,
                                             optionen: EssensFragen.gruppen.map(\.name), keins: EssensFragen.keineGruppe) else {
                return weiter("keine Gruppe passt")
            }
            let gruppe = EssensFragen.gruppen[g]
            auswahl = tabelle.eintraege.filter { gruppe.kategorien.contains($0.kategorie) }
        }
        guard !auswahl.isEmpty,
              let i = await m.waehleFest(jpeg: jpeg, frage: EssensFragen.tabelleFrage, optionen: auswahl.map(\.name),
                                         keins: EssensFragen.keinEintrag) else {
            return weiter("kein Eintrag der Nährwerttabelle passt")
        }
        // Gegenprobe: dieselbe Frage mit umgedrehter Liste. Bei langen Listen hängt die Antwort sonst an der
        // Reihenfolge (Vorprobe 26.11., 41 Getränke: vorwärts 17, rückwärts 21 von 27 richtig; waren beide gleich,
        // stimmten 17 von 18). Nur was beide Male gleich herauskommt, gilt.
        let rueck = Array(auswahl.reversed())
        let j = await m.waehleFest(jpeg: jpeg, frage: EssensFragen.tabelleFrage, optionen: rueck.map(\.name),
                                   keins: EssensFragen.keinEintrag)
        guard let j else {
            return weiter("unsicher: Liste vorwärts „\(auswahl[i].name)“, rückwärts „\(EssensFragen.keinEintrag)“")
        }
        if rueck[j].id != auswahl[i].id {
            // Zwei verschiedene Antworten: Stichfrage nur zwischen diesen beiden, wieder in beiden Reihenfolgen.
            // Kommt beide Male dasselbe heraus, gilt es als Vorschlag mit niedriger Sicherheit (der Nutzer soll
            // prüfen); sonst läuft die große Frage.
            let paar = [auswahl[i], rueck[j]]
            func stich(_ p: [Lebensmittel]) async -> Lebensmittel? {
                let frage = "Was ist auf dem Foto zu sehen?\n" + p.map { "- \($0.name)" }.joined(separator: "\n")
                return await m.waehleFest(jpeg: jpeg, frage: frage, optionen: p.map(\.name), keins: nil).map { p[$0] }
            }
            guard let x = await stich(paar), let y = await stich(paar.reversed()), x.id == y.id else {
                return weiter("unsicher: Liste vorwärts „\(paar[0].name)“, rückwärts „\(paar[1].name)“, auch die Stichfrage hängt an der Reihenfolge")
            }
            EssensProtokoll.notiere("regel", "Kleine Fragen: ein Posten, unsicher",
                                    eingabe: "Liste vorwärts „\(paar[0].name)“, rückwärts „\(paar[1].name)“",
                                    ausgabe: "Stichfrage zwischen beiden: \(x.name) (Sicherheit niedrig, bitte prüfen)")
            return (x, false)
        }
        EssensProtokoll.notiere("regel", "Kleine Fragen: ein Posten",
                                eingabe: "Aufbau: \(EssensFragen.aufbau[a])",
                                ausgabe: "\(auswahl[i].name) (aus \(auswahl.count) Einträgen der Nährwerttabelle)")
        return (auswahl[i], true)
    }

    /// Markenprodukt am Text auf der Packung erkennen, ohne das Modell nach Marke und Sorte zu fragen: Steht eine
    /// Marke der eigenen Produktliste im gelesenen Text, zählt das Produkt, dessen Name dort ebenfalls steht
    /// („yfood … cold brew coffee“). Passt kein Name ganz, aber genau ein Produkt teilweise („true fruits … green“),
    /// gilt das mit mittlerer Sicherheit; sonst wählt das Modell am Foto unter den Produkten der Marke.
    /// Die Texterkennung liest Marken zuverlässiger als das Modell (26.11.: „truee fruits“, „Mivonne“).
    func produktAusText(_ text: [String], notiz: String, jpeg: Data, mengen: MengenAngabe) async -> Kandidat? {
        let woerter = Suchtext.woerter(text.joined(separator: " "))
        guard !woerter.isEmpty else { return nil }
        let zusammen = woerter.joined()
        func steht(_ name: String) -> Bool {
            let n = Suchtext.woerter(name).joined()
            guard n.count >= 3 else { return false }
            // Kurze Marken („ESN“) nur als eigenes Wort, sonst stecken sie zufällig in anderen Wörtern.
            return n.count >= 5 ? zusammen.contains(n) : woerter.contains(n)
        }
        var marke: String?
        for p in produkte.eintraege where !p.marke.isEmpty {
            if ([p.marke] + (p.markenAlias ?? [])).contains(where: steht) { marke = p.marke; break }
        }
        guard let marke else { return nil }
        let liste = produkte.eintraege.filter { $0.marke == marke }
        let vorrat = woerter + Suchtext.woerter(notiz)
        var wahl: ProduktEintrag?
        var wie = ""
        var genau = false
        let ganz = Self.textTreffer(liste, vorrat: vorrat)
        if ganz.count == 1 {
            let e = await eines(aus: ganz[0], vorrat: vorrat, restaurant: marke, jpeg: jpeg)
            wahl = e.produkt; genau = e.genau; wie = "Name steht auf der Packung (\(e.wie))"
        } else {
            let teilweise = liste.filter { p in
                Self.produktKern([p.name, p.sorte ?? ""].joined(separator: " ")).contains { w in
                    w.count >= 4 && vorrat.contains { Suchtext.gleich($0, w) }
                }
            }
            if teilweise.count == 1 {
                wahl = teilweise[0]; wie = "ein Wort des Namens steht auf der Packung, kein anderes Produkt der Marke passt"
            } else if let m = modell {
                let auswahl = teilweise.count > 1 ? teilweise : liste
                if let i = await m.waehleFest(jpeg: jpeg, frage: "Auf dem Foto ist ein Produkt von \(marke). Welches davon ist es?",
                                              optionen: auswahl.map(\.anzeigeName), keins: EssensFragen.keinEintrag) {
                    wahl = auswahl[i]; wie = "Modell hat unter \(auswahl.count) Produkten der Marke gewählt"
                }
            }
        }
        guard let p = wahl else {
            EssensProtokoll.notiere("regel", "Marke „\(marke)“ steht auf dem Foto, aber kein Produkt der Liste passt",
                                    eingabe: text.joined(separator: " | "), ausgabe: "weiter mit dem Modell")
            return nil
        }
        var k = kandidat(produkt: p, quelle: .produktliste, vorschlag: p.packung, mengen: mengen)
        if !genau { k.sicherheit = min(k.sicherheit, 1) }
        EssensProtokoll.notiere("regel", "Text auf der Packung nennt ein Produkt von \(marke)", eingabe: text.joined(separator: " | "),
                                ausgabe: "\(p.anzeigeName) (\(wie)) · \(k.posten.kcal.map { String(Int($0.rounded())) } ?? "–") kcal")
        return k
    }
}
