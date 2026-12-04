import Foundation

/// Ein Teil einer Mahlzeit in der Liste „Heute bisher“ (z. B. „Pommes (150 g)“).
public struct MahlzeitTeil: Identifiable, Hashable, Sendable {
    public var id: String
    public var zeit: Date?
    public var titel: String
    public var details: String
    public var eintragId: String?
    /// Training statt Essen/Trinken (wird nie mit anderem zusammengefasst).
    public var istTraining: Bool
    /// Erkennung oder Menge unsicher → oranges Ausrufezeichen.
    public var unsicher: Bool
    public var kcal: Double?
    /// Rest-Foto: erstes Foto der Mahlzeit, zu der der Rest gehört (`Eintrag.restZu`).
    public var restZu: String?

    public init(id: String, zeit: Date?, titel: String, details: String, eintragId: String?, istTraining: Bool = false,
                unsicher: Bool = false, kcal: Double? = nil, restZu: String? = nil) {
        self.id = id; self.zeit = zeit; self.titel = titel; self.details = details; self.eintragId = eintragId
        self.istTraining = istTraining; self.unsicher = unsicher; self.kcal = kcal; self.restZu = restZu?.lowercased()
    }

    /// Name ohne Mengenangabe: „Pommes (150 g)“ → „Pommes“.
    public var name: String {
        guard titel.hasSuffix(")"), let r = titel.range(of: " (", options: .backwards) else { return titel }
        return String(titel[..<r.lowerBound])
    }
}

/// Eine Mahlzeit: alle Teile von Fotos, die kurz hintereinander entstanden sind.
public struct MahlzeitBlock: Identifiable, Hashable, Sendable {
    public var teile: [MahlzeitTeil]
    public var id: String { teile.first?.id ?? UUID().uuidString }
    public var zeit: Date? { teile.compactMap(\.zeit).min() }
    /// Fotos dieser Mahlzeit (Reihenfolge der Aufnahme, ohne Dopplungen).
    public var eintragIds: [String] {
        var gesehen = Set<String>()
        return teile.sorted { ($0.zeit ?? .distantPast) < ($1.zeit ?? .distantPast) }.compactMap(\.eintragId)
            .filter { gesehen.insert($0).inserted }
    }
    public var unsicher: Bool { teile.contains(where: \.unsicher) }
    public var kcal: Double? {
        let k = teile.compactMap(\.kcal)
        return k.isEmpty ? nil : k.reduce(0, +)
    }
    public var istTraining: Bool { teile.first?.istTraining ?? false }

    /// Name der Mahlzeit: deine Notiz (kurz, z. B. „McDonald's“), sonst die Teile („Schnitzel, Pommes, Soße“).
    public func titel(notizen: [String]) -> String {
        if let n = notizen.lazy.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .newlines).first ?? "" }).first(where: { !$0.isEmpty && $0.count <= 40 }) {
            return n
        }
        var namen: [String] = []
        for t in teile where !namen.contains(t.name) { namen.append(t.name) }
        return namen.prefix(2).joined(separator: ", ") + (namen.count > 2 ? " + \(namen.count - 2)" : "")
    }
}

public enum MahlzeitGruppen {
    /// Fotos, die höchstens so weit auseinander liegen, sind eine Mahlzeit.
    public static let abstand: TimeInterval = 20 * 60

    /// Teile zu Mahlzeiten bündeln (neueste zuerst). Teile desselben Eintrags gehören immer zusammen; Essen und
    /// Trinken, die höchstens `abstand` nach dem letzten Teil kommen, ebenfalls. Training bleibt einzeln.
    /// Ein Rest-Foto gehört zu seiner Mahlzeit, auch wenn es später als `abstand` kam (F4).
    public static func bilden(_ teile: [MahlzeitTeil], abstand: TimeInterval = abstand) -> [MahlzeitBlock] {
        let sortiert = teile.sorted { ($0.zeit ?? .distantPast) < ($1.zeit ?? .distantPast) }
        var bloecke: [MahlzeitBlock] = []
        for t in sortiert {
            if !t.istTraining, let zu = t.restZu?.lowercased(),
               let i = bloecke.lastIndex(where: { $0.teile.contains { $0.eintragId?.lowercased() == zu } }) {
                bloecke[i].teile.append(t)
                continue
            }
            if !t.istTraining, var letzter = bloecke.last, !(letzter.teile.first?.istTraining ?? true) {
                let gleicherEintrag = t.eintragId != nil && letzter.teile.contains { $0.eintragId == t.eintragId }
                let nah: Bool = {
                    guard let z = t.zeit, let l = letzter.teile.compactMap(\.zeit).max() else { return false }
                    return z.timeIntervalSince(l) <= abstand
                }()
                if gleicherEintrag || nah {
                    letzter.teile.append(t)
                    bloecke[bloecke.count - 1] = letzter
                    continue
                }
            }
            bloecke.append(MahlzeitBlock(teile: [t]))
        }
        return bloecke.reversed()
    }
}

extension ScottyKern {
    /// Ist dieser Teil (Zeile aus dem Stand) unsicher erkannt? Nur solange niemand geprüft hat: nicht nach deiner
    /// Bestätigung.
    public func teilUnsicher(eintragId: String?, titel: String) -> Bool {
        guard let id = eintragId, let a = geraetErgebnisse[id], !a.mengeBestaetigt,
              let e = speicher.eintrag(id), a.revision >= e.revision else { return false }
        // Mit Claude zählt nur, was Claude selbst unsicher nennt; solange Claude noch prüft, kein Ausrufezeichen.
        if let c = a.claude, c.revision == a.revision { if !c.unsicher || c.geprueft { return false } }
        else if claudeAktiv { return false }
        let t = Textform.suche(titel)
        let p = a.posten.first { Textform.suche($0.zeilenTitel) == t }
            ?? a.posten.first { t.hasPrefix(Textform.suche($0.name)) }
        return p?.istUnsicher ?? (a.sicherheit == "niedrig")
    }

    /// Heutige Fotos mit unsicher erkannten Teilen (für „Bitte prüfen“), neueste zuerst.
    public var zuPruefen: [(auswertung: GeraetAuswertung, teile: [String])] {
        let tagVon = tagesZuordnung()
        let heute = tagVon(Zeitgeber.jetzt)
        return speicher.eintraege
            .filter { !$0.geloescht && tagVon($0.aufgenommen) == heute }
            .sorted { $0.aufgenommen > $1.aufgenommen }
            .compactMap { e in
                guard let a = geraetErgebnisse[e.id], [.essen, .getraenk].contains(a.art) else { return nil }
                let teile = unsichereTeile(e.id)
                return teile.isEmpty ? nil : (a, teile)
            }
    }

    /// Namen der unsicher erkannten Teile eines Eintrags (leer = alles sicher oder schon geprüft).
    public func unsichereTeile(_ eintragId: String) -> [String] {
        guard let a = geraetErgebnisse[eintragId], [.essen, .getraenk].contains(a.art) else { return [] }
        return a.posten.filter { teilUnsicher(eintragId: eintragId, titel: $0.zeilenTitel) }.map(\.name)
    }

    /// Mengen-Blatt für einen Eintrag öffnen (Teile und Mengen anpassen).
    public func mengeAnpassen(_ eintragId: String) {
        guard let a = geraetErgebnisse[eintragId] ?? gelesenAuswertung(eintragId) else { return }
        mengeOffen = a
    }
}
