import Foundation
import Observation

/// Ein gespeichertes Trainingsfoto-Merkmal: zu welchem Eintrag, welche Übung (sobald bekannt).
public struct GeraeteMerkmal: Codable, Sendable, Hashable {
    public var eintragId: String
    public var uebung: String?
    public var merkmal: Merkmal
    public var datum: Date
    /// Grober Gerätetyp aus den Vision-Etiketten (A7), falls erkannt.
    public var geraetetyp: Geraetetyp?
    /// Der Nutzer hat „Kein Training“ getippt: dieses Foto ist ein Beispiel für „kein Gerät“.
    public var keinGeraet: Bool?

    public init(eintragId: String, uebung: String?, merkmal: Merkmal, datum: Date) {
        self.eintragId = eintragId.lowercased()
        self.uebung = uebung
        self.merkmal = merkmal
        self.datum = datum
    }
}

/// Lokales Gedächtnis der Geräte (nur auf dem iPhone, verlässt es nie): je Trainingsfoto ein Merkmalsvektor,
/// nach dem Eintragen der Sätze mit dem Übungsnamen verknüpft.
@MainActor
@Observable
public final class GeraeteGedaechtnis {
    public let datei: URL
    public private(set) var merkmale: [GeraeteMerkmal] = []
    /// Höchstzahl gespeicherter Merkmale (älteste fallen heraus).
    public var hoechstzahl = 600

    /// Startdaten einspielen (A8): Abdrücke echter Studiofotos mit bekannter Übung, aus dem Bundle. Nur Einträge,
    /// die es noch nicht gibt; die eigenen Daten bleiben unberührt. Gibt die Zahl neu eingespielter zurück.
    @discardableResult
    public func startdatenEinspielen(_ start: [GeraeteMerkmal]) -> Int {
        let vorhanden = Set(merkmale.map(\.eintragId))
        let neu = start.filter { !vorhanden.contains($0.eintragId) }
        guard !neu.isEmpty else { return 0 }
        merkmale.insert(contentsOf: neu, at: 0)
        speichern()
        return neu.count
    }

    /// Startdaten aus dem Bundle (`geraete-start.json`), leer, wenn nicht vorhanden.
    public static func startdaten(bundle: Bundle = .main) -> [GeraeteMerkmal] {
        guard let url = bundle.url(forResource: "geraete-start", withExtension: "json"),
              let d = try? Data(contentsOf: url) else { return [] }
        return (try? JSONFormat.dekodierer(.knapp).decode([GeraeteMerkmal].self, from: d)) ?? []
    }

    public init(datei: URL) {
        self.datei = datei
        if let d = try? Data(contentsOf: datei), let m = try? JSONFormat.dekodierer(.knapp).decode([GeraeteMerkmal].self, from: d) {
            merkmale = m
        }
    }

    /// Merkmal eines (Trainings-)Fotos merken; Übung kann später folgen.
    public func merke(_ merkmal: Merkmal, fuer eintragId: String, uebung: String? = nil, datum: Date = Zeitgeber.jetzt,
                      geraetetyp: Geraetetyp? = nil) {
        let id = eintragId.lowercased()
        merkmale.removeAll { $0.eintragId == id }
        var neu = GeraeteMerkmal(eintragId: id, uebung: uebung, merkmal: merkmal, datum: datum)
        neu.geraetetyp = geraetetyp
        merkmale.append(neu)
        if merkmale.count > hoechstzahl {
            merkmale.sort { $0.datum < $1.datum }
            merkmale.removeFirst(merkmale.count - hoechstzahl)
        }
        speichern()
    }

    /// Übung zu einem gemerkten Foto setzen (nach „Sätze eintragen“).
    public func ordneZu(uebung: String?, eintragId: String) {
        let id = eintragId.lowercased()
        guard let i = merkmale.firstIndex(where: { $0.eintragId == id }) else { return }
        let name = uebung?.trimmingCharacters(in: .whitespacesAndNewlines)
        merkmale[i].uebung = (name?.isEmpty ?? true) ? nil : name
        speichern()
    }

    /// Foto als „kein Gerät“ merken (nach „Kein Training“) bzw. wieder als Gerät.
    public func markiere(eintragId: String, keinGeraet: Bool) {
        let id = eintragId.lowercased()
        guard let i = merkmale.firstIndex(where: { $0.eintragId == id }) else { return }
        merkmale[i].keinGeraet = keinGeraet ? true : nil
        if keinGeraet { merkmale[i].uebung = nil }
        speichern()
    }

    /// Kleinste Abstände eines Merkmals zu gemerkten Gerätefotos bzw. „kein Gerät“-Fotos.
    public func abstaende(von m: Merkmal, ausser ids: Set<String> = []) -> (geraet: Float?, keinGeraet: Float?) {
        var g: Float?, k: Float?
        for x in merkmale where !ids.contains(x.eintragId) {
            let d = Float(m.abstand(zu: x.merkmal))
            if x.keinGeraet == true { k = min(k ?? d, d) } else { g = min(g ?? d, d) }
        }
        return (g, k)
    }

    public func merkmal(fuer eintragId: String) -> Merkmal? {
        merkmale.first { $0.eintragId == eintragId.lowercased() }?.merkmal
    }

    public func entferne(eintragId: String) {
        let id = eintragId.lowercased()
        guard merkmale.contains(where: { $0.eintragId == id }) else { return }
        merkmale.removeAll { $0.eintragId == id }
        speichern()
    }

    /// Letzte Schreib-Aufgabe; jede neue wartet auf die vorige, damit die Reihenfolge stimmt.
    @ObservationIgnored private var schreibAufgabe: Task<Void, Never>?

    /// Schreibt im Hintergrund: bei 600 Merkmalen sind das rund 5 MB JSON, die den Hauptthread sonst
    /// bei jedem Trainingsfoto spürbar anhalten würden.
    private func speichern() {
        let kopie = merkmale
        let ziel = datei
        let vorige = schreibAufgabe
        schreibAufgabe = Task.detached(priority: .utility) {
            await vorige?.value
            if let d = try? JSONFormat.kodierer(.knapp).encode(kopie) {
                try? Dateien.schreibeAtomar(d, nach: ziel)
            }
        }
    }

    /// Wartet, bis alles geschrieben ist (für Tests und vor dem Beenden).
    public func gespeichert() async {
        await schreibAufgabe?.value
    }
}

/// Vorschlag für die Übung eines Trainingsfotos.
public struct UebungsVorschlag: Sendable, Hashable {
    public var uebung: String
    public var quelle: UebungsQuelle
    /// Abstand zum ähnlichsten Foto (nur bei `.aehnlichkeit`).
    public var abstand: Double?

    public init(uebung: String, quelle: UebungsQuelle, abstand: Double? = nil) {
        self.uebung = uebung
        self.quelle = quelle
        self.abstand = abstand
    }
}

public enum Uebungsvorschlaege {
    /// Abstandsschwelle für „gleiches Gerät“ (euklidisch auf Vision-Feature-Print Revision 2).
    /// Messung am Mac mit gezeichneten Beispielfotos: gleiches Motiv, andere Farbe 0,33; verschiedene Motive 0,86–1,02.
    /// Noch nicht mit echten Studio-Fotos geeicht; siehe Übergabe A1, „Offen“.
    public static let standardSchwelle = 0.45

    /// „Schlage Übung vor“:
    /// 1. nächster Nachbar unter den gemerkten Fotos mit bekannter Übung, wenn Abstand < `schwelle`
    ///    (das Foto selbst, `ausser`, zählt nicht);
    /// 2. sonst die erste Übung aus `plan` (stand.training.plan_heute), die heute noch nicht erledigt ist;
    /// 3. sonst `nil`.
    public static func vorschlag(fuer merkmal: Merkmal?,
                                 gedaechtnis: [GeraeteMerkmal],
                                 plan: TagesPlan?,
                                 erledigtHeute: Set<String>,
                                 ausser eintragId: String? = nil,
                                 schwelle: Double = standardSchwelle) -> UebungsVorschlag? {
        if let merkmal {
            var bester: (String, Double)?
            for g in gedaechtnis {
                guard let u = g.uebung, !u.isEmpty, g.eintragId != eintragId?.lowercased() else { continue }
                let d = merkmal.abstand(zu: g.merkmal)
                if d < (bester?.1 ?? .infinity) { bester = (u, d) }
            }
            if let (u, d) = bester, d < schwelle {
                return UebungsVorschlag(uebung: u, quelle: .aehnlichkeit, abstand: d)
            }
        }
        let erledigt = Set(erledigtHeute.map(Uebungsname.schluessel))
        if let offen = plan?.uebungen.first(where: { !$0.uebung.isEmpty && !erledigt.contains(Uebungsname.schluessel($0.uebung)) }) {
            return UebungsVorschlag(uebung: offen.uebung, quelle: .plan)
        }
        return nil
    }

    /// Übungen, zu denen heute schon Sätze eingetragen sind.
    public static func erledigteUebungen(in eintraege: [Eintrag], am tag: Date, kalender: Calendar = .current) -> Set<String> {
        Set(eintraege.compactMap { e -> String? in
            guard !e.geloescht, kalender.isDate(e.aufgenommen, inSameDayAs: tag),
                  let t = e.training, !t.saetze.isEmpty, let u = t.uebung, !u.isEmpty else { return nil }
            return u
        })
    }

    /// Alle bekannten Übungsnamen (Plan, Stand, eigene Einträge), ohne Doppelte, alphabetisch – für die Auswahl.
    public static func bekannteUebungen(stand: Stand?, eintraege: [Eintrag]) -> [String] {
        var gesehen: [String: String] = [:]
        let namen = (stand?.training.planHeute?.uebungen.map(\.uebung) ?? [])
            + (stand?.training.uebungen.map(\.uebung) ?? [])
            + eintraege.compactMap { $0.geloescht ? nil : $0.training?.uebung }
        for n in namen {
            let t = n.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            let k = Uebungsname.schluessel(t)
            if gesehen[k] == nil { gesehen[k] = t }
        }
        return gesehen.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

/// Vorbelegung der Sätze für „Sätze eintragen“.
public enum Vorbelegung {
    public static let standardAnzahl = 5

    /// Letzte Werte der Übung:
    /// 1. aus eigenen Einträgen (neuester mit dieser Übung und Sätzen; `ausser` = der gerade bearbeitete Eintrag),
    ///    wenn dieser mindestens so neu ist wie `stand.training.uebungen[].letzte.datum`;
    /// 2. sonst `letzte` aus dem Stand;
    /// 3. sonst 5 leere Sätze.
    public static func saetze(fuer uebung: String, eintraege: [Eintrag], stand: Stand?, ausser eintragId: String? = nil,
                              kalender: Calendar = .current) -> [Satz] {
        let eigene = eintraege
            .filter { e in
                !e.geloescht && e.id != eintragId?.lowercased()
                    && e.training.map { Uebungsname.gleich($0.uebung, uebung) && !$0.saetze.isEmpty } == true
            }
            .max { $0.aufgenommen < $1.aufgenommen }
        let ausStand = stand?.training.uebung(uebung)?.letzte
        let standSaetze = ausStand?.saetze.isEmpty == false ? ausStand : nil

        if let eigene, let t = eigene.training {
            if let s = standSaetze, let standTag = VertragsZeit.tag(s.datum),
               kalender.startOfDay(for: eigene.aufgenommen) < standTag {
                return s.saetze
            }
            return t.saetze
        }
        if let s = standSaetze { return s.saetze }
        return leer()
    }

    /// Vorbelegtes Gewicht (A7): das zuletzt in dieser Einheit (letzte 3 Stunden) benutzte, sonst das letzte bekannte
    /// der Übung (eigene Einträge bzw. Stand). `nil` = unbekannt („steht auf dem Foto“).
    public static func gewicht(uebung: String?, eintraege: [Eintrag], stand: Stand?, ausser eintragId: String? = nil,
                               jetzt: Date = Zeitgeber.jetzt) -> Double? {
        let einheit = eintraege
            .filter { e in
                !e.geloescht && e.id != eintragId?.lowercased() && jetzt.timeIntervalSince(e.aufgenommen) <= 3 * 3600
                    && e.aufgenommen <= jetzt.addingTimeInterval(60)
                    && e.training?.saetze.contains(where: { $0.gewichtKg != nil }) == true
            }
            .max { $0.aufgenommen < $1.aufgenommen }
        if let g = einheit?.training?.saetze.compactMap(\.gewichtKg).last { return g }
        guard let uebung else { return nil }
        return saetze(fuer: uebung, eintraege: eintraege, stand: stand, ausser: eintragId).compactMap(\.gewichtKg).first { $0 > 0 }
    }

    public static func leer(anzahl: Int = standardAnzahl) -> [Satz] {
        Array(repeating: .leer, count: anzahl)
    }
}
