import Foundation
@main
struct TextLesen {
    static func main() async throws {
        var aus: [String: [String]] = [:]
        for pfad in CommandLine.arguments.dropFirst(2) {
            let daten = try Data(contentsOf: URL(fileURLWithPath: pfad))
            let jpeg = try Bildverkleinerung.jpeg(aus: daten)
            let t = await BildAnalyse.text(fuer: jpeg)
            let id = String((pfad as NSString).lastPathComponent.prefix(6))
            aus[id] = t
            print(id, t)
        }
        try JSONEncoder().encode(aus).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    }
}
