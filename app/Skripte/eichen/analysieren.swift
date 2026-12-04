import Foundation
import Vision

// Analysiert Fotos mit DERSELBEN Kern-Hülle wie die App (BildAnalyse, ArtEntscheidung) und schreibt JSON.
struct Ergebnis: Codable {
    var datei: String
    var etiketten: [[String: Double]]
    var merkmal: [Float]?
}

@main
struct Eichen {
    static func main() async throws {
        let ausgabe = URL(fileURLWithPath: CommandLine.arguments[1])
        var alle: [Ergebnis] = []
        for pfad in CommandLine.arguments.dropFirst(2) {
            let daten = try Data(contentsOf: URL(fileURLWithPath: pfad))
            // Wie in der App: erst verkleinern (2048/0,8), dann analysieren.
            let jpeg = try Bildverkleinerung.jpeg(aus: daten)
            let (e, m) = await BildAnalyse.analysiere(jpeg)
            alle.append(Ergebnis(datei: (pfad as NSString).lastPathComponent,
                                 etiketten: e.prefix(12).map { [$0.name: (($0.sicherheit * 1000).rounded() / 1000)] },
                                 merkmal: m?.werte))
        }
        try JSONEncoder().encode(alle).write(to: ausgabe)
        print("Revision ClassifyImageRequest: \(ClassifyImageRequest().revision), FeaturePrint: \(GenerateImageFeaturePrintRequest().revision)")
        print("analysiert: \(alle.count), mit Merkmal: \(alle.filter { $0.merkmal != nil }.count), Länge: \(alle.first?.merkmal?.count ?? 0)")
    }
}
