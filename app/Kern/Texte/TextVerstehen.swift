import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Text-Eintrag ohne Foto verstehen: erst feste Regeln (`TextRegeln`), bei Unklarheit das Gerätemodell.
/// Ohne Modell bleibt es bei den Regeln. Nährwerte macht nicht dieser Baustein, sondern die Essen-Spur
/// (`TextEinordnung.essenText` ist ihre Eingabe).
public enum TextVerstehen {
    /// Länger wartet niemand auf das Modell.
    public static let hoechstens: Duration = .seconds(15)

    /// Wie `einordnen`, aber nur mit festen Regeln (synchron, ohne Gerät).
    public static func regeln(_ text: String, vorschlag: Art? = nil) -> TextEinordnung {
        TextRegeln.einordnen(text, vorschlag: vorschlag)
    }

    /// Ordnet einen Text ein. Sind die Regeln sicher, kommt ihr Ergebnis sofort. Sonst fragt es das Gerätemodell
    /// (falls vorhanden) und ergänzt dessen Antwort um das, was die Regeln sicher erkannt haben (Dauer).
    /// - Parameter vorschlag: Art, die gilt, wenn weder Regeln noch Modell etwas ergeben (z. B. `art_vermutung`).
    public static func einordnen(_ text: String, vorschlag: Art? = nil) async -> TextEinordnung {
        let fest = TextRegeln.einordnen(text, vorschlag: vorschlag)
        guard !fest.sicher, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return fest }
        guard let m = await modell(text) else { return fest }
        return zusammen(fest: fest, modell: m, text: text)
    }

    /// Antwort des Modells in neutraler Form (testbar ohne Modell).
    public struct ModellAntwort: Equatable, Sendable {
        public var art: String
        public var befindenArt: String?
        public var befindenStaerke: Int?
        public var dauerMin: Int?
        public var uebung: String?
        public var essenText: String?

        public init(art: String, befindenArt: String? = nil, befindenStaerke: Int? = nil, dauerMin: Int? = nil,
                    uebung: String? = nil, essenText: String? = nil) {
            self.art = art; self.befindenArt = befindenArt; self.befindenStaerke = befindenStaerke
            self.dauerMin = dauerMin; self.uebung = uebung; self.essenText = essenText
        }
    }

    /// Verbindet Regel-Ergebnis und Modell-Antwort. Reine Funktion.
    public static func zusammen(fest: TextEinordnung, modell m: ModellAntwort, text: String) -> TextEinordnung {
        let erlaubteBefinden: Set<String> = ["durchfall", "bauchschmerzen", "blaehungen", "uebelkeit", "sodbrennen",
                                             "verstopfung", "muede", "kopfschmerzen", "energie_gut", "krank"]
        var e = fest
        e.sicher = true
        switch m.art {
        case "befinden":
            e.art = .sonstiges
            if let b = m.befindenArt, erlaubteBefinden.contains(b) {
                let s = m.befindenStaerke.flatMap { (1...3).contains($0) ? $0 : nil }
                e.befinden = BefindenAngabe(art: b, staerke: s)
            } else if let b = fest.befinden {
                e.befinden = b
            } else {
                e.sicher = false
            }
            e.essenText = nil
        case "training":
            e.art = .training
            e.trainingDauerMin = fest.trainingDauerMin ?? m.dauerMin.flatMap { (1...600).contains($0) ? $0 : nil }
            e.trainingUebung = fest.trainingUebung ?? m.uebung.flatMap { $0.isEmpty ? nil : String($0.prefix(60)) }
            e.essenText = nil
        case "essen", "getraenk", "supplement":
            e.art = Art(rawValue: m.art) ?? .essen
            let t = m.essenText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            // Das Modell darf den Text nur kürzen, nicht umschreiben: sonst bleibt der Originaltext.
            e.essenText = (!t.isEmpty && text.localizedCaseInsensitiveContains(t)) ? t : text
        case "waage":
            e.art = .waage
        default:
            e.art = .sonstiges
        }
        return e
    }

    static func modell(_ text: String) async -> ModellAntwort? {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        if #available(iOS 27.0, *) {
            return await mitFrist { await TextModell27.antwort(text) }
        }
        #endif
        return nil
    }

    static func mitFrist(_ arbeit: @escaping @Sendable () async -> ModellAntwort?) async -> ModellAntwort? {
        await withTaskGroup(of: ModellAntwort?.self) { g in
            g.addTask { await arbeit() }
            g.addTask { try? await Task.sleep(for: hoechstens); return nil }
            let erstes = await g.next() ?? nil
            g.cancelAll()
            return erstes
        }
    }
}

#if canImport(FoundationModels) && !targetEnvironment(simulator)
@available(iOS 27.0, *)
@Generable
enum TextArtWahl: String {
    case essen, getraenk, training, supplement, waage, befinden, sonstiges
}

@available(iOS 27.0, *)
@Generable
enum BefindenWahl: String {
    case durchfall, bauchschmerzen, blaehungen, uebelkeit, sodbrennen, verstopfung, muede, kopfschmerzen, energie_gut, krank
}

@available(iOS 27.0, *)
@Generable
struct TextAntwort {
    @Guide(description: "essen = Mahlzeit oder Snack; getraenk = Getränk; supplement = Nahrungsergänzung wie Kreatin oder Vitamine; training = Sport oder Übung; waage = Körpergewicht; befinden = wie sich die Person fühlt (Bauchweh, müde, Kopfweh); sonstiges = alles andere, z. B. Hunger oder eine Frage")
    var art: TextArtWahl
    @Guide(description: "Nur bei befinden: welche Beschwerde bzw. welcher Zustand. Sonst leer lassen.")
    var befindenArt: BefindenWahl?
    @Guide(description: "Nur bei befinden: 1 leicht, 2 mittel, 3 stark, wenn der Text es sagt. Sonst leer lassen.")
    var befindenStaerke: Int?
    @Guide(description: "Nur bei training: Dauer in Minuten, wenn genannt. Sonst leer lassen.")
    var dauerMin: Int?
    @Guide(description: "Nur bei training: Name der Übung oder Sportart, wörtlich aus dem Text. Sonst leer lassen.")
    var uebung: String?
    @Guide(description: "Nur bei essen, getraenk, supplement: der Teil des Textes, der das Essen oder Getränk beschreibt, wörtlich aus dem Text. Sonst leer lassen.")
    var essenText: String?
}

@available(iOS 27.0, *)
enum TextModell27 {
    static func antwort(_ text: String) async -> TextVerstehen.ModellAntwort? {
        let modell = SystemLanguageModel.default
        guard modell.isAvailable else { return nil }
        do {
            let s = LanguageModelSession(model: modell, instructions:
                "Du ordnest kurze Notizen aus einer Fitness- und Ernährungs-App ein. Der Nutzer lebt in Deutschland und schreibt Deutsch. Erfinde nichts dazu, schätze keine Nährwerte und stelle keine Diagnosen.")
            let r = try await s.respond(to: "Notiz: \(text)", generating: TextAntwort.self,
                                        options: GenerationOptions(samplingMode: .greedy))
            let c = r.content
            return TextVerstehen.ModellAntwort(art: c.art.rawValue, befindenArt: c.befindenArt?.rawValue,
                                               befindenStaerke: c.befindenStaerke, dauerMin: c.dauerMin,
                                               uebung: c.uebung, essenText: c.essenText)
        } catch {
            return nil
        }
    }
}
#endif
