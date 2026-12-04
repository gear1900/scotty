import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Freie Frage ans Sprachmodell zu einem Foto (nur im Prüfstand, zum Ausprobieren von Formulierungen).
enum PruefstandModell {
    static func frage(jpeg: Data, frage: String) async -> String {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        if #available(iOS 27.0, *) {
            let antwort: String? = await EssensModellAuswahl.mitFrist { await Frage27.frage(jpeg: jpeg, frage: frage) }
            return antwort ?? "Keine Antwort nach \(EssensModellAuswahl.hoechstens.components.seconds) s."
        }
        #endif
        return "Kein Sprachmodell auf diesem Gerät (Simulator oder iOS unter 27)."
    }
}

#if canImport(FoundationModels) && !targetEnvironment(simulator)
@available(iOS 27.0, *)
@Generable
struct PruefstandAntwort {
    @Guide(description: "Deine Antwort auf Deutsch, so genau wie möglich")
    var antwort: String
}

@available(iOS 27.0, *)
enum Frage27 {
    static func frage(jpeg: Data, frage: String) async -> String? {
        guard SystemLanguageModel.default.isAvailable else { return "Sprachmodell nicht verfügbar." }
        guard let bild = ModellArt27.bild(jpeg) else { return "Foto nicht lesbar." }
        do {
            let s = LanguageModelSession(model: SystemLanguageModel.default, instructions: GeraeteEssensModell.anweisung)
            let r = try await s.respond(generating: PruefstandAntwort.self,
                                        options: GenerationOptions(samplingMode: .greedy)) {
                Attachment(bild)
                frage
            }
            return r.content.antwort
        } catch {
            return "Fehler: \(error)"
        }
    }
}
#endif
