import Foundation

struct Ergebnis: Codable { var datei: String; var etiketten: [[String: Double]]; var merkmal: [Float]? }

let geraete: [String: String] = [
    "064656": "Klimmzugstange", "065355": "Latzug-Turm", "065415": "Gewichtsstapel", "070904": "Gewichtsstapel",
    "070549": "Kabelrudern", "071415": "Kurzhantelständer", "072545": "Langhantel/Bank", "073546": "Klimmzug-Maschine",
    "073558": "Klimmzug-Maschine",
]

@main
struct Auswertung {
    static func main() throws {
        let d = try JSONDecoder().decode([Ergebnis].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
        let modus = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "tabelle"
        func id(_ e: Ergebnis) -> String { String(e.datei.prefix(6)) }
        func ordner(_ e: Ergebnis) -> String { e.datei.count > 12 ? "" : "" }
        let k = Calendar(identifier: .gregorian)
        func datum(_ e: Ergebnis, tag: String) -> Date {
            let s = id(e)
            var c = DateComponents(); c.year = 2026; c.month = 11; c.day = Int(tag)
            c.hour = Int(s.prefix(2)); c.minute = Int(s.dropFirst(2).prefix(2))
            return k.date(from: c) ?? Date()
        }
        let tage = ["190357": "18", "221537": "18", "222415": "18", "223236": "18", "230148": "18"]
        let mk = d.map { $0.merkmal.map { Merkmal(werte: $0) } }
        if modus == "abstaende" {
            var gg: [Double] = [], gn: [Double] = [], nn: [Double] = []
            for i in d.indices { for j in d.indices where j > i {
                guard let a = mk[i], let b = mk[j] else { continue }
                let x = a.abstand(zu: b)
                let gi = geraete[id(d[i])] != nil, gj = geraete[id(d[j])] != nil
                if gi && gj { gg.append(x); print("G-G \(id(d[i])) \(id(d[j])) \(String(format: "%.3f", x))") }
                else if gi || gj { gn.append(x) } else { nn.append(x) }
            } }
            func s(_ v: [Double]) -> String { let t = v.sorted(); return String(format: "n=%d min %.3f p10 %.3f median %.3f max %.3f", t.count, t.first ?? 0, t[t.count / 10], t[t.count / 2], t.last ?? 0) }
            print("Gerät–Gerät: \(s(gg))"); print("Gerät–Nicht: \(s(gn))"); print("Nicht–Nicht: \(s(nn))")
            // Je Gerätefoto: nächstes Gerätefoto vs. nächstes Nicht-Gerätefoto
            for i in d.indices where geraete[id(d[i])] != nil {
                guard let a = mk[i] else { continue }
                var ng = Double.infinity, nn2 = Double.infinity
                for j in d.indices where j != i { guard let b = mk[j] else { continue }
                    let x = a.abstand(zu: b); if geraete[id(d[j])] != nil { ng = min(ng, x) } else { nn2 = min(nn2, x) } }
                print("\(id(d[i])) \(geraete[id(d[i])]!): nächstes Gerät \(String(format: "%.3f", ng)), nächstes Nicht-Gerät \(String(format: "%.3f", nn2))")
            }
            return
        }
        // Tabelle: erwartet, Entscheidung ohne Gedächtnis (erstes Mal) und mit Gedächtnis (übrige Gerätefotos gemerkt)
        for (i, e) in d.enumerated() {
            let tag = tage[id(e)] ?? (d.firstIndex { $0.datei == "002518_appa9936791_r1.jpg" }.map { i >= $0 && i < (d.firstIndex { $0.datei.hasPrefix("055323") } ?? 0) ? "19" : "20" } ?? "20")
            let et = e.etiketten.flatMap { $0.map { Etikett($0.key, $0.value) } }
            let kontext = AufnahmeKontext(zeitpunkt: datum(e, tag: tag), imStudio: nil, trainingstage: [2, 4, 6])
            let erg = ArtEntscheidung.entscheide(etiketten: et, kontext: kontext)
            let ohne = Geraeteerkennung.istGeraet(visionArt: erg.art, trainingPunkte: erg.punkte[.training] ?? 0,
                                                  abstandGeraet: nil, abstandKeinGeraet: nil, hinweis: kontext.istTrainingstag)
            var ag: Float?
            if let a = mk[i] { for j in d.indices where j != i && geraete[id(d[j])] != nil { if let b = mk[j] { ag = min(ag ?? .infinity, Float(a.abstand(zu: b))) } } }
            let mit = Geraeteerkennung.istGeraet(visionArt: erg.art, trainingPunkte: erg.punkte[.training] ?? 0,
                                                 abstandGeraet: ag, abstandKeinGeraet: nil, hinweis: kontext.istTrainingstag)
            let erwartet = geraete[id(e)] != nil
            print("\(tag).11. \(id(e)) | \(geraete[id(e)] ?? "kein Gerät") | Art \(erg.art.rawValue) T=\(String(format: "%.2f", erg.punkte[.training] ?? 0)) | erstes Mal: \(ohne ? "Gerät" : "nein")\(ohne == erwartet ? "" : " ✗") | mit Gedächtnis (\(ag.map { String(format: "%.2f", $0) } ?? "–")): \(mit ? "Gerät" : "nein")\(mit == erwartet ? "" : " ✗")")
        }
    }
}
