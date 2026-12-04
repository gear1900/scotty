import Foundation
import Observation

/// Trainingszustand (rein, getestet). Seit der Vereinfachung nach A7 gibt es **keinen Trainingsmodus** mehr:
/// Entschieden wird je Foto (`Geraeteerkennung`). Einziger Zustand ist die offene Übung mit ihrer Foto-Gruppe;
/// er endet mit „Fertig“, dem nächsten Gerätefoto oder 20 min ohne Änderung.
public struct TrainingsmodusRegel: Codable, Equatable, Sendable {
    /// Gruppe der offenen Übung (neue Fotos derselben Übung kommen hierher).
    public var gruppe: String?
    /// Zuletzt benutzte Gruppe (für „Sätze ergänzen“ an der Leiste, solange die Übung offen ist).
    public var letzteGruppe: String?
    /// Offene Übung.
    public var offen: OffeneUebung?

    public init() {}

    /// Foto gehört zur laufenden Gruppe (bzw. beginnt eine neue).
    public mutating func gruppeFuerFoto(neueId: () -> String = { UUID().uuidString.lowercased() }) -> String {
        let g = gruppe ?? neueId()
        gruppe = g
        letzteGruppe = g
        return g
    }

    /// Übung abgeschlossen: das nächste Gerätefoto beginnt eine neue Gruppe.
    public mutating func gruppeAbschliessen() {
        gruppe = nil
    }

    /// „Fertig“: kein Zustand bleibt übrig.
    public mutating func fertig() {
        offen = nil
        gruppe = nil
        letzteGruppe = nil
    }
}

/// Reine Gruppenlogik über die Einträge (getestet).
public enum Fotogruppen {
    /// Sichtbare Einträge einer Gruppe, älteste zuerst.
    public static func mitglieder(_ gruppe: String, in eintraege: [Eintrag]) -> [Eintrag] {
        eintraege.filter { !$0.geloescht && $0.gruppe == gruppe }.sorted { $0.aufgenommen < $1.aufgenommen }
    }

    /// Eintrag, an dem die Sätze der Gruppe hängen: der mit Sätzen, sonst das erste Foto.
    public static func traeger(_ gruppe: String, in eintraege: [Eintrag]) -> Eintrag? {
        let m = mitglieder(gruppe, in: eintraege)
        return m.first { $0.training != nil } ?? m.first
    }

    /// Eintrag, an dem Sätze für `eintrag` gespeichert werden: Träger seiner Gruppe, ohne Gruppe er selbst.
    public static func saetzeZiel(fuer eintrag: Eintrag, in eintraege: [Eintrag]) -> Eintrag {
        guard let g = eintrag.gruppe, let t = traeger(g, in: eintraege) else { return eintrag }
        return t
    }

    /// Einträge für die Liste: je Gruppe ein Block (Träger + übrige Fotos), Einträge ohne Gruppe einzeln.
    /// Reihenfolge wie die Eingabe (neueste zuerst); ein Block steht beim neuesten Foto der Gruppe.
    public static func bloecke(_ eintraege: [Eintrag]) -> [Block] {
        var gesehen = Set<String>()
        var aus: [Block] = []
        for e in eintraege where !e.geloescht {
            guard let g = e.gruppe else { aus.append(Block(haupt: e, weitere: [])); continue }
            guard gesehen.insert(g).inserted else { continue }
            let m = mitglieder(g, in: eintraege)
            let haupt = traeger(g, in: eintraege) ?? e
            aus.append(Block(haupt: haupt, weitere: m.filter { $0.id != haupt.id }))
        }
        return aus
    }

    public struct Block: Identifiable, Hashable, Sendable {
        public var haupt: Eintrag
        public var weitere: [Eintrag]
        public var id: String { haupt.id }
        public var alle: [Eintrag] { [haupt] + weitere }
    }
}

/// Zustand der offenen Übung (gemerkt in UserDefaults, damit er einen Neustart übersteht).
@MainActor
@Observable
public final class Trainingsmodus {
    public private(set) var regel: TrainingsmodusRegel
    @ObservationIgnored private let speicher: UserDefaults
    @ObservationIgnored public var uhr: @Sendable () -> Date = { Zeitgeber.jetzt }
    public init(speicher: UserDefaults) {
        self.speicher = speicher
        if let d = speicher.data(forKey: "trainingsmodus"), let r = try? JSONFormat.dekodierer(.knapp).decode(TrainingsmodusRegel.self, from: d) {
            regel = r
        } else {
            regel = TrainingsmodusRegel()
        }
    }

    /// Ändert die Regel und gibt ein Ergebnis zurück.
    public func regelAendern<T>(_ a: (inout TrainingsmodusRegel) -> T) -> T {
        var r = regel
        let t = a(&r)
        if r != regel {
            regel = r
            if let d = try? JSONFormat.kodierer(.knapp).encode(r) { speicher.set(d, forKey: "trainingsmodus") }
        }
        return t
    }

    public func aendere(_ a: (inout TrainingsmodusRegel) -> Void) {
        var r = regel
        a(&r)
        guard r != regel else { return }
        regel = r
        if let d = try? JSONFormat.kodierer(.knapp).encode(r) { speicher.set(d, forKey: "trainingsmodus") }
    }
}

/// Entscheidung je Foto: Trainingsgerät oder nicht (rein, getestet). Ohne Trainingsmodus.
public enum Geraeteerkennung {
    /// Abstand, unter dem ein Foto als „Studio/Gerät wie ein gemerktes Gerätefoto“ gilt. Geeicht an eigenen Fotos vom
    /// 18.–20.11.2026 (A8): nächstes Gerätefoto 0,60–0,74 (außer einem fast schwarzen Stapelfoto 0,87), Gerät ↔
    /// Nicht-Gerät nie unter 0,776 → 0,70 lässt Abstand nach beiden Seiten. Der Abdruck erkennt eher „das Studio“
    /// als das einzelne Gerät (verschiedene Geräte liegen genauso nah wie zwei Fotos derselben Maschine).
    public static let geraetSchwelle: Float = 0.70
    /// Abstand zu einem als „kein Gerät“ gemerkten Foto (nach „Kein Training“), der eine Fehlerkennung verhindert.
    /// Gerät ↔ Nicht-Gerät ≥ 0,776 → 0,60 trifft Wiederholungen desselben Motivs, nie ein Gerät.
    public static let keinGeraetSchwelle: Float = 0.60

    /// - Parameters:
    ///   - visionArt: Ergebnis der Art-Erkennung (inkl. schwacher Hinweise Studio/Trainingstag).
    ///   - trainingPunkte: Vision-Punkte für Training (auch unter der Schwelle).
    ///   - abstandGeraet: kleinster Abstand zu gemerkten Gerätefotos.
    ///   - abstandKeinGeraet: kleinster Abstand zu Fotos, bei denen der Nutzer „Kein Training“ getippt hat.
    ///   - hinweis: Studio-Standort oder Trainingstag/-zeit – nur für Zweifelsfälle.
    public static func istGeraet(visionArt: Art, trainingPunkte: Double, abstandGeraet: Float?, abstandKeinGeraet: Float?,
                                 hinweis: Bool) -> Bool {
        let wieKeinGeraet = (abstandKeinGeraet ?? .greatestFiniteMagnitude) < keinGeraetSchwelle
        let wieGeraet = (abstandGeraet ?? .greatestFiniteMagnitude) < geraetSchwelle
        if wieKeinGeraet && !(wieGeraet && (abstandGeraet ?? 1) < (abstandKeinGeraet ?? 1)) { return false }
        if visionArt == .training { return true }
        if [.essen, .getraenk, .waage, .supplement].contains(visionArt) { return false }
        if wieGeraet { return true }
        // Zweifelsfall: Vision sieht etwas Trainingsartiges, aber zu schwach – Studio/Trainingszeit geben den Ausschlag.
        return hinweis && trainingPunkte > 0
    }
}
