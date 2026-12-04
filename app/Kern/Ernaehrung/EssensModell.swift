import CoreGraphics
import Foundation
import ImageIO
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Was das Sprachmodell auf dem Foto erkennt: Bestandteile mit Name, Marke/Sorte und Mengenvorschlag.
/// Bewusst OHNE Nährwerte (Probe 25.11.: erkennt gut, rechnet schlecht).
public struct ErkannterBestandteil: Hashable, Sendable {
    public var name: String
    public var marke: String?
    public var sorte: String?
    /// Verpacktes Produkt (Flasche, Dose, Packung mit Aufdruck)?
    public var istPackung: Bool
    /// Mengenvorschlag in g bzw. ml, `nil` = keiner.
    public var menge: Double?
    public var einheit: String
    public var istGetraenk: Bool
    /// Wie viel vom Bild das Teil einnimmt, in Prozent (Schätzung des Modells), `nil` = nicht gefragt.
    /// Kleine Teile am Rand oder im Hintergrund zählen nicht mit (Entscheid 26.11.).
    public var anteil: Double?

    public init(name: String, marke: String? = nil, sorte: String? = nil, istPackung: Bool = false,
                menge: Double? = nil, einheit: String = "g", istGetraenk: Bool = false, anteil: Double? = nil) {
        self.name = name; self.marke = marke; self.sorte = sorte; self.istPackung = istPackung; self.menge = menge
        self.einheit = einheit; self.istGetraenk = istGetraenk; self.anteil = anteil
    }
}

public struct ModellErkennung: Hashable, Sendable {
    public var beschreibung: String
    public var bestandteile: [ErkannterBestandteil]
    public init(beschreibung: String, bestandteile: [ErkannterBestandteil]) {
        self.beschreibung = beschreibung; self.bestandteile = bestandteile
    }
}

/// Vom Etikett abgelesene Werte je 100 g/ml.
public struct EtikettAblesung: Hashable, Sendable {
    public var werte: Naehrwerte100
    /// `g` oder `ml`
    public var einheit: String
    /// Packungsinhalt, falls lesbar.
    public var packung: Double?
    public init(werte: Naehrwerte100, einheit: String, packung: Double? = nil) {
        self.werte = werte; self.einheit = einheit; self.packung = packung
    }
}

/// Sprachmodell für die Essens-Kette. Hinter einem Protokoll, damit Tests ohne Modell laufen.
public protocol EssensModell: Sendable {
    /// z. B. „SystemLanguageModel iOS 27.2“
    var name: String { get }
    func bestandteile(jpeg: Data, notiz: String?, text: [String], art: Art) async -> ModellErkennung?
    /// Wie oben; mit `nurVordergrund` soll das Modell nur nennen, was vorne in der Bildmitte liegt oder gehalten wird
    /// (Probe 26.11.: Auf dem Pommes-Foto meldete es die Burger-Schachtel aus der Bildecke als „Burger“ mit).
    func bestandteile(jpeg: Data, notiz: String?, text: [String], art: Art, nurVordergrund: Bool) async -> ModellErkennung?
    /// Werte einer Nährwerttabelle aus dem erkannten Text ablesen (je 100 g/ml).
    func etikett(text: [String]) async -> EtikettAblesung?
    /// Welches der Produkte ist auf dem Foto? Index in `optionen` oder `nil` (z. B. Burger einer erkannten Kette).
    func waehle(jpeg: Data, frage: String, optionen: [String]) async -> Int?
    /// Wie `waehle`, aber mit fester Auswahl: Das Modell kann nur eine der Möglichkeiten ausgeben (keine Nummer).
    /// Fragen-Reihe 26.11.: Liste vorwärts und rückwärts ergab so 33 von 36 gleiche Antworten, mit Nummer 26 von 36.
    /// Die Möglichkeit `keins` (z. B. „keins davon“) wird mit angeboten; wählt das Modell sie, kommt `nil` zurück.
    func waehleFest(jpeg: Data, frage: String, optionen: [String], keins: String?) async -> Int?
    /// Nur Text, ohne Foto: Welches Essen oder Getränk nennt die Notiz? `nil`, wenn sie keins nennt.
    /// (Reihe „notizen“ 27.11.: zieht das Genannte auch mit Tippfehlern heraus, 0,4 s; als Liste umschreiben kann
    /// das Modell eine Notiz dagegen nicht.)
    func notizEssen(_ notiz: String) async -> String?
    /// Feste Auswahl nur aus Text (ohne Foto).
    func waehleFestText(frage: String, optionen: [String], keins: String?) async -> Int?
}

extension EssensModell {
    public func waehle(jpeg: Data, frage: String, optionen: [String]) async -> Int? { nil }
    public func waehleFest(jpeg: Data, frage: String, optionen: [String], keins: String?) async -> Int? {
        await waehle(jpeg: jpeg, frage: frage, optionen: optionen)
    }
    public func notizEssen(_ notiz: String) async -> String? { nil }
    public func waehleFestText(frage: String, optionen: [String], keins: String?) async -> Int? { nil }
    public func bestandteile(jpeg: Data, notiz: String?, text: [String], art: Art, nurVordergrund: Bool) async -> ModellErkennung? {
        await bestandteile(jpeg: jpeg, notiz: notiz, text: text, art: art)
    }
}

/// Strichcodes und Text auf dem Foto. Hinter einem Protokoll, damit Tests ohne Vision laufen.
public protocol EssensBildLeser: Sendable {
    func strichcodes(_ jpeg: Data) async -> [String]
    func text(_ jpeg: Data) async -> [String]
}

/// Vision auf dem Gerät (im Simulator liefert Vision nichts Brauchbares, siehe `BildAnalyse`).
public struct VisionEssensBildLeser: EssensBildLeser {
    public init() {}

    public func strichcodes(_ jpeg: Data) async -> [String] {
        guard let bild = BildAnalyse.vorbereiten(jpeg, kante: 1600) else { return [] }
        #if targetEnvironment(simulator)
        _ = bild
        return []
        #else
        do {
            var r = DetectBarcodesRequest()
            r.symbologies = [.ean13, .ean8, .upce]
            let gefunden = try await r.perform(on: bild)
            var aus: [String] = []
            for b in gefunden {
                if let s = b.payloadString?.filter(\.isNumber), (8...14).contains(s.count), !aus.contains(s) { aus.append(s) }
            }
            return aus
        } catch {
            return []
        }
        #endif
    }

    /// Mehr Zeilen als bei Trainingsfotos, damit eine ganze Nährwerttabelle hineinpasst.
    public func text(_ jpeg: Data) async -> [String] {
        await BildAnalyse.text(fuer: jpeg, maxZeilen: 40)
    }
}

public enum EssensModellAuswahl {
    /// Gerätemodell, wenn vorhanden (iOS 27, Apple Intelligence, kein Simulator); sonst `nil`.
    public static func geraet() -> EssensModell? {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        if #available(iOS 27.0, *) {
            guard SystemLanguageModel.default.isAvailable else { return nil }
            return GeraeteEssensModell()
        }
        #endif
        return nil
    }

    /// Länger wartet niemand; danach geht es ohne Modell weiter.
    public static let hoechstens: Duration = .seconds(25)

    static func mitFrist<T: Sendable>(_ arbeit: @escaping @Sendable () async -> T?) async -> T? {
        await withTaskGroup(of: T?.self) { g in
            g.addTask { await arbeit() }
            g.addTask {
                try? await Task.sleep(for: hoechstens)
                if !Task.isCancelled {
                    EssensProtokoll.notiere("fehler", "Frist abgelaufen",
                                            ausgabe: "Keine Antwort des Modells nach \(hoechstens.components.seconds) s")
                }
                return nil
            }
            let erstes = await g.next() ?? nil
            g.cancelAll()
            return erstes
        }
    }
}

#if canImport(FoundationModels) && !targetEnvironment(simulator)
@available(iOS 27.0, *)
@Generable
struct ModellWahlAntwort {
    @Guide(description: "Nummer des passenden Produkts aus der Liste, 0 wenn keins passt")
    var nummer: Int
}

/// Antwort mit einem Textfeld. Name und Beschreibung sind genau die der Fragen-Reihe im Prüfstand, an der die
/// Fragen gemessen wurden; das Schema geht mit ans Modell, schon ein anderer Name kann Antworten ändern.
@available(iOS 27.0, *)
@Generable
struct BatterieFeld {
    @Guide(description: "Die Antwort")
    var antwort: String
}

@available(iOS 27.0, *)
@Generable
struct ModellBestandteil {
    @Guide(description: "Was ist es? Kurzer deutscher Name ohne Marke, z. B. „Reis“, „Hähnchenbrust“, „Proteindrink“, „Cola Zero“")
    var name: String
    @Guide(description: "Marke oder Restaurant, wenn auf Packung, Becher, Tüte, Box oder Papier lesbar ODER am Logo erkennbar (z. B. gelbes M = „McDonald's“, Krone = „Burger King“, „yfood“, „Paulaner“), sonst leer")
    var marke: String
    @Guide(description: "Sorte bzw. Geschmack laut Packung (z. B. „Happy Banana“, „Spezi Zero“), sonst leer")
    var sorte: String
    @Guide(description: "true, wenn es eine Flasche, Dose oder Packung mit Aufdruck ist")
    var istPackung: Bool
    @Guide(description: "Geschätzte Menge auf dem Foto: Gramm bei Essen, Milliliter bei Getränken; bei Packungen die Füllmenge laut Aufdruck, sonst 0")
    var menge: Double
    @Guide(description: "true bei Getränken")
    var istGetraenk: Bool
}

@available(iOS 27.0, *)
@Generable
struct ModellBestandteileAntwort {
    @Guide(description: "Was ist zu sehen? Ein kurzer Satz auf Deutsch.")
    var beschreibung: String
    @Guide(description: "Jeder sichtbare Bestandteil bzw. jedes Getränk einzeln, höchstens 6. Soße, Öl oder Dressing nur, wenn sichtbar.")
    var bestandteile: [ModellBestandteil]
}

/// Wie `ModellBestandteil`, zusätzlich mit dem Anteil am Bild (neue Regeln, K6).
@available(iOS 27.0, *)
@Generable
struct ModellBestandteilMitAnteil {
    @Guide(description: "Was ist es? Kurzer deutscher Name ohne Marke, z. B. „Reis“, „Hähnchenbrust“, „Proteindrink“, „Cola Zero“")
    var name: String
    @Guide(description: "Wie viel vom Bild nimmt es ein, in Prozent von 0 bis 100? Die Hauptsache vorne in der Mitte hat einen großen Anteil, etwas klein am Rand oder im Hintergrund einen kleinen.")
    var anteil: Int
    @Guide(description: "Marke oder Restaurant, wenn auf Packung, Becher, Tüte, Box oder Papier lesbar ODER am Logo erkennbar (z. B. gelbes M = „McDonald's“, Krone = „Burger King“, „yfood“, „Paulaner“), sonst leer")
    var marke: String
    @Guide(description: "Sorte bzw. Geschmack laut Packung (z. B. „Happy Banana“, „Spezi Zero“), sonst leer")
    var sorte: String
    @Guide(description: "true, wenn es eine Flasche, Dose oder Packung mit Aufdruck ist")
    var istPackung: Bool
    @Guide(description: "Geschätzte Menge auf dem Foto: Gramm bei Essen, Milliliter bei Getränken; bei Packungen die Füllmenge laut Aufdruck, sonst 0")
    var menge: Double
    @Guide(description: "true bei Getränken")
    var istGetraenk: Bool
}

@available(iOS 27.0, *)
@Generable
struct ModellBestandteileMitAnteilAntwort {
    @Guide(description: "Was ist zu sehen? Ein kurzer Satz auf Deutsch.")
    var beschreibung: String
    @Guide(description: "Jeder sichtbare Bestandteil bzw. jedes Getränk einzeln, höchstens 6. Soße, Öl oder Dressing nur, wenn sichtbar.")
    var bestandteile: [ModellBestandteilMitAnteil]
}

@available(iOS 27.0, *)
@Generable
struct ModellEtikettAntwort {
    @Guide(description: "true, wenn eine Nährwerttabelle im Text steht")
    var istTabelle: Bool
    @Guide(description: "true, wenn sich die Werte auf 100 ml beziehen, false bei 100 g")
    var jeHundertMl: Bool
    @Guide(description: "Energie in kcal je 100 g bzw. 100 ml, genau wie im Text")
    var kcal: Double
    @Guide(description: "Eiweiß in g je 100 g bzw. 100 ml, genau wie im Text")
    var eiweiss: Double
    @Guide(description: "Kohlenhydrate in g je 100 g bzw. 100 ml (nicht „davon Zucker“), genau wie im Text")
    var kohlenhydrate: Double
    @Guide(description: "Fett in g je 100 g bzw. 100 ml (nicht „davon gesättigte“), genau wie im Text")
    var fett: Double
    @Guide(description: "Füllmenge der Packung in g bzw. ml, wenn im Text genannt, sonst 0")
    var packung: Double
}

@available(iOS 27.0, *)
struct GeraeteEssensModell: EssensModell {
    var name: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "SystemLanguageModel iOS \(v.majorVersion).\(v.minorVersion)"
    }

    static let anweisung = "Du wertest Fotos aus einer Ernährungs-App aus. Der Nutzer lebt in Deutschland. Antworte auf Deutsch. Nenne nur, was du siehst; rechne keine Nährwerte."

    func waehle(jpeg: Data, frage: String, optionen: [String]) async -> Int? {
        guard !optionen.isEmpty else { return nil }
        return await EssensModellAuswahl.mitFrist {
            guard let bild = ModellArt27.bild(jpeg) else { return nil }
            let liste = optionen.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
            let prompt = "\(frage)\n\(liste)\nAntworte mit der Nummer, 0 wenn keins passt."
            let start = Zeitgeber.jetzt
            do {
                let s = LanguageModelSession(model: SystemLanguageModel.default, instructions: Self.anweisung)
                let r = try await s.respond(generating: ModellWahlAntwort.self,
                                            options: GenerationOptions(samplingMode: .greedy)) {
                    Attachment(bild)
                    prompt
                }
                let n = r.content.nummer
                let gewaehlt = n >= 1 && n <= optionen.count ? optionen[n - 1] : "keins"
                EssensProtokoll.notiere("modell", "Modell: Welches Produkt?", eingabe: prompt,
                                        ausgabe: "nummer=\(n) → \(gewaehlt)", sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
                return n >= 1 && n <= optionen.count ? n - 1 : nil
            } catch {
                EssensProtokoll.notiere("fehler", "Modell: Welches Produkt?", eingabe: prompt,
                                        ausgabe: "Fehler: \(error)", sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
                return nil
            }
        }
    }

    func waehleFest(jpeg: Data, frage: String, optionen: [String], keins: String?) async -> Int? {
        guard !optionen.isEmpty else { return nil }
        return await EssensModellAuswahl.mitFrist {
            guard let bild = ModellArt27.bild(jpeg) else { return nil }
            let alle = optionen + (keins.map { [$0] } ?? [])
            let start = Zeitgeber.jetzt
            do {
                let wurzel = DynamicGenerationSchema(name: "Antwort", properties: [
                    DynamicGenerationSchema.Property(name: "antwort", schema: DynamicGenerationSchema(name: "Auswahl", anyOf: alle)),
                ])
                let schema = try GenerationSchema(root: wurzel, dependencies: [])
                let s = LanguageModelSession(model: SystemLanguageModel.default, instructions: Self.anweisung)
                let r = try await s.respond(schema: schema, options: GenerationOptions(samplingMode: .greedy)) {
                    Attachment(bild)
                    frage
                }
                let a = try r.content.value(String.self, forProperty: "antwort")
                EssensProtokoll.notiere("modell", "Modell: feste Auswahl", eingabe: "\(frage)\nMöglichkeiten: \(alle.joined(separator: " · "))",
                                        ausgabe: a, sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
                return optionen.firstIndex(of: a)
            } catch {
                // Auch ein Abbruch durch Apples Schutzfilter landet hier und steht damit in der Mitschrift.
                EssensProtokoll.notiere("fehler", "Modell: feste Auswahl", eingabe: frage, ausgabe: "Fehler: \(error)",
                                        sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
                return nil
            }
        }
    }

    func notizEssen(_ notiz: String) async -> String? {
        await EssensModellAuswahl.mitFrist {
            let frage = EssensFragen.notizEinleitung(notiz) + EssensFragen.notizEssenFrage
            let start = Zeitgeber.jetzt
            do {
                let s = LanguageModelSession(model: SystemLanguageModel.default, instructions: Self.anweisung)
                let r = try await s.respond(to: Prompt { frage }, generating: BatterieFeld.self,
                                            options: GenerationOptions(samplingMode: .greedy))
                let a = r.content.antwort.trimmingCharacters(in: .whitespacesAndNewlines)
                EssensProtokoll.notiere("modell", "Modell: Was nennt die Notiz?", eingabe: frage, ausgabe: a,
                                        sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
                let klein = a.lowercased()
                return a.isEmpty || klein.hasPrefix("kein") || klein == "nichts" ? nil : a
            } catch {
                EssensProtokoll.notiere("fehler", "Modell: Was nennt die Notiz?", eingabe: frage, ausgabe: "Fehler: \(error)",
                                        sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
                return nil
            }
        }
    }

    func waehleFestText(frage: String, optionen: [String], keins: String?) async -> Int? {
        guard !optionen.isEmpty else { return nil }
        return await EssensModellAuswahl.mitFrist {
            let alle = optionen + (keins.map { [$0] } ?? [])
            let start = Zeitgeber.jetzt
            do {
                let wurzel = DynamicGenerationSchema(name: "Antwort", properties: [
                    DynamicGenerationSchema.Property(name: "antwort", schema: DynamicGenerationSchema(name: "Auswahl", anyOf: alle)),
                ])
                let schema = try GenerationSchema(root: wurzel, dependencies: [])
                let s = LanguageModelSession(model: SystemLanguageModel.default, instructions: Self.anweisung)
                let r = try await s.respond(to: Prompt { frage }, schema: schema, options: GenerationOptions(samplingMode: .greedy))
                let a = try r.content.value(String.self, forProperty: "antwort")
                EssensProtokoll.notiere("modell", "Modell: feste Auswahl (nur Text)", eingabe: "\(frage)\nMöglichkeiten: \(alle.joined(separator: " · "))",
                                        ausgabe: a, sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
                return optionen.firstIndex(of: a)
            } catch {
                EssensProtokoll.notiere("fehler", "Modell: feste Auswahl (nur Text)", eingabe: frage, ausgabe: "Fehler: \(error)",
                                        sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
                return nil
            }
        }
    }

    func bestandteile(jpeg: Data, notiz: String?, text: [String], art: Art) async -> ModellErkennung? {
        await bestandteile(jpeg: jpeg, notiz: notiz, text: text, art: art, nurVordergrund: false)
    }

    static let vordergrund = " Nenne nur, was vorne in der Bildmitte liegt oder gehalten wird. Was klein am Rand oder im Hintergrund steht, gehört nicht dazu."

    func bestandteile(jpeg: Data, notiz: String?, text: [String], art: Art, nurVordergrund: Bool) async -> ModellErkennung? {
        await EssensModellAuswahl.mitFrist {
            guard let bild = ModellArt27.bild(jpeg) else { return nil }
            var zusatz = ""
            if let n = notiz, !n.isEmpty { zusatz += " Notiz des Nutzers: „\(n)“." }
            if !text.isEmpty { zusatz += " Text auf dem Foto: \(text.prefix(15).joined(separator: " | "))." }
            let frage = (art == .getraenk ? "Welche Getränke sind zu sehen?" : "Was wird hier gegessen oder getrunken? Zerlege es in Bestandteile.")
                + (nurVordergrund ? Self.vordergrund : "")
                + " Achte auf Logos und Verpackungen: Kommt es aus einem Restaurant (z. B. McDonald's) oder von einer Marke, gib sie bei jedem Bestandteil als Marke an."
            let prompt = "\(frage)\(zusatz)"
            let start = Zeitgeber.jetzt
            do {
                let s = LanguageModelSession(model: SystemLanguageModel.default, instructions: Self.anweisung)
                // Was das Modell geliefert hat, unabhängig vom Antwort-Schema.
                var beschreibung = ""
                var roh: [(name: String, marke: String, sorte: String, istPackung: Bool, menge: Double, istGetraenk: Bool, anteil: Int?)] = []
                if nurVordergrund {
                    let r = try await s.respond(generating: ModellBestandteileMitAnteilAntwort.self,
                                                options: GenerationOptions(samplingMode: .greedy)) {
                        Attachment(bild)
                        prompt
                    }
                    beschreibung = r.content.beschreibung
                    roh = r.content.bestandteile.map { ($0.name, $0.marke, $0.sorte, $0.istPackung, $0.menge, $0.istGetraenk, $0.anteil) }
                } else {
                    let r = try await s.respond(generating: ModellBestandteileAntwort.self,
                                                options: GenerationOptions(samplingMode: .greedy)) {
                        Attachment(bild)
                        prompt
                    }
                    beschreibung = r.content.beschreibung
                    roh = r.content.bestandteile.map { ($0.name, $0.marke, $0.sorte, $0.istPackung, $0.menge, $0.istGetraenk, nil) }
                }
                if EssensProtokoll.laeuft {
                    let zeilen = roh.enumerated().map { i, b in
                        "\(i + 1). name=\(b.name) | marke=\(b.marke) | sorte=\(b.sorte) | packung=\(b.istPackung) | menge=\(b.menge) | getraenk=\(b.istGetraenk)"
                            + (b.anteil.map { " | anteil=\($0) %" } ?? "")
                    }
                    EssensProtokoll.notiere("modell", "Modell: Was ist das?", eingabe: prompt,
                                            ausgabe: (["beschreibung=\(beschreibung)"] + zeilen).joined(separator: "\n"),
                                            sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
                }
                let teile = roh.prefix(6).map { b in
                    ErkannterBestandteil(name: b.name.trimmingCharacters(in: .whitespaces),
                                         marke: b.marke.isEmpty ? nil : b.marke,
                                         sorte: b.sorte.isEmpty ? nil : b.sorte, istPackung: b.istPackung,
                                         menge: b.menge > 0 && b.menge < 5000 ? b.menge : nil,
                                         einheit: b.istGetraenk ? "ml" : "g", istGetraenk: b.istGetraenk,
                                         anteil: b.anteil.map { Double(max(0, min(100, $0))) })
                }.filter { !$0.name.isEmpty }
                return ModellErkennung(beschreibung: beschreibung, bestandteile: Array(teile))
            } catch {
                EssensProtokoll.notiere("fehler", "Modell: Was ist das?", eingabe: prompt, ausgabe: "Fehler: \(error)",
                                        sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
                return nil
            }
        }
    }

    func etikett(text: [String]) async -> EtikettAblesung? {
        await EssensModellAuswahl.mitFrist {
            let prompt = "Lies die Nährwerttabelle aus diesem Text einer Verpackung ab (Spalte je 100 g bzw. 100 ml). Text: \(text.joined(separator: " | "))"
            let start = Zeitgeber.jetzt
            do {
                let s = LanguageModelSession(model: SystemLanguageModel.default, instructions: Self.anweisung)
                let r = try await s.respond(generating: ModellEtikettAntwort.self,
                                            options: GenerationOptions(samplingMode: .greedy)) {
                    prompt
                }
                let a = r.content
                EssensProtokoll.notiere("modell", "Modell: Nährwerttabelle ablesen", eingabe: prompt,
                                        ausgabe: "tabelle=\(a.istTabelle) | je100ml=\(a.jeHundertMl) | kcal=\(a.kcal) | eiweiss=\(a.eiweiss) | kh=\(a.kohlenhydrate) | fett=\(a.fett) | packung=\(a.packung)",
                                        sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
                guard a.istTabelle else { return nil }
                return EtikettAblesung(werte: Naehrwerte100(kcal: a.kcal, eiweiss: a.eiweiss,
                                                            kohlenhydrate: a.kohlenhydrate, fett: a.fett),
                                       einheit: a.jeHundertMl ? "ml" : "g", packung: a.packung > 0 ? a.packung : nil)
            } catch {
                EssensProtokoll.notiere("fehler", "Modell: Nährwerttabelle ablesen", eingabe: prompt,
                                        ausgabe: "Fehler: \(error)", sekunden: Zeitgeber.jetzt.timeIntervalSince(start))
                return nil
            }
        }
    }
}
#endif
