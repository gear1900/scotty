import Foundation
import ImageIO
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Foto-Art über Apples Sprachmodell auf dem Gerät (ab iOS 27, mit Bild).
///
/// Probe vom 25.11.2026 an 120 Archivfotos (`docs/probe-2026-11-25.md`): 87 % gleiche Art wie Claude, ohne die
/// Grenzfälle Essen/Getränk (yfood) und Getränk/Supplement (Proteindrink) 97 %; die Vision-Etiketten schafften 74 %.
/// Läuft nur auf dem Gerät, ohne Netz. Gibt `nil` zurück, wenn das Modell fehlt, scheitert oder zu lange braucht.
public enum ModellArt {
    /// Länger wartet niemand; danach bleibt die Vision-Erkennung stehen.
    public static let hoechstens: Duration = .seconds(20)

    /// Für `GeraetAuswertung.modell`: welches Modell (falls überhaupt) auf diesem Gerät läuft.
    public static var beschreibung: String {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        if #available(iOS 27.0, *), ModellArt27.verfuegbar {
            return "SystemLanguageModel iOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
        }
        #endif
        return EssensAuswertung.ohneModell
    }

    public static func art(fuer jpeg: Data, text: [String] = []) async -> Art? {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        if #available(iOS 27.0, *) {
            return await mitFrist { await ModellArt27.art(fuer: jpeg, text: text) }
        }
        #endif
        return nil
    }

    static func mitFrist(_ arbeit: @escaping @Sendable () async -> Art?) async -> Art? {
        await withTaskGroup(of: Art?.self) { g in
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
enum ModellArtWahl: String {
    case essen, getraenk, training, waage, supplement, sonstiges
}

@available(iOS 27.0, *)
@Generable
struct ModellArtAntwort {
    @Guide(description: "Was ist auf dem Foto zu sehen? Ein kurzer Satz auf Deutsch.")
    var beschreibung: String
    @Guide(description: "essen = Mahlzeit oder Snack; getraenk = Getränk, Flasche, Dose, Becher; training = Trainingsgerät, Hantel oder Übung im Fitnessstudio; waage = Personenwaage oder deren Anzeige; supplement = Nahrungsergänzung wie Kreatin, Vitamine, Melatonin; sonstiges = alles andere (Versehen, Laptop, Notiz zum Befinden)")
    var art: ModellArtWahl
}

@available(iOS 27.0, *)
enum ModellArt27 {
    static var verfuegbar: Bool { SystemLanguageModel.default.isAvailable }

    static func art(fuer jpeg: Data, text: [String]) async -> Art? {
        let modell = SystemLanguageModel.default
        guard modell.isAvailable, let bild = bild(jpeg) else { return nil }
        let zusatz = text.isEmpty ? "" : " Text, der auf dem Foto erkannt wurde: \(text.prefix(15).joined(separator: " | "))."
        do {
            let s = LanguageModelSession(model: modell, instructions:
                "Du wertest Fotos aus einer Fitness- und Ernährungs-App aus. Der Nutzer lebt in Deutschland. Antworte auf Deutsch.")
            let r = try await s.respond(generating: ModellArtAntwort.self, options: GenerationOptions(samplingMode: .greedy)) {
                Attachment(bild)
                "Ordne dieses Foto ein.\(zusatz)"
            }
            return Art(rawValue: r.content.art.rawValue)
        } catch {
            return nil
        }
    }

    static func bild(_ jpeg: Data) -> CGImage? {
        guard let q = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                  kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceThumbnailMaxPixelSize: 1024]
        return CGImageSourceCreateThumbnailAtIndex(q, 0, o as CFDictionary)
    }
}
#endif
