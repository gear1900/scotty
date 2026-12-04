import Foundation
#if canImport(FoundationModels) && !targetEnvironment(simulator)
import FoundationModels
#endif

/// Name einer Mahlzeit aus mehreren Teilen („Schnitzel mit Pommes“). Ist die Claude-Prüfung an, nimmt Scotty Claudes
/// Beschreibung des Hauptfotos (`claudeName`, Entscheid 1.12., F6). Sonst – oder wenn Claude das Hauptfoto nicht geprüft hat –
/// vergibt das Sprachmodell auf dem iPhone den Namen, sobald Teile zusammengefasst werden; Notizen sind nur Hinweise, nie
/// selbst der Name (Entscheid 26.11.: „Rechne mit 40ml ist heinz original“ ist kein Mahlzeitname). Feste Regeln vorher:
/// Wasser und Unbekanntes zählen nicht, zwei Teile von einem Restaurant der Produktliste heißen „<Restaurant>-Menü“.
public enum MahlzeitNamen {
    /// Ändern sich Fotos oder Teile, wird neu benannt. Das „2|“ vorne verwirft Namen der alten Fassung (28.11.: der
    /// alte Auftrag hatte „McDonald's-Menü“ als Beispiel, und aus Fisch-Curry, Pommes und Pepsi wurde genau das).
    public static func schluessel(_ b: MahlzeitBlock) -> String {
        "2|" + b.eintragIds.sorted().joined(separator: ",") + "|"
            + Set(b.teile.map { Textform.suche($0.name) }).sorted().joined(separator: ",")
    }

    /// Teile, die nichts über die Mahlzeit sagen, kommen nicht in den Namen (28.11. am 16 Pro: „Schwarztee mit
    /// Flasche“, „Spinat mit Wasser“, „Currywurst-Dose“ aus „Unbekannt“).
    static let ohneAussage: Set<String> = ["wasser", "unbekannt", "flasche", "glas", "tasse", "becher"]

    /// Teile für den Namen: ohne Wasser und Unbekanntes, jeder nur einmal, Reihenfolge bleibt.
    static func namensTeile(_ teile: [String]) -> [String] {
        var gesehen = Set<String>()
        return teile.filter { t in
            let n = Textform.suche(t)
            return !n.isEmpty && !ohneAussage.contains(n) && !n.hasPrefix("wasser ") && gesehen.insert(n).inserted
        }
    }

    /// Mindestens zwei Teile von einem Restaurant der Produktliste: „McDonald's-Menü“, ohne Modell. Das Modell ließ das
    /// Restaurant sonst weg, obwohl es in den Teilen stand („Pommes mit Pommes“, 28.11. am 16 Pro).
    static func restaurantName(_ teile: [String]) -> String? {
        guard let r = EssensAuswertung.restaurant(umfeld: teile) else { return nil }
        let kurz = Textform.suche(r).replacingOccurrences(of: " ", with: "")
        let anzahl = teile.filter { Textform.suche($0).replacingOccurrences(of: " ", with: "").hasPrefix(kurz) }.count
        return anzahl >= 2 ? "\(r)-Menü" : nil
    }

    /// Ohne Modell: die Teile („Hamburger, Pommes + 3“).
    public static func ersatz(_ b: MahlzeitBlock) -> String { b.titel(notizen: []) }

    /// Längster Name aus Claudes Beschreibung; Claude schreibt ganze Gerichte („Schweinefilet mit Spätzle und
    /// Pilzrahmsoße“ hat 42 Zeichen), die Zeile kürzt die Anzeige selbst.
    static let claudeHoechstens = 60

    /// Name von Claude ohne eigenen Aufruf: die Beschreibung, die Claude beim Prüfen zum Hauptfoto der Mahlzeit
    /// geschrieben hat. Hauptfoto ist das Foto mit den meisten kcal (bei Gleichstand das erste), Reste zählen nicht;
    /// Nachschlag und Getränk daneben ändern den Namen so nicht. `nil`, wenn das Hauptfoto keine Prüfung von Claude für
    /// seine aktuelle Revision hat (Claude aus, läuft noch oder ist gescheitert): Dann benennt das iPhone.
    public static func claudeName(_ fotos: [(eintrag: Eintrag, auswertung: GeraetAuswertung?)]) -> String? {
        func kcal(_ a: GeraetAuswertung?) -> Double { (a?.posten ?? []).compactMap(\.kcal).reduce(0, +) }
        guard let haupt = fotos.filter({ $0.eintrag.restZu == nil }).max(by: { kcal($0.auswertung) < kcal($1.auswertung) }),
              let a = haupt.auswertung, a.revision >= haupt.eintrag.revision,
              let c = a.claude, c.revision == a.revision else { return nil }
        return saeubern(c.beschreibung, hoechstens: claudeHoechstens)
    }

    /// Antwort des Modells säubern: eine Zeile, ohne Anführungszeichen und Punkt, höchstens 40 Zeichen.
    static func saeubern(_ text: String, hoechstens: Int = 40) -> String? {
        var t = text.components(separatedBy: .newlines).first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? ""
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'„“”«»*.:"))
        if t.lowercased().hasPrefix("name") { t = String(t.drop { $0 != ":" }.dropFirst()).trimmingCharacters(in: .whitespaces) }
        guard !t.isEmpty, t.count <= hoechstens else { return nil }
        return t
    }

    static func frage(teile: [String], notizen: [String]) -> String {
        var f = "Teile der Mahlzeit: \(teile.joined(separator: ", "))."
        let n = notizen.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !n.isEmpty { f += " Notizen des Nutzers (nur als Hinweis): \(n.joined(separator: " | "))." }
        return f + " Wie heißt diese Mahlzeit? Antworte nur mit dem Namen."
    }

    /// Name vom Sprachmodell, `nil` ohne Modell oder bei unbrauchbarer Antwort.
    public static func benennen(teile: [String], notizen: [String]) async -> String? {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        if #available(iOS 27.0, *) {
            guard SystemLanguageModel.default.isAvailable else { return nil }
            let frage = frage(teile: teile, notizen: notizen)
            return await EssensModellAuswahl.mitFrist {
                // Beispiele ohne Marke und ohne Teile, die oft vorkommen: Das Modell übernimmt Beispiele sonst wörtlich
                // (28.11., 24 Mahlzeiten am 16 Pro: alte Fassung zweimal „McDonald's-Menü“ ohne McDonald's).
                let s = LanguageModelSession(model: SystemLanguageModel.default, instructions: """
                    Du gibst Mahlzeiten in einer deutschen Ernährungs-App einen kurzen Namen mit 1 bis 4 Wörtern, \
                    gebildet aus den genannten Teilen, z. B. „Nudeln mit Tomatensoße“ oder „Brot mit Käse“. Eine Marke \
                    oder ein Restaurant nennst du nur, wenn der Name wörtlich in den Teilen steht. Keine Mengen, keine \
                    Kalorien.
                    """)
                guard let r = try? await s.respond(to: frage, options: GenerationOptions(samplingMode: .greedy)) else { return nil }
                return saeubern(r.content)
            }
        }
        #endif
        return nil
    }
}

extension ScottyKern {
    /// Name für „Heute bisher“ und die Mahlzeit-Seite. Ein einzelner Teil heißt wie er selbst; mehrere Teile benennt
    /// Claude, wenn die Claude-Prüfung an ist und das Hauptfoto geprüft hat (`MahlzeitNamen.claudeName`), sonst das
    /// Modell auf dem iPhone (einmal, gemerkt in `Geraet/mahlzeiten.json`), bis dahin stehen die Teile da.
    public func mahlzeitName(_ b: MahlzeitBlock) -> String {
        if b.istTraining { return b.teile.first?.titel ?? "Training" }
        guard Set(b.teile.map(\.name)).count > 1 else { return b.teile.first?.name ?? "Mahlzeit" }
        if claudeAktiv {
            let fotos = b.eintragIds.compactMap { id in speicher.eintrag(id).map { (eintrag: $0, auswertung: geraetErgebnisse[id]) } }
            if let n = MahlzeitNamen.claudeName(fotos) { return n }
        }
        let teile = MahlzeitNamen.namensTeile(b.teile.map(\.name))
        if teile.count <= 1 { return teile.first ?? b.teile.first?.name ?? "Mahlzeit" }
        if let r = MahlzeitNamen.restaurantName(teile) { return r }
        let k = MahlzeitNamen.schluessel(b)
        if mahlzeitNamenGeladen == false { mahlzeitNamenLaden() }
        if let n = mahlzeitNamen[k] { return n }
        if !mahlzeitNamenLaufend.contains(k) {
            mahlzeitNamenLaufend.insert(k)
            let notizen = b.eintragIds.compactMap { speicher.eintrag($0)?.notiz }
            Task { @MainActor in
                if let n = await MahlzeitNamen.benennen(teile: teile, notizen: notizen) {
                    mahlzeitNamen[k] = n
                    mahlzeitNamenSpeichern()
                }
            }
        }
        return MahlzeitNamen.ersatz(b)
    }

    var mahlzeitNamenDatei: URL { ort.geraetOrdner.appendingPathComponent("mahlzeiten.json") }

    func mahlzeitNamenLaden() {
        mahlzeitNamenGeladen = true
        guard let d = try? Data(contentsOf: mahlzeitNamenDatei),
              let n = try? JSONFormat.dekodierer(.geraet).decode([String: String].self, from: d) else { return }
        mahlzeitNamen = n
    }

    func mahlzeitNamenSpeichern() {
        // Nur die letzten 300 Mahlzeiten behalten.
        let behalten = mahlzeitNamen.count > 300 ? Dictionary(uniqueKeysWithValues: mahlzeitNamen.suffix(300).map { ($0.key, $0.value) }) : mahlzeitNamen
        guard let d = try? JSONFormat.kodierer(.geraet).encode(behalten) else { return }
        try? Dateien.ordnerAnlegen(ort.geraetOrdner)
        try? Dateien.schreibeAtomar(d, nach: mahlzeitNamenDatei)
    }
}
