import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Fertig gerechnete Wochenzahlen für „Aufgefallen“ in der Wochen-Story. Das Modell sieht nur diese Zahlen.
public struct WochenZahlen: Equatable, Sendable {
    public struct Tag: Equatable, Sendable {
        public var name: String
        public var kcal: Double
        public init(name: String, kcal: Double) { self.name = name; self.kcal = kcal }
    }
    public var tageMitEintraegen: Int
    public var zielArt: TagesZiele.KcalArt
    public var kcalZiel: Double?
    public var untergrenzeKcal: Double?
    public var eiweissZielG: Double?
    public var tageUnterEiweissZiel: Int
    public var groessterTag: Tag?
    public var kleinsterTag: Tag?
    public var tageUnterUntergrenze: Int
    public var trainingstage: Int?

    public init(tageMitEintraegen: Int, zielArt: TagesZiele.KcalArt = .mindestens, kcalZiel: Double? = nil,
                untergrenzeKcal: Double? = nil, eiweissZielG: Double? = nil, tageUnterEiweissZiel: Int = 0,
                groessterTag: Tag? = nil, kleinsterTag: Tag? = nil, tageUnterUntergrenze: Int = 0,
                trainingstage: Int? = nil) {
        self.tageMitEintraegen = tageMitEintraegen; self.zielArt = zielArt; self.kcalZiel = kcalZiel
        self.untergrenzeKcal = untergrenzeKcal; self.eiweissZielG = eiweissZielG
        self.tageUnterEiweissZiel = tageUnterEiweissZiel; self.groessterTag = groessterTag
        self.kleinsterTag = kleinsterTag; self.tageUnterUntergrenze = tageUnterUntergrenze
        self.trainingstage = trainingstage
    }

    public var verbieteWenigerEssen: Bool { zielArt == .hoechstens }

    public var erlaubteZahlen: [Double] {
        var z: [Double] = [Double(tageMitEintraegen), Double(tageUnterEiweissZiel), Double(tageUnterUntergrenze)]
        for w in [kcalZiel, untergrenzeKcal, eiweissZielG, groessterTag?.kcal, kleinsterTag?.kcal,
                  trainingstage.map(Double.init)] { if let w { z.append(w) } }
        if let g = groessterTag, let k = kleinsterTag { z.append(g.kcal - k.kcal) }
        return z
    }

    /// Fester Ersatzsatz oder `nil`, wenn nichts Auffälliges da ist. Rangfolge: zu wenig erfasst, Eiweiß, große Spanne,
    /// Training.
    public var ersatz: String? {
        guard tageMitEintraegen >= 2 else { return nil }
        if tageUnterUntergrenze >= 2 {
            return "An \(tageUnterUntergrenze) Tagen war wenig erfasst. Falls das stimmt, ist das zu wenig, und mehr zu essen wäre hier sinnvoll."
        }
        if let z = eiweissZielG, tageUnterEiweissZiel >= 1 {
            return "An \(tageUnterEiweissZiel) von \(tageMitEintraegen) Tagen lag das Eiweiß unter deinem Ziel von \(Zahlformat.ganz(z)) g."
        }
        if let g = groessterTag, let k = kleinsterTag, g.kcal - k.kcal > 800 {
            return "Zwischen deinem kleinsten Tag (\(k.name), \(Zahlformat.ganz(k.kcal)) kcal) und dem größten (\(g.name), \(Zahlformat.ganz(g.kcal)) kcal) lagen \(Zahlformat.ganz(g.kcal - k.kcal)) kcal."
        }
        if let t = trainingstage, t >= 1 {
            return "Diese Woche hast du an \(t) Tagen trainiert."
        }
        return nil
    }
}

/// Drei Texte mit Gerätemodell und festem Ersatz: „Von Scotty“, Abendbericht, Woche „Aufgefallen“.
/// Ablauf: Code rechnet Lage und nächsten Schritt, das Modell bekommt nur diese fertigen Angaben und formuliert einen Text,
/// danach prüft `TextLeitplanken`. Fällt etwas durch (oder fehlt das Modell), kommt der Ersatztext mit denselben Zahlen.
public enum ScottyTexte {
    /// Schreibt aus Anweisung und Eingabe einen Text oder liefert `nil`. Für Tests austauschbar.
    public typealias Schreiber = @Sendable (_ anweisung: String, _ eingabe: String) async -> String?

    static let ton = "Schreibe auf Deutsch in der Du-Form, freundlich und kurz, ohne Vorwurf, ohne Emojis. Verwende ausschließlich Zahlen aus der Eingabe, rechne nichts selbst. Keine Diagnosen, keine Moral beim Essen, kein Rat zu weniger Essen."

    /// Ein Satz für „Von Scotty“ (höchstens 200 Zeichen): Stand des Tages und genau ein nächster kleiner Schritt.
    public static func scottyNotiz(heute: Heute?, ziele: Ziele, zielArt: TagesZiele.KcalArt,
                                  untergrenzeKcal: Double? = nil, jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current,
                                  schreiber: Schreiber? = nil) async -> String {
        let lage = TagesLage(heute: heute, ziele: ziele, zielArt: zielArt, untergrenzeKcal: untergrenzeKcal,
                             jetzt: jetzt, kalender: kalender)
        let ersatz = lage.ersatzNotiz
        guard let schritt = lage.schritte.first else { return ersatz }
        let eingabe = "Stand: \(lage.standText).\nGenau ein nächster Schritt: \(schritt.tat).\(schritt.befund.isEmpty ? "" : "\nBefund: \(schritt.befund).")"
        let anweisung = "Du schreibst die Notiz „Von Scotty“ einer Ernährungs-App: genau ein Satz mit Stand und dem einen nächsten Schritt. \(ton)"
        return await modellOderErsatz(anweisung: anweisung, eingabe: eingabe, ersatz: ersatz, maxLaenge: 200,
                                      erlaubt: lage.erlaubteZahlen, verbiete: lage.verbieteWenigerEssen, schreiber: schreiber)
    }

    /// Abendbericht für eine Mitteilung (höchstens 220 Zeichen): Stand heute, was zum Ziel fehlt, ein bis zwei Tipps ohne Aufwand.
    public static func abendbericht(heute: Heute?, ziele: Ziele, zielArt: TagesZiele.KcalArt,
                                    untergrenzeKcal: Double? = nil, jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current,
                                    schreiber: Schreiber? = nil) async -> String {
        let lage = TagesLage(heute: heute, ziele: ziele, zielArt: zielArt, untergrenzeKcal: untergrenzeKcal,
                             jetzt: jetzt, kalender: kalender)
        let ersatz = lage.ersatzAbend
        guard lage.hatEintraege else { return ersatz }
        let fehlt = lage.schritte.prefix(2).map { "- \($0.befund)" }.joined(separator: "\n")
        let tipps = lage.schritte.prefix(2).map { "- \($0.tat)" }.joined(separator: "\n")
        let eingabe = "\(lage.heuteText)\nBefunde:\n\(fehlt)\nTipps (nimm höchstens zwei):\n\(tipps)"
        let anweisung = "Du schreibst den Abendbericht einer Ernährungs-App als kurze Mitteilung, höchstens 200 Zeichen: Stand heute, was zum Ziel fehlt, ein bis zwei einfache Tipps. \(ton)"
        return await modellOderErsatz(anweisung: anweisung, eingabe: eingabe, ersatz: ersatz, maxLaenge: 220,
                                      erlaubt: lage.erlaubteZahlen, verbiete: lage.verbieteWenigerEssen, schreiber: schreiber)
    }

    /// Ein Satz für „Aufgefallen“ in der Wochen-Story, oder `nil`, wenn nichts auffällt.
    public static func wocheAufgefallen(zahlen: WochenZahlen, schreiber: Schreiber? = nil) async -> String? {
        guard let ersatz = zahlen.ersatz else { return nil }
        let eingabe = "Fakt der Woche: \(ersatz)"
        let anweisung = "Du formulierst für den Wochenrückblick einer Ernährungs-App einen einzigen Satz zu einem Fakt, höchstens 160 Zeichen. Übernimm den Fakt inhaltlich, ändere keine Zahl. \(ton)"
        return await modellOderErsatz(anweisung: anweisung, eingabe: eingabe, ersatz: ersatz, maxLaenge: 200,
                                      erlaubt: zahlen.erlaubteZahlen, verbiete: zahlen.verbieteWenigerEssen,
                                      schreiber: schreiber)
    }

    static func modellOderErsatz(anweisung: String, eingabe: String, ersatz: String, maxLaenge: Int, erlaubt: [Double],
                                 verbiete: Bool, schreiber: Schreiber?) async -> String {
        let s: Schreiber = schreiber ?? { a, e in await ModellText.schreibe(anweisung: a, eingabe: e) }
        guard let roh = await s(anweisung, eingabe) else { return ersatz }
        let text = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        return TextLeitplanken.pruefe(text: text, erlaubteZahlen: erlaubt, maxLaenge: maxLaenge, verbieteWenigerEssen: verbiete)
            ? text : ersatz
    }
}

/// Gerätemodell für kurze Sätze. Gibt `nil` zurück, wenn es fehlt, scheitert oder zu lange braucht.
enum ModellText {
    static let hoechstens: Duration = .seconds(15)

    static func schreibe(anweisung: String, eingabe: String) async -> String? {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        if #available(iOS 27.0, *) {
            return await withTaskGroup(of: String?.self) { g in
                g.addTask { await ModellText27.schreibe(anweisung: anweisung, eingabe: eingabe) }
                g.addTask { try? await Task.sleep(for: hoechstens); return nil }
                let erstes = await g.next() ?? nil
                g.cancelAll()
                return erstes
            }
        }
        #endif
        return nil
    }
}

#if canImport(FoundationModels) && !targetEnvironment(simulator)
@available(iOS 27.0, *)
@Generable
struct SatzAntwort {
    @Guide(description: "Der fertige Text auf Deutsch, ohne Anführungszeichen.")
    var text: String
}

@available(iOS 27.0, *)
enum ModellText27 {
    static func schreibe(anweisung: String, eingabe: String) async -> String? {
        let modell = SystemLanguageModel.default
        guard modell.isAvailable else { return nil }
        do {
            let s = LanguageModelSession(model: modell, instructions: anweisung)
            let r = try await s.respond(to: eingabe, generating: SatzAntwort.self,
                                        options: GenerationOptions(samplingMode: .greedy))
            return r.content.text
        } catch {
            return nil
        }
    }
}
#endif
