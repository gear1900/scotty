import CoreGraphics
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Ein Schritt einer Frage: die Frage selbst oder eine Folgefrage in derselben Sitzung (das Foto bleibt im Kontext).
struct BatterieSchritt: Sendable {
    /// `frei` (ohne Antwort-Schema), `feld` (Schema mit einem Textfeld), `wahl` (feste Auswahl, das Modell kann nur
    /// eine der Möglichkeiten ausgeben), `nummer` (nummerierte Liste, Antwort als Zahl wie in der Kette), `janein`,
    /// `zahl`, `bestandteile` (das große Schema der Kette)
    var form: String
    var text: String
    var optionen: [String]
}

struct BatterieAntwort: Sendable {
    var prompt: String
    var antwort: String?
    var roh: String?
    var sekunden: Double
    var fehler: String?
    var eingabeToken: Int?
    var ausgabeToken: Int?
}

/// Bilder für eine Frage (werden nur gelesen).
struct BatterieBilder: @unchecked Sendable {
    var bilder: [CGImage]
}

enum BatterieModell {
    /// Je Schritt; danach gilt die Frage als gescheitert.
    static let frist: Duration = .seconds(45)

    /// Stellt die Schritte nacheinander in EINER Sitzung; die Bilder hängen am ersten Schritt.
    static func lauf(anweisung: String, schritte: [BatterieSchritt], bilder: BatterieBilder) async -> [BatterieAntwort] {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        if #available(iOS 27.0, *) {
            return await Batterie27.lauf(anweisung: anweisung, schritte: schritte, bilder: bilder)
        }
        #endif
        return schritte.map {
            BatterieAntwort(prompt: $0.text, sekunden: 0, fehler: "Kein Sprachmodell (Simulator oder iOS unter 27)")
        }
    }

    /// Der Text, wie er ans Modell geht: bei `nummer` mit nummerierter Liste, sonst `{optionen}` als Strichliste.
    static func prompt(_ s: BatterieSchritt) -> String {
        if s.form == "nummer" {
            let liste = s.optionen.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
            return "\(s.text)\n\(liste)\nAntworte mit der Nummer, 0 wenn keins passt."
        }
        return s.text.replacingOccurrences(of: "{optionen}", with: s.optionen.map { "- \($0)" }.joined(separator: "\n"))
    }
}

#if canImport(FoundationModels) && !targetEnvironment(simulator)
@available(iOS 27.0, *)
@Generable
struct BatterieJaNein {
    @Guide(description: "true für ja, false für nein")
    var antwort: Bool
}

@available(iOS 27.0, *)
@Generable
struct BatterieZahl {
    @Guide(description: "Die Zahl")
    var antwort: Int
}

@available(iOS 27.0, *)
enum Batterie27 {
    private final class Kiste: @unchecked Sendable {
        private let schloss = NSLock()
        private var liste: [BatterieAntwort] = []
        func dazu(_ a: BatterieAntwort) { schloss.withLock { liste.append(a) } }
        var alle: [BatterieAntwort] { schloss.withLock { liste } }
    }

    static func lauf(anweisung: String, schritte: [BatterieSchritt], bilder: BatterieBilder) async -> [BatterieAntwort] {
        guard SystemLanguageModel.default.isAvailable else {
            return schritte.map { BatterieAntwort(prompt: $0.text, sekunden: 0, fehler: "Sprachmodell nicht verfügbar") }
        }
        let kiste = Kiste()
        let grenze = BatterieModell.frist * schritte.count
        await withTaskGroup(of: Void.self) { g in
            g.addTask {
                let s = LanguageModelSession(model: SystemLanguageModel.default, instructions: anweisung)
                for (i, schritt) in schritte.enumerated() {
                    if Task.isCancelled { return }
                    kiste.dazu(await eins(s, schritt, bilder: i == 0 ? bilder : BatterieBilder(bilder: [])))
                }
            }
            g.addTask { try? await Task.sleep(for: grenze) }
            await g.next()
            g.cancelAll()
        }
        var aus = kiste.alle
        while aus.count < schritte.count {
            aus.append(BatterieAntwort(prompt: BatterieModell.prompt(schritte[aus.count]), sekunden: 0, fehler: "Frist abgelaufen"))
        }
        return Array(aus.prefix(schritte.count))
    }

    private static func eins(_ s: LanguageModelSession, _ schritt: BatterieSchritt, bilder: BatterieBilder) async -> BatterieAntwort {
        let opt = GenerationOptions(samplingMode: .greedy)
        let text = BatterieModell.prompt(schritt)
        let b = bilder.bilder
        let prompt = Prompt {
            for (i, bild) in b.enumerated() {
                Attachment(bild).label("Foto \(i + 1)")
            }
            text
        }
        let start = Date()
        func fertig(_ antwort: String?, roh: String? = nil, ein: Int? = nil, aus: Int? = nil, fehler: String? = nil) -> BatterieAntwort {
            BatterieAntwort(prompt: text, antwort: antwort, roh: roh,
                            sekunden: (Date().timeIntervalSince(start) * 100).rounded() / 100, fehler: fehler,
                            eingabeToken: ein, ausgabeToken: aus)
        }
        do {
            switch schritt.form {
            case "frei":
                let r = try await s.respond(to: prompt, options: opt)
                return fertig(r.content, ein: r.usage.input.totalTokenCount, aus: r.usage.output.totalTokenCount)
            case "feld":
                let r = try await s.respond(to: prompt, generating: BatterieFeld.self, options: opt)
                return fertig(r.content.antwort, ein: r.usage.input.totalTokenCount, aus: r.usage.output.totalTokenCount)
            case "janein":
                let r = try await s.respond(to: prompt, generating: BatterieJaNein.self, options: opt)
                return fertig(r.content.antwort ? "ja" : "nein", ein: r.usage.input.totalTokenCount, aus: r.usage.output.totalTokenCount)
            case "zahl":
                let r = try await s.respond(to: prompt, generating: BatterieZahl.self, options: opt)
                return fertig(String(r.content.antwort), ein: r.usage.input.totalTokenCount, aus: r.usage.output.totalTokenCount)
            case "wahl":
                guard !schritt.optionen.isEmpty else { return fertig(nil, fehler: "Keine Möglichkeiten angegeben") }
                let wahl = DynamicGenerationSchema(name: "Auswahl", anyOf: schritt.optionen)
                let wurzel = DynamicGenerationSchema(name: "Antwort", properties: [
                    DynamicGenerationSchema.Property(name: "antwort", schema: wahl),
                ])
                let schema = try GenerationSchema(root: wurzel, dependencies: [])
                let r = try await s.respond(to: prompt, schema: schema, options: opt)
                let a = try r.content.value(String.self, forProperty: "antwort")
                return fertig(a, roh: r.content.jsonString, ein: r.usage.input.totalTokenCount, aus: r.usage.output.totalTokenCount)
            case "nummer":
                guard !schritt.optionen.isEmpty else { return fertig(nil, fehler: "Keine Möglichkeiten angegeben") }
                let r = try await s.respond(to: prompt, generating: ModellWahlAntwort.self, options: opt)
                let n = r.content.nummer
                let a = n >= 1 && n <= schritt.optionen.count ? schritt.optionen[n - 1] : "keins"
                return fertig(a, roh: "nummer=\(n)", ein: r.usage.input.totalTokenCount, aus: r.usage.output.totalTokenCount)
            case "bestandteile":
                let r = try await s.respond(to: prompt, generating: ModellBestandteileAntwort.self, options: opt)
                let teile = r.content.bestandteile
                let zeilen = teile.map {
                    "name=\($0.name) | marke=\($0.marke) | sorte=\($0.sorte) | packung=\($0.istPackung) | menge=\($0.menge) | getraenk=\($0.istGetraenk)"
                }
                return fertig(teile.map(\.name).joined(separator: ", "),
                              roh: (["beschreibung=\(r.content.beschreibung)"] + zeilen).joined(separator: "\n"),
                              ein: r.usage.input.totalTokenCount, aus: r.usage.output.totalTokenCount)
            default:
                return fertig(nil, fehler: "Unbekannte Form „\(schritt.form)“")
            }
        } catch {
            return fertig(nil, fehler: "\(error)")
        }
    }
}
#endif
