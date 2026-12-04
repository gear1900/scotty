import Foundation

@main
struct TextAuswertung {
    static func main() throws {
        let texte = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
        let stand = try JSONDecoder().decode(Stand.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
        let katalog = stand.training.katalog
        let uebung: [String: String] = ["064656": "Klimmzüge", "065355": "Latziehen", "065415": "Latziehen", "070549": "Rudern am Kabel",
                                        "070904": "Rudern am Kabel", "071415": "Kurzhantel-Curls", "072545": "Langhantel-Curls",
                                        "073546": "Klimmzüge unterstützt", "073558": "Klimmzüge unterstützt"]
        var gelernt: [String: [String: Int]] = [:]
        print("Katalog: \(katalog.count) Übungen, Einheiten im Stand: \(stand.training.einheiten.count)")
        for id in texte.keys.sorted() {
            let z = texte[id] ?? []
            let kt = Textabgleich.katalogTreffer(z, katalog: katalog)
            let st = Textabgleich.markanteStuecke(z)
            let gt = Textabgleich.gelernteTreffer(st, gelernt: gelernt)
            let hg = Textabgleich.hantelGewicht(z)
            print("\(id) | \(uebung[id] ?? "–") | Text: \(z.prefix(6).joined(separator: " / ")) | Katalog: \(kt.isEmpty ? "–" : kt.keys.sorted().joined(separator: ", ")) | gelernt (nach den Fotos davor): \(gt.isEmpty ? "–" : gt.keys.sorted().joined(separator: ", ")) | Stücke: \(st.joined(separator: " ")) | Hantel: \(hg.map { "\($0) kg" } ?? "–")")
            if let u = uebung[id] { for s in st { gelernt[s, default: [:]][u, default: 0] += 1 } }
        }
        // Reihenfolge aus dem Stand
        let k = Calendar.current
        let einheiten = stand.training.einheiten.compactMap { e in VertragsZeit.tag(e.datum).map { Reihenfolge.Einheit(tag: $0, uebungen: e.uebungen.map(\.uebung)) } }
        for e in einheiten { print("Einheit \(VertragsZeit.tagText(e.tag)) (Wochentag \(k.component(.weekday, from: e.tag))): \(e.uebungen.joined(separator: " → "))") }
        var gemacht: [String] = []
        for u in ["Klimmzüge", "Latziehen", "Rudern am Kabel", "Kurzhantel-Curls", "Langhantel-Curls", "Klimmzüge unterstützt"] {
            let v = Reihenfolge.vorschlag(einheiten, wochentag: 6, zuletzt: gemacht.last, position: gemacht.count, erledigt: Set(gemacht))
            let top = v.sorted { $0.value > $1.value }.prefix(2).map { "\($0.key) \(String(format: "%.2f", $0.value))" }
            print("nach \(gemacht.last ?? "Beginn"): Vorschlag \(top.joined(separator: ", ")) | tatsächlich \(u)")
            gemacht.append(u)
        }
    }
}
